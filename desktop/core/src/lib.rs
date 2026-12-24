//! The Auphen interaction, independent of any operating system.
//!
//! Aim in a direction from the dial, lock on to a real button, then hold still for a timed click.
//! This mirrors the Swift code in `Sources/AuphenCore` and `AppCoordinator.swift`. Coordinates have
//! their origin at the top left of the screen.

mod engine;
mod safety;
mod select;
mod tuning;

pub use engine::{Config, Engine, Frame};
pub use safety::{is_risky, ConfirmationGate, RearmGate, TapDetector, TremorEstimator};
pub use select::{pick_pointed, ray, Ray, Screen};
pub use tuning::Tuning;

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Point {
    pub x: f64,
    pub y: f64,
}

impl Point {
    pub const fn new(x: f64, y: f64) -> Self {
        Self { x, y }
    }
    pub fn distance(self, other: Point) -> f64 {
        (self.x - other.x).hypot(self.y - other.y)
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

impl Rect {
    pub const fn new(x: f64, y: f64, w: f64, h: f64) -> Self {
        Self { x, y, w, h }
    }
    pub fn center(self) -> Point {
        Point::new(self.x + self.w / 2.0, self.y + self.h / 2.0)
    }
    pub fn area(self) -> f64 {
        self.w * self.h
    }
    pub fn contains(self, p: Point) -> bool {
        p.x >= self.x && p.x < self.x + self.w && p.y >= self.y && p.y < self.y + self.h
    }
    /// Distance to the nearest edge, or zero inside.
    pub fn edge_distance(self, p: Point) -> f64 {
        let dx = (self.x - p.x).max(0.0).max(p.x - (self.x + self.w));
        let dy = (self.y - p.y).max(0.0).max(p.y - (self.y + self.h));
        dx.hypot(dy)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Role {
    Button,
    MenuItem,
    Link,
    Field,
    Toggle,
    Choice,
    Row,
    Text,
    Image,
}

impl Role {
    pub(crate) fn weight(self) -> f64 {
        match self {
            Role::Button | Role::MenuItem => 1.0,
            Role::Link | Role::Field => 0.95,
            Role::Toggle | Role::Choice => 0.82,
            Role::Row => 0.58,
            Role::Text | Role::Image => 0.46,
        }
    }
}

/// A real control on screen.
#[derive(Clone, Debug, PartialEq)]
pub struct Target {
    pub frame: Rect,
    pub role: Role,
    pub title: String,
}

impl Target {
    pub fn new(role: Role, title: impl Into<String>, frame: Rect) -> Self {
        Self { frame, role, title: title.into() }
    }

    /// Identifies the control between scans.
    pub(crate) fn key(&self) -> Key {
        let c = self.frame.center();
        (self.role, self.title.clone(), c.x.round() as i64, c.y.round() as i64)
    }
}

pub(crate) type Key = (Role, String, i64, i64);
