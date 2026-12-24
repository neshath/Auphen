//! Virtual people with different amounts of tremor use a normal mouse and Auphen.
//!
//! ```text
//! cargo run --release --example simulate
//! ```
//!
//! This runs the real `Engine`, but the people are simulated and point straight at the button they want.
//! Use it to compare versions of Auphen with each other, not as proof of how well it works for real people.

use auphen_core::*;
use std::f64::consts::TAU;

const SCREEN: Screen = Screen { frame: Rect::new(0.0, 0.0, 1920.0, 1080.0) };
const STEP: f64 = 1.0 / 120.0;
const GIVE_UP: f64 = 15.0;
const TRIES: usize = 60;

/// A small random generator, so every run gives the same numbers.
struct Random(u64);

impl Random {
    fn unit(&mut self) -> f64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        (self.0 >> 11) as f64 / (1u64 << 53) as f64
    }
    fn normal(&mut self) -> f64 {
        (-2.0 * (self.unit() + 1e-12).ln()).sqrt() * (TAU * self.unit()).cos()
    }
}

struct Person {
    name: &'static str,
    level: u8,
    /// Largest shake in pixels, aiming error, how long a press lasts, and how far it slips.
    shake: f64,
    error: f64,
    press: f64,
    slip: f64,
}

const PEOPLE: [Person; 4] = [
    Person { name: "steady", level: 0, shake: 0.0, error: 0.05, press: 0.09, slip: 0.8 },
    Person { name: "mild tremor (3 px)", level: 1, shake: 3.0, error: 0.067, press: 0.11, slip: 1.55 },
    Person { name: "moderate tremor (8 px)", level: 2, shake: 8.0, error: 0.095, press: 0.145, slip: 2.8 },
    Person { name: "strong tremor (16 px)", level: 3, shake: 16.0, error: 0.14, press: 0.2, slip: 4.8 },
];

/// Moves in quick strokes that miss a little, with tremor on top. Tremor is 4 to 8 times a second.
struct Hand<'a> {
    person: &'a Person,
    from: Point,
    to: Point,
    started: f64,
    duration: f64,
    frequency: f64,
    phases: [f64; 4],
}

impl<'a> Hand<'a> {
    fn new(person: &'a Person, random: &mut Random) -> Self {
        let start = Point::new(200.0 + random.unit() * 1520.0, 150.0 + random.unit() * 780.0);
        let phases = std::array::from_fn(|_| TAU * random.unit());
        Self { person, from: start, to: start, started: 0.0, duration: 0.01, frequency: 4.0 + 4.0 * random.unit(), phases }
    }

    fn intended(&self, now: f64) -> Point {
        let t = ((now - self.started) / self.duration).clamp(0.0, 1.0);
        let s = t * t * t * (10.0 - 15.0 * t + 6.0 * t * t);
        Point::new(self.from.x + (self.to.x - self.from.x) * s, self.from.y + (self.to.y - self.from.y) * s)
    }

    fn pointer(&self, now: f64) -> Point {
        let hand = self.intended(now);
        let shake = self.person.shake * (0.8 + 0.35 * (TAU * 0.4 * now + self.phases[3]).sin());
        let along = shake * (TAU * self.frequency * now + self.phases[0]).sin();
        let across = 0.4 * shake * (TAU * self.frequency * now + self.phases[1]).sin();
        let (sin, cos) = self.phases[2].sin_cos();
        Point::new(
            (hand.x + along * cos - across * sin).clamp(0.0, 1919.0),
            (hand.y + along * sin + across * cos).clamp(0.0, 1079.0),
        )
    }

    /// Starts a stroke and returns how long it takes. Longer moves and smaller goals take more time.
    fn aim(&mut self, goal: Point, size: f64, now: f64, random: &mut Random) -> f64 {
        self.from = self.intended(now);
        let distance = self.from.distance(goal).max(1e-6);
        let (ux, uy) = ((goal.x - self.from.x) / distance, (goal.y - self.from.y) / distance);
        let along = random.normal() * self.person.error * distance;
        let across = random.normal() * self.person.error * distance * 0.5;
        self.to = Point::new(goal.x + ux * along - uy * across, goal.y + uy * along + ux * across);
        self.started = now;
        self.duration = 0.12 + 0.13 * (distance / size.max(6.0) + 1.0).log2();
        self.duration
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Outcome {
    Right,
    Missed,
    Wrong,
    GaveUp,
}

fn mouse(targets: &[Target], goal: usize, person: &Person, random: &mut Random) -> (Outcome, f64) {
    let frame = targets[goal].frame;
    let size = frame.w.min(frame.h);
    let mut hand = Hand::new(person, random);
    let mut now = 0.35;
    while now < GIVE_UP {
        now += hand.aim(frame.center(), size, now, random) + 0.12;
        // Look, wait for a good moment, then press.
        while now < GIVE_UP && hand.intended(now).distance(frame.center()) < 0.375 * size {
            if frame.contains(hand.pointer(now)) {
                let down = now + 0.10 + 0.05 * random.unit();
                let up = down + person.press;
                let end = hand.pointer(up);
                let released = Point::new(end.x + random.normal() * person.slip, end.y + random.normal() * person.slip);
                let hit = |p: Point| targets.iter().position(|target| target.frame.contains(p));
                return match (hit(hand.pointer(down)), hit(released)) {
                    (Some(a), Some(b)) if a == b && a == goal => (Outcome::Right, up),
                    (Some(a), Some(b)) if a == b => (Outcome::Wrong, up),
                    _ => (Outcome::Missed, up),
                };
            }
            now += 0.03;
        }
        now += 0.2;
    }
    (Outcome::GaveUp, now)
}

fn auphen(targets: &[Target], goal: usize, person: &Person, random: &mut Random) -> (Outcome, f64) {
    let frame = targets[goal].frame;
    let mut hand = Hand::new(person, random);
    let config = Config { mobility: person.level, jerk: person.level, confirm_risky: false, ..Config::default() };
    let mut engine = Engine::new(config);
    engine.open(SCREEN, hand.pointer(0.0));
    let (mut now, mut next_frame, mut next_look) = (0.0, 0.0, 0.35);
    let mut moving = false;
    let mut selected = None;
    while now < GIVE_UP {
        now += STEP;
        if now >= next_frame {
            next_frame = now + 0.033 + 0.004 * random.unit();
            let result = engine.update(hand.pointer(now), targets, now);
            selected = result.ranked.first().copied();
            if let Some(index) = result.activate {
                return (if index == goal { Outcome::Right } else { Outcome::Wrong }, now);
            }
        }
        if now >= next_look {
            let off = hand.intended(now).distance(frame.center());
            let good = moving && (selected == Some(goal) || off < 8.0);
            next_look = now + if good { 0.1 } else { hand.aim(frame.center(), 40.0, now, random) + 0.2 };
            moving = true;
        }
    }
    (Outcome::GaveUp, now)
}

/// The news page from the demo video, traced from its frames.
fn news_page() -> Vec<Target> {
    const PLACES: [(f64, f64, f64, f64); 32] = [
        (130.0, 105.0, 200.0, 22.0), (550.0, 104.0, 34.0, 12.0), (597.0, 104.0, 28.0, 12.0), (640.0, 104.0, 30.0, 12.0),
        (698.0, 103.0, 48.0, 24.0), (362.0, 152.0, 26.0, 12.0), (448.0, 152.0, 112.0, 20.0), (533.0, 204.0, 82.0, 20.0),
        (45.0, 312.0, 95.0, 50.0), (240.0, 312.0, 130.0, 50.0), (385.0, 312.0, 95.0, 50.0), (530.0, 312.0, 75.0, 50.0),
        (640.0, 312.0, 85.0, 50.0), (88.0, 405.0, 165.0, 46.0), (88.0, 461.0, 165.0, 46.0), (88.0, 516.0, 165.0, 46.0),
        (88.0, 569.0, 165.0, 46.0), (88.0, 623.0, 165.0, 46.0), (90.0, 664.0, 110.0, 12.0), (525.0, 373.0, 14.0, 14.0),
        (345.0, 515.0, 260.0, 45.0), (492.0, 522.0, 14.0, 14.0), (520.0, 522.0, 14.0, 14.0), (260.0, 610.0, 105.0, 110.0),
        (376.0, 610.0, 105.0, 110.0), (492.0, 610.0, 105.0, 110.0), (282.0, 681.0, 24.0, 10.0), (384.0, 681.0, 24.0, 10.0),
        (500.0, 681.0, 50.0, 10.0), (590.0, 366.0, 40.0, 10.0), (702.0, 365.0, 36.0, 10.0), (655.0, 506.0, 122.0, 22.0),
    ];
    let scale = 1.0 / 0.636;
    let place = |(x, y, w, h): (f64, f64, f64, f64)| {
        Rect::new(960.0 + (x - 375.0 - w / 2.0) * scale, 540.0 + (y - 368.0 - h / 2.0) * scale, w * scale, h * scale)
    };
    PLACES.iter().enumerate().map(|(i, &p)| Target::new(Role::Link, format!("Link {i}"), place(p))).collect()
}

/// A made-up editor with small tool buttons.
fn crowded_editor() -> Vec<Target> {
    let mut targets = Vec::new();
    let mut add = |x: f64, y: f64, w: f64, h: f64| {
        let title = format!("Tool {}", targets.len());
        targets.push(Target::new(Role::Button, title, Rect::new(x - w / 2.0, y - h / 2.0, w, h)));
    };
    (0..10).for_each(|i| add(60.0 + 62.0 * i as f64, 12.0, 52.0, 24.0));
    (0..26).for_each(|i| add(40.0 + 40.0 * i as f64, 56.0, 28.0, 28.0));
    (0..22).for_each(|i| add(28.0 + 36.0 * (i % 2) as f64, 130.0 + 36.0 * (i / 2) as f64, 28.0, 28.0));
    (0..16).for_each(|i| add(1670.0 + 62.0 * (i % 4) as f64, 150.0 + 60.0 * (i / 4) as f64, 28.0, 28.0));
    (0..8).for_each(|i| add(1770.0, 640.0 + 40.0 * i as f64, 240.0, 34.0));
    targets
}

type Method = fn(&[Target], usize, &Person, &mut Random) -> (Outcome, f64);

fn main() {
    let methods: [(&str, Method); 2] = [("mouse", mouse), ("Auphen", auphen)];
    for (page, targets) in [("News page", news_page()), ("Crowded editor", crowded_editor())] {
        println!("\n{page}, {} buttons\n", targets.len());
        println!("| Person | Method | Right first time | Missed | Wrong button | Gave up | Usual time |");
        println!("|---|---|---|---|---|---|---|");
        for person in &PEOPLE {
            for (name, method) in methods {
                let mut random = Random(88_172_645_463_325_252);
                let mut results = Vec::new();
                for goal in 0..targets.len() {
                    results.extend((0..TRIES).map(|_| method(&targets, goal, person, &mut random)));
                }
                let share = |kind| 100.0 * results.iter().filter(|(outcome, _)| *outcome == kind).count() as f64 / results.len() as f64;
                let mut times: Vec<f64> = results.iter().filter(|(outcome, _)| *outcome == Outcome::Right).map(|(_, time)| *time).collect();
                times.sort_by(f64::total_cmp);
                println!(
                    "| {} | {name} | {:.1}% | {:.1}% | {:.1}% | {:.1}% | {:.1} s |",
                    person.name,
                    share(Outcome::Right),
                    share(Outcome::Missed),
                    share(Outcome::Wrong),
                    share(Outcome::GaveUp),
                    times.get(times.len() / 2).copied().unwrap_or(f64::NAN)
                );
            }
        }
    }
}
