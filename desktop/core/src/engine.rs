use crate::select::{pick_pointed, rank_by_direction, Screen};
use crate::{ConfirmationGate, Key, Point, RearmGate, Target, TremorEstimator, Tuning};

const COOLDOWN: f64 = 0.55;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Config {
    pub mobility: u8,
    pub jerk: u8,
    pub adapt_to_tremor: bool,
    pub confirm_risky: bool,
    pub maximum_targets: usize,
}

impl Default for Config {
    fn default() -> Self {
        Self { mobility: 1, jerk: 1, adapt_to_tremor: true, confirm_risky: true, maximum_targets: 24 }
    }
}

/// What to draw, and what to click, for one moment in time. Indices point into the targets passed in.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Frame {
    /// Best first. The first one is selected.
    pub ranked: Vec<usize>,
    pub lock_progress: f64,
    pub click_progress: f64,
    pub click_remaining: f64,
    pub prompt: Option<&'static str>,
    pub activate: Option<usize>,
}

/// The whole interaction as a state machine. Call `update` about 30 times a second while open.
pub struct Engine {
    config: Config,
    screen: Option<Screen>,
    smoothed: Option<Point>,
    pointed: Option<Key>,
    dwell: Option<(Key, f64)>,
    cooldown_until: f64,
    rearm: RearmGate,
    confirmation: ConfirmationGate,
    tremor: TremorEstimator,
}

impl Engine {
    pub fn new(config: Config) -> Self {
        Self {
            config,
            screen: None,
            smoothed: None,
            pointed: None,
            dwell: None,
            cooldown_until: f64::NEG_INFINITY,
            rearm: RearmGate::default(),
            confirmation: ConfirmationGate::default(),
            tremor: TremorEstimator::default(),
        }
    }

    pub fn is_open(&self) -> bool {
        self.screen.is_some()
    }

    pub fn tuning(&self) -> Tuning {
        let detected = if self.config.adapt_to_tremor { self.tremor.level() } else { 0 };
        Tuning::new(self.config.mobility, self.config.jerk.max(detected))
    }

    /// Shows the dial. Nothing is clicked until the pointer moves.
    pub fn open(&mut self, screen: Screen, pointer: Point) {
        self.screen = Some(screen);
        self.smoothed = None;
        self.pointed = None;
        self.dwell = None;
        self.cooldown_until = f64::NEG_INFINITY;
        self.confirmation.reset();
        self.rearm.hold(pointer);
    }

    pub fn close(&mut self) {
        self.screen = None;
        self.dwell = None;
        self.rearm.release();
    }

    pub fn update(&mut self, pointer: Point, targets: &[Target], now: f64) -> Frame {
        let Some(screen) = self.screen else { return Frame::default() };
        self.tremor.process(pointer, now);
        self.confirmation.expire(now);
        let tuning = self.tuning();
        let intent = self.smooth(pointer, screen.origin(), &tuning);
        let ranked = self.rank(targets, screen, intent, &tuning);
        let mut frame = Frame { ranked, click_remaining: tuning.click_delay, ..Frame::default() };

        let rearmed = self.rearm.allows(intent, tuning.rearm_distance);
        if now < self.cooldown_until {
            self.dwell = None;
            frame.prompt = Some("Clicked");
            return frame;
        }
        if !rearmed {
            self.dwell = None;
            frame.prompt = Some(if self.confirmation.is_waiting() { "Move off, then back to confirm" } else { "Move to aim" });
            return frame;
        }
        let Some(&best) = frame.ranked.first() else {
            self.dwell = None;
            return frame;
        };

        let key = targets[best].key();
        let since = match &self.dwell {
            Some((held, since)) if *held == key => *since,
            _ => {
                self.dwell = Some((key, now));
                now
            }
        };
        let elapsed = now - since;
        frame.lock_progress = (elapsed / tuning.latch_delay).clamp(0.0, 1.0);
        frame.click_progress = (elapsed / tuning.click_delay).clamp(0.0, 1.0);
        frame.click_remaining = (tuning.click_delay - elapsed).max(0.0);
        if elapsed >= tuning.click_delay {
            self.dwell = None;
            frame.activate = self.request(best, targets, intent, now);
            if frame.activate.is_none() {
                frame.prompt = Some("Move off, then back to confirm");
            }
        }
        frame
    }

    /// A physical click. Near the dial it takes the selected target, elsewhere the one under the pointer.
    pub fn click(&mut self, pointer: Point, targets: &[Target], now: f64) -> Option<usize> {
        let screen = self.screen?;
        let tuning = self.tuning();
        let index = if pointer.distance(screen.origin()) <= tuning.control_radius {
            self.rank(targets, screen, pointer, &tuning).first().copied()
        } else {
            pick_pointed(targets, pointer, None)
        }?;
        self.request(index, targets, pointer, now)
    }

    /// Call after the target was really activated, with where the pointer ended up.
    pub fn activated(&mut self, pointer: Point, now: f64) {
        self.smoothed = None;
        self.dwell = None;
        self.cooldown_until = now + COOLDOWN;
        self.rearm.hold(pointer);
    }

    fn request(&mut self, index: usize, targets: &[Target], pointer: Point, now: f64) -> Option<usize> {
        if self.config.confirm_risky && !self.confirmation.should_activate(&targets[index].title, now) {
            self.dwell = None;
            self.rearm.hold(pointer);
            return None;
        }
        // Block a second click until `activated` reports where the pointer ended up.
        self.rearm.hold(pointer);
        Some(index)
    }

    fn smooth(&mut self, pointer: Point, origin: Point, tuning: &Tuning) -> Point {
        if pointer.distance(origin) < tuning.dead_zone {
            self.smoothed = None;
            return origin;
        }
        let next = match self.smoothed {
            Some(last) => Point::new(
                last.x + (pointer.x - last.x) * tuning.smoothing,
                last.y + (pointer.y - last.y) * tuning.smoothing,
            ),
            None => pointer,
        };
        self.smoothed = Some(next);
        next
    }

    fn rank(&mut self, targets: &[Target], screen: Screen, intent: Point, tuning: &Tuning) -> Vec<usize> {
        let mut ranked = rank_by_direction(targets, screen, intent, tuning);
        self.pointed = if intent.distance(screen.origin()) > tuning.control_radius {
            let current = self.pointed.as_ref().and_then(|key| targets.iter().position(|t| t.key() == *key));
            pick_pointed(targets, intent, current).map(|index| {
                // Away from the dial, the control under the pointer wins.
                ranked.retain(|&other| other != index);
                ranked.insert(0, index);
                targets[index].key()
            })
        } else {
            None
        };
        ranked.truncate(tuning.maximum_targets.min(self.config.maximum_targets).max(1));
        ranked
    }
}
