/// How much help a person gets. Both levels go from 0 to 3.
///
/// `mobility`: 0 full hand, 1 one hand, 2 thumb or ankle, 3 elbow or shoulder.
/// `jerk`: 0 steady, 1 occasional jitter, 2 frequent jitter, 3 strong tremor.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Tuning {
    pub dead_zone: f64,
    pub control_radius: f64,
    pub arc: f64,
    pub maximum_targets: usize,
    pub latch_delay: f64,
    pub click_delay: f64,
    pub smoothing: f64,
    pub rearm_distance: f64,
}

impl Tuning {
    pub fn new(mobility: u8, jerk: u8) -> Self {
        let m = mobility.min(3) as usize;
        let level = jerk.min(3) as usize;
        let j = level as f64;
        let arc_degrees = ([90.0, 105.0, 125.0, 150.0][m] + 10.0 * j).min(178.0);
        Self {
            dead_zone: [3.0, 4.0, 6.0, 9.0][m] + 1.5 * j,
            control_radius: [96.0, 112.0, 136.0, 164.0][m] + 10.0 * j,
            arc: f64::to_radians(arc_degrees),
            maximum_targets: ([36, 30, 22, 14][m] - 3 * level).max(8),
            latch_delay: [0.75, 0.90, 1.05, 1.25][m] + 0.18 * j,
            click_delay: [1.15, 1.35, 1.65, 2.00][m] + 0.28 * j,
            smoothing: [1.0, 0.64, 0.40, 0.24][level],
            rearm_distance: 12.0 + 7.0 * j,
        }
    }
}
