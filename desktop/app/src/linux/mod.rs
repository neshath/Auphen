mod atspi;
mod desktop;
mod wake;
mod wayland;
mod x11;

use crate::platform::{Error, Event, Platform, Scanner};
use std::io::{Read, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::sync::mpsc::Sender;
use std::time::Duration;

pub fn prepare() {}

fn is_wayland() -> bool {
    std::env::var_os("WAYLAND_DISPLAY").is_some_and(|name| !name.is_empty())
}

pub fn platform() -> Result<Box<dyn Platform>, Error> {
    if is_wayland() {
        Ok(Box::new(wayland::Wayland::new()?))
    } else {
        Ok(Box::new(x11::X11::new()?))
    }
}

pub fn scanner() -> Result<Box<dyn Scanner>, Error> {
    Ok(Box::new(atspi::AtSpi::new(is_wayland())?))
}

fn socket_path() -> PathBuf {
    // Each display gets its own copy, so two desktops do not control each other.
    let display = std::env::var("WAYLAND_DISPLAY").or_else(|_| std::env::var("DISPLAY")).unwrap_or_default();
    let name: String = display.chars().map(|c| if c.is_ascii_alphanumeric() { c } else { '-' }).collect();
    let dir = std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
    dir.join(format!("auphen{name}.sock"))
}

/// Tells the running copy what to do.
pub fn send_command(command: &str) -> Result<(), Error> {
    let mut stream = UnixStream::connect(socket_path()).map_err(|_| "Auphen is not running. Start it with: auphen")?;
    stream.write_all(command.as_bytes())?;
    Ok(())
}

/// Listens for `auphen toggle`. `wake` is called after each command so a waiting event loop notices.
fn listen(events: Sender<Event>, wake: impl Fn() + Send + 'static) -> Result<(), Error> {
    let path = socket_path();
    if UnixStream::connect(&path).is_ok() {
        return Err("Auphen is already running".into());
    }
    let _ = std::fs::remove_file(&path);
    let listener = UnixListener::bind(&path)?;
    std::thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            let mut command = String::new();
            let _ = stream.set_read_timeout(Some(Duration::from_millis(500)));
            let _ = stream.take(32).read_to_string(&mut command);
            let event = match command.as_str() {
                "toggle" => Event::Toggle,
                "quit" => Event::Quit,
                _ => continue,
            };
            if events.send(event).is_err() {
                return;
            }
            wake();
        }
    });
    Ok(())
}
