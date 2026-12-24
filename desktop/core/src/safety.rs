use crate::Point;

const RISKY_FIRST_WORDS: [&str; 20] = [
    "delete", "remove", "erase", "discard", "send", "submit", "pay", "buy", "purchase", "transfer", "publish", "post",
    "uninstall", "format", "reset", "restart", "quit", "overwrite", "replace", "unsubscribe",
];
const RISKY_PHRASES: [&str; 10] = [
    "move to trash", "empty trash", "move to bin", "empty bin", "sign out", "log out", "shut down", "don't save",
    "place order", "clear all",
];

/// Whether a button is hard to undo. Only short titles count, so a headline is not treated as a button.
pub fn is_risky(title: &str) -> bool {
    let normalized = title.to_lowercase().replace('\u{2019}', "'");
    let words: Vec<&str> = normalized.split(|c: char| !(c.is_alphabetic() || c == '\'')).filter(|w| !w.is_empty()).collect();
    match words.first() {
        Some(first) if words.len() <= 4 => {
            let sentence = words.join(" ");
            RISKY_FIRST_WORDS.contains(first) || RISKY_PHRASES.iter().any(|phrase| sentence.contains(phrase))
        }
        _ => false,
    }
}

/// Blocks auto-click after an activation until the pointer has clearly moved.
#[derive(Clone, Copy, Debug, Default)]
pub struct RearmGate {
    anchor: Option<Point>,
}

impl RearmGate {
    pub fn hold(&mut self, at: Point) {
        self.anchor = Some(at);
    }
    pub fn release(&mut self) {
        self.anchor = None;
    }
    pub fn allows(&mut self, at: Point, distance: f64) -> bool {
        match self.anchor {
            Some(anchor) if anchor.distance(at) < distance => false,
            _ => {
                self.anchor = None;
                true
            }
        }
    }
}

/// Asks for a risky button to be chosen twice, using the same gesture as any other click.
#[derive(Clone, Debug, Default)]
pub struct ConfirmationGate {
    pending: Option<(String, f64)>,
}

impl ConfirmationGate {
    const WINDOW: f64 = 10.0;
    const MINIMUM_INTERVAL: f64 = 0.6;

    pub fn is_waiting(&self) -> bool {
        self.pending.is_some()
    }
    pub fn should_activate(&mut self, title: &str, now: f64) -> bool {
        if !is_risky(title) {
            self.pending = None;
            return true;
        }
        if let Some((pending, since)) = &self.pending {
            if pending == title && now - since <= Self::WINDOW {
                // A shaky double press must not count as the confirmation.
                if now - since < Self::MINIMUM_INTERVAL {
                    return false;
                }
                self.pending = None;
                return true;
            }
        }
        self.pending = Some((title.to_owned(), now));
        false
    }
    pub fn expire(&mut self, now: f64) {
        if self.pending.as_ref().is_some_and(|(_, since)| now - since > Self::WINDOW) {
            self.pending = None;
        }
    }
    pub fn reset(&mut self) {
        self.pending = None;
    }
}

/// Detects a modifier key tapped on its own, so shortcuts such as Ctrl+C do not open the overlay.
#[derive(Clone, Copy, Debug, Default)]
pub struct TapDetector {
    pressed_at: Option<f64>,
}

impl TapDetector {
    const MAXIMUM_HOLD: f64 = 0.6;

    pub fn pressed(&mut self, now: f64) {
        self.pressed_at.get_or_insert(now);
    }
    pub fn released(&mut self, now: f64) -> bool {
        self.pressed_at.take().is_some_and(|since| now - since <= Self::MAXIMUM_HOLD)
    }
    /// Any other key, click or scroll.
    pub fn other_input(&mut self) {
        // A far past press time spoils this hold until the key is released.
        if self.pressed_at.is_some() {
            self.pressed_at = Some(f64::NEG_INFINITY);
        }
    }
}

/// Estimates how shaky the pointer is while the hand holds a position.
#[derive(Clone, Debug, Default)]
pub struct TremorEstimator {
    amplitude: f64,
    samples: Vec<(f64, Point)>,
}

impl TremorEstimator {
    const SPAN: f64 = 1.2;
    const HALF_WINDOW: f64 = 0.125;

    pub fn level(&self) -> u8 {
        match self.amplitude {
            a if a < 1.5 => 0,
            a if a < 5.0 => 1,
            a if a < 11.0 => 2,
            _ => 3,
        }
    }

    pub fn process(&mut self, position: Point, now: f64) {
        if self.samples.last().is_some_and(|(time, _)| now <= *time) {
            return;
        }
        self.samples.push((now, position));
        self.samples.retain(|(time, _)| now - time <= Self::SPAN);
        let first = self.samples[0].0;
        if now - first < Self::SPAN * 0.8 || self.samples.len() < 16 {
            return;
        }
        // Remove the slow, intended movement and measure what is left.
        let mut start = None;
        let (mut residual, mut travel, mut count) = (0.0, 0.0_f64, 0.0);
        for (time, point) in &self.samples {
            if time - first < Self::HALF_WINDOW || now - time < Self::HALF_WINDOW {
                continue;
            }
            let (mut x, mut y, mut n) = (0.0, 0.0, 0.0);
            for (other, p) in &self.samples {
                if (other - time).abs() <= Self::HALF_WINDOW {
                    x += p.x;
                    y += p.y;
                    n += 1.0;
                }
            }
            let mean = Point::new(x / n, y / n);
            travel = travel.max(start.get_or_insert(mean).distance(mean));
            residual += point.distance(mean).powi(2);
            count += 1.0;
        }
        if count == 0.0 {
            return;
        }
        let measured = (2.0 * residual / count).sqrt();
        // Fast aiming movements are not tremor. Only learn while the hand is roughly still.
        if travel < 10.0 + measured * 2.0 {
            self.amplitude += (measured - self.amplitude) * 0.08;
        }
    }
}
