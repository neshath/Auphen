use crate::{Point, Rect, Target, Tuning};

const CAPTURE_DISTANCE: f64 = 24.0;
const SWITCH_MARGIN: f64 = 14.0;
const HORIZON: f64 = 0.18;

/// The part of the desktop the overlay covers. The dial sits in the middle.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Screen {
    pub frame: Rect,
}

impl Screen {
    pub fn origin(self) -> Point {
        self.frame.center()
    }
    fn reach(self) -> f64 {
        self.frame.w.hypot(self.frame.h)
    }
}

fn geometry_score(frame: Rect) -> f64 {
    let area = frame.area();
    if area <= 0.0 {
        return 0.0;
    }
    const IDEAL: f64 = 8_000.0;
    let ratio = area.min(IDEAL) / area.max(IDEAL);
    let aspect = (frame.w / frame.h.max(1.0)).max(frame.h / frame.w.max(1.0));
    let penalty = ((aspect - 1.0) / 12.0).clamp(0.0, 0.45);
    (ratio - penalty - if area > 180_000.0 { 0.45 } else { 0.0 }).max(0.05)
}

/// Targets in the aimed direction, best match first.
pub(crate) fn rank_by_direction(targets: &[Target], screen: Screen, intent: Point, tuning: &Tuning) -> Vec<usize> {
    let origin = screen.origin();
    let (vx, vy) = (intent.x - origin.x, intent.y - origin.y);
    let length = vx.hypot(vy);
    if length < tuning.dead_zone {
        return Vec::new();
    }
    let (ux, uy) = (vx / length, vy / length);
    let minimum = (tuning.arc / 2.0).cos();
    let predicted = Point::new(intent.x + vx * HORIZON, intent.y + vy * HORIZON);
    let stability = if length < 120.0 { 0.95 } else { 0.65 };

    let mut scored: Vec<(f64, usize)> = targets
        .iter()
        .enumerate()
        .filter_map(|(index, target)| {
            let center = target.frame.center();
            let (tx, ty) = (center.x - origin.x, center.y - origin.y);
            let reach = tx.hypot(ty);
            if reach <= 1.0 {
                return None;
            }
            let alignment = (tx * ux + ty * uy) / reach;
            if alignment < minimum {
                return None;
            }
            let distance = predicted.distance(center);
            let role = target.role.weight();
            let confidence = (0.45 * stability + 0.30 / (1.0 + distance / 250.0) + 0.15 * role).clamp(0.0, 1.0);
            let score = 0.40 * (1.0 - distance / screen.reach()).max(0.0)
                + 0.18 * (alignment + 1.0) / 2.0
                + 0.16 * role
                + 0.10 * geometry_score(target.frame)
                + 0.10 * confidence;
            Some((alignment + 0.18 * score, index))
        })
        .collect();
    scored.sort_by(|a, b| b.0.total_cmp(&a.0).then(a.1.cmp(&b.1)));
    scored.into_iter().map(|(_, index)| index).collect()
}

/// The control under or right beside the pointer.
///
/// `current` stays selected unless another one is clearly closer, so a small shake does not switch.
pub fn pick_pointed(targets: &[Target], pointer: Point, current: Option<usize>) -> Option<usize> {
    let mut best: Option<(f64, f64, usize)> = None;
    for (index, target) in targets.iter().enumerate() {
        let distance = target.frame.edge_distance(pointer);
        if distance > CAPTURE_DISTANCE {
            continue;
        }
        let candidate = (distance, target.frame.area(), index);
        // On a tie, such as a link inside a row, prefer the smaller one.
        if best.is_none_or(|b| (candidate.0, candidate.1) < (b.0, b.1)) {
            best = Some(candidate);
        }
    }
    let (distance, _, index) = best?;
    if let Some(held) = current.filter(|&held| held != index && held < targets.len()) {
        let frame = targets[held].frame;
        let held_distance = frame.edge_distance(pointer);
        let nested = frame.contains(targets[index].frame.center());
        if !nested && held_distance <= CAPTURE_DISTANCE && held_distance - distance < SWITCH_MARGIN {
            return Some(held);
        }
    }
    Some(index)
}

/// A curved path from the rim of the dial to a target.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Ray {
    pub start: Point,
    pub control1: Point,
    pub control2: Point,
    pub end: Point,
}

pub fn ray(origin: Point, end: Point, index: usize, time: f64) -> Ray {
    let reach = origin.distance(end).max(1.0);
    let rim = 88.0_f64.min(reach * 0.8);
    let start = Point::new(origin.x + (end.x - origin.x) / reach * rim, origin.y + (end.y - origin.y) / reach * rim);
    let (dx, dy) = (end.x - start.x, end.y - start.y);
    let distance = dx.hypot(dy).max(1.0);
    let (tx, ty) = (dx / distance, dy / distance);
    let (nx, ny) = (-ty, tx);
    let phase = time * 0.2 + index as f64 * 0.72;
    let side = if index.is_multiple_of(2) { 1.0 } else { -1.0 };
    let bend = (distance * 0.18).clamp(44.0, 210.0).min(distance * 0.4);
    let twist = bend * (0.82 + 0.18 * (phase * 0.9).sin()) * phase.sin() * side;
    let lane = bend * 0.16 * (index as f64 * 1.73).sin() * side;
    Ray {
        start,
        control1: Point::new(start.x + tx * distance * 0.30 + nx * twist, start.y + ty * distance * 0.30 + ny * twist),
        control2: Point::new(end.x - tx * distance * 0.28 + nx * lane, end.y - ty * distance * 0.28 + ny * lane),
        end,
    }
}
