use auphen_core::{Point, Screen, Target};
use std::time::Duration;
use tiny_skia::Pixmap;

pub type Error = Box<dyn std::error::Error + Send + Sync>;

pub enum Event {
    Toggle,
    Cancel,
    Click(Point),
    #[cfg_attr(windows, allow(dead_code))]
    Quit,
}

/// The overlay window, the pointer and the shortcut.
pub trait Platform {
    /// Shows the overlay on the screen that holds the pointer.
    fn show(&mut self) -> Result<Screen, Error>;
    fn hide(&mut self) -> Result<(), Error>;
    fn pointer(&mut self) -> Result<Point, Error>;
    fn present(&mut self, map: &Pixmap) -> Result<(), Error>;
    /// Waits up to `timeout` for something to happen.
    fn poll(&mut self, timeout: Duration) -> Result<Vec<Event>, Error>;
    /// Sends a real mouse click to the app under the overlay.
    fn click(&mut self, at: Point) -> Result<(), Error>;
    /// Lowest alpha to paint, for systems that let clicks fall through empty pixels.
    fn base_alpha(&self) -> u8 {
        0
    }
}

/// Finds the real controls of the app in front. Lives on its own thread.
pub trait Scanner {
    fn scan(&mut self) -> Result<Vec<Target>, Error>;
    /// Presses a control from the last scan. Returns false if it has to be clicked instead.
    fn press(&mut self, index: usize) -> bool;
}
