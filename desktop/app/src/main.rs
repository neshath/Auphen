#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

mod config;
mod paint;
mod platform;
mod scan;

#[cfg(target_os = "linux")]
#[path = "linux/mod.rs"]
mod system;
#[cfg(windows)]
#[path = "windows.rs"]
mod system;

use auphen_core::{Engine, Frame, Target};
use paint::{Painter, Scene};
use platform::{Error, Event, Platform};
use scan::ScanThread;
use std::time::{Duration, Instant};
use tiny_skia::Pixmap;

const FRAME_TIME: Duration = Duration::from_millis(33);
const SCAN_INTERVAL: Duration = Duration::from_millis(1000);

const HELP: &str = "\
Auphen turns small buttons into large glowing paths.

Usage:
  auphen            Start in the background
  auphen toggle     Show or hide the overlay (Linux, for desktop shortcuts)
  auphen quit       Stop the running copy (Linux)
  auphen targets    List the buttons found in the app in front after 3 seconds
  auphen --version

Tap Ctrl to show the overlay, aim at a path, then hold still or click.
Right-click to close. On Wayland, bind a shortcut to \"auphen toggle\".";

fn main() {
    system::prepare();
    let argument = std::env::args().nth(1);
    let result = match argument.as_deref() {
        None => run(),
        Some("toggle" | "quit") => system::send_command(argument.as_deref().unwrap_or_default()),
        Some("targets") => list_targets(),
        Some("--version" | "-V") => {
            println!("auphen {}", env!("CARGO_PKG_VERSION"));
            Ok(())
        }
        Some("--help" | "-h") => {
            println!("{HELP}");
            Ok(())
        }
        Some(other) => Err(format!("unknown command \"{other}\". Try auphen --help").into()),
    };
    if let Err(error) = result {
        eprintln!("auphen: {error}");
        std::process::exit(1);
    }
}

fn list_targets() -> Result<(), Error> {
    std::thread::sleep(Duration::from_secs(3));
    let mut scanner = system::scanner()?;
    let started = Instant::now();
    let targets = scanner.scan()?;
    for target in &targets {
        let f = target.frame;
        println!("{:?}\t{}\t{:.0},{:.0} {:.0}x{:.0}", target.role, target.title, f.x, f.y, f.w, f.h);
    }
    println!("{} targets in {} ms", targets.len(), started.elapsed().as_millis());
    Ok(())
}

struct App {
    system: Box<dyn Platform>,
    engine: Engine,
    painter: Painter,
    scans: ScanThread,
    targets: Vec<Target>,
    map: Option<Pixmap>,
    offset: (f64, f64),
    last_scan: Option<Instant>,
    clock: Instant,
}

fn run() -> Result<(), Error> {
    let system = system::platform()?;
    let mut painter = Painter::new();
    painter.base_alpha = system.base_alpha();
    let mut app = App {
        system,
        engine: Engine::new(config::load()),
        painter,
        scans: ScanThread::start(system::scanner),
        targets: Vec::new(),
        map: None,
        offset: (0.0, 0.0),
        last_scan: None,
        clock: Instant::now(),
    };
    println!("auphen {} is running", env!("CARGO_PKG_VERSION"));
    loop {
        let started = Instant::now();
        let mut wait = if app.engine.is_open() { Duration::ZERO } else { Duration::from_secs(3600) };
        loop {
            for event in app.system.poll(wait)? {
                match event {
                    Event::Quit => return app.close(),
                    Event::Cancel => app.close()?,
                    Event::Toggle if app.engine.is_open() => app.close()?,
                    Event::Toggle => app.open()?,
                    Event::Click(point) => {
                        let now = app.now();
                        if let Some(index) = app.engine.click(point, &app.targets, now) {
                            app.activate(index)?;
                        }
                    }
                }
            }
            if !app.engine.is_open() {
                break;
            }
            wait = FRAME_TIME.saturating_sub(started.elapsed());
            if wait.is_zero() {
                break;
            }
        }
        if app.engine.is_open() {
            app.step()?;
        }
    }
}

impl App {
    fn now(&self) -> f64 {
        self.clock.elapsed().as_secs_f64()
    }

    fn open(&mut self) -> Result<(), Error> {
        let screen = self.system.show()?;
        let size = (screen.frame.w as u32, screen.frame.h as u32);
        if self.map.as_ref().map(|map| (map.width(), map.height())) != Some(size) {
            self.map = Pixmap::new(size.0, size.1);
        }
        self.offset = (screen.frame.x, screen.frame.y);
        self.targets.clear();
        self.last_scan = None;
        let pointer = self.system.pointer()?;
        self.engine.open(screen, pointer);
        Ok(())
    }

    fn close(&mut self) -> Result<(), Error> {
        self.engine.close();
        self.system.hide()
    }

    fn step(&mut self) -> Result<(), Error> {
        match self.scans.take() {
            Some(Ok(targets)) => self.targets = targets,
            Some(Err(error)) => {
                eprintln!("auphen: could not read the app in front: {error}");
                self.targets.clear();
            }
            None => {}
        }
        if self.last_scan.is_none_or(|at| at.elapsed() >= SCAN_INTERVAL) && !self.scans.is_scanning() {
            self.last_scan = Some(Instant::now());
            self.scans.request();
        }

        let pointer = self.system.pointer()?;
        let now = self.now();
        let frame = self.engine.update(pointer, &self.targets, now);
        self.paint(&frame, now)?;
        match frame.activate {
            Some(index) => self.activate(index),
            None => Ok(()),
        }
    }

    fn paint(&mut self, frame: &Frame, now: f64) -> Result<(), Error> {
        let Some(map) = &mut self.map else { return Ok(()) };
        let (dx, dy) = self.offset;
        let mut local = self.targets.clone();
        for target in &mut local {
            target.frame.x -= dx;
            target.frame.y -= dy;
        }
        let origin = auphen_core::Point::new(map.width() as f64 / 2.0, map.height() as f64 / 2.0);
        self.painter.draw(map, &Scene { origin, targets: &local, frame, tuning: self.engine.tuning(), time: now });
        self.system.present(map)
    }

    fn activate(&mut self, index: usize) -> Result<(), Error> {
        let center = self.targets[index].frame.center();
        // A scan that is still running would change what the index means.
        let pressed = !self.scans.is_scanning() && self.scans.press(index);
        if !pressed {
            self.system.click(center)?;
        }
        let pointer = self.system.pointer()?;
        let now = self.now();
        self.engine.activated(pointer, now);
        self.last_scan = None;
        Ok(())
    }
}
