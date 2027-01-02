//! Draws the dial, the glowing paths and the status panel.

use auphen_core::{ray, Frame, Point, Rect, Target, Tuning};
use tiny_skia::{
    Color, FillRule, GradientStop, LineCap, Paint, Path, PathBuilder, Pixmap, PixmapPaint, PremultipliedColorU8, RadialGradient, SpreadMode, Stroke, StrokeDash, Transform,
};

type Rgb = (u8, u8, u8);
const TEAL: Rgb = (53, 234, 210);
const VIOLET: Rgb = (166, 120, 255);
const BLUE: Rgb = (90, 170, 255);
const PEARL: Rgb = (230, 247, 255);
const WHITE: Rgb = (255, 255, 255);
const INK: Rgb = (8, 16, 26);
/// Always-on, matching the macOS overlay default for `showLabels`.
const SHOW_LABELS: bool = true;
const CHIP_HEIGHT: f32 = 25.0;
/// Between a chip and its own button. Other buttons stay at least this far away, so a name is never
/// closer to the wrong one.
const CHIP_GAP: f32 = 10.0;
const CHIP_MIN_WIDTH: f32 = 70.0;
const CHIP_MAX_WIDTH: f32 = 270.0;
const CHIP_PAD: f32 = 24.0;
const CHIP_RADIUS: f32 = 12.5;
const CHIP_TEXT: f32 = 11.5;
const CHIP_SELECTED_TEXT: f32 = 12.0;

pub struct Painter {
    regular: fontdue::Font,
    bold: fontdue::Font,
    /// Lowest alpha of every pixel. Windows lets clicks fall through fully transparent pixels.
    pub base_alpha: u8,
}

pub struct Scene<'a> {
    pub origin: Point,
    pub targets: &'a [Target],
    pub frame: &'a Frame,
    pub tuning: Tuning,
    pub time: f64,
}

fn paint(rgb: Rgb, alpha: f32) -> Paint<'static> {
    let mut paint = Paint { anti_alias: true, ..Paint::default() };
    paint.set_color_rgba8(rgb.0, rgb.1, rgb.2, (alpha.clamp(0.0, 1.0) * 255.0) as u8);
    paint
}

fn line(width: f32) -> Stroke {
    Stroke { width, line_cap: LineCap::Round, ..Stroke::default() }
}

fn circle(center: Point, radius: f32) -> Option<Path> {
    PathBuilder::from_circle(center.x as f32, center.y as f32, radius)
}

fn rounded(x: f32, y: f32, w: f32, h: f32, r: f32) -> Option<Path> {
    let r = r.min(w / 2.0).min(h / 2.0);
    let k = r * 0.5523;
    let mut b = PathBuilder::new();
    b.move_to(x + r, y);
    b.line_to(x + w - r, y);
    b.cubic_to(x + w - r + k, y, x + w, y + r - k, x + w, y + r);
    b.line_to(x + w, y + h - r);
    b.cubic_to(x + w, y + h - r + k, x + w - r + k, y + h, x + w - r, y + h);
    b.line_to(x + r, y + h);
    b.cubic_to(x + r - k, y + h, x, y + h - r + k, x, y + h - r);
    b.line_to(x, y + r);
    b.cubic_to(x, y + r - k, x + r - k, y, x + r, y);
    b.close();
    b.finish()
}

/// Where a line from `from` to the middle of the button meets its edge.
fn edge_towards(frame: Rect, from: Point) -> Point {
    let c = frame.center();
    let (dx, dy) = (from.x - c.x, from.y - c.y);
    let scale = (frame.w / 2.0 / dx.abs().max(1e-6)).min(frame.h / 2.0 / dy.abs().max(1e-6)).min(1.0);
    Point::new(c.x + dx * scale, c.y + dy * scale)
}

/// Selected path (rank 0) and the next strongest matches. macOS uses
/// `index == 0 || confidence > 0.84`, or `index < 3` for learned targets.
fn should_show_label(title: &str, rank: usize) -> bool {
    SHOW_LABELS && !title.trim().is_empty() && rank < 3
}

/// Whether two boxes come closer than `dx` sideways and `dy` up or down.
fn too_close(a: Rect, b: Rect, dx: f64, dy: f64) -> bool {
    a.x < b.x + b.w + dx && a.x + a.w + dx > b.x && a.y < b.y + b.h + dy && a.y + a.h + dy > b.y
}

fn holds(outer: Rect, inner: Rect) -> bool {
    outer.x <= inner.x && outer.y <= inner.y && outer.x + outer.w >= inner.x + inner.w && outer.y + outer.h >= inner.y + inner.h
}

/// Finds room for a chip beside the button, on the path side first, and otherwise above or below it.
/// `others` are the other buttons and `drawn` is what the overlay shows already.
fn label_chip_box(frame: Rect, origin: Point, (w, h): (f64, f64), (map_w, map_h): (f64, f64), others: &[Rect], drawn: &[Rect]) -> Option<Rect> {
    let (gap, margin) = (CHIP_GAP as f64, 8.0);
    let center = frame.center();
    let beside_y = center.y - h / 2.0;
    let middle_x = (center.x - w / 2.0).clamp(margin, (map_w - margin - w).max(margin));
    let (right, left) = ((frame.x + frame.w + gap, beside_y), (frame.x - gap - w, beside_y));
    // Away from the dial first, so the chip does not hide the end of the path.
    let (above, below) = ((middle_x, frame.y - gap - h), (middle_x, frame.y + frame.h + gap));
    let sides = if center.x < origin.x { [right, left] } else { [left, right] };
    let ends = if center.y < origin.y { [above, below] } else { [below, above] };
    // Rows of a list are close together, so a chip beside a button may come nearer to the next row.
    let candidates = sides.map(|spot| (spot, 4.0)).into_iter().chain(ends.map(|spot| (spot, gap)));
    candidates.map(|((x, y), clear)| (Rect::new(x, y, w, h), clear)).find_map(|(chip, clear)| {
        let on_screen = chip.x >= margin && chip.y >= margin && chip.x + w <= map_w - margin && chip.y + h <= map_h - margin;
        let free = !too_close(chip, frame, 0.0, 0.0)
            && !others.iter().any(|&other| too_close(chip, other, gap, clear))
            && !drawn.iter().any(|&other| too_close(chip, other, 4.0, 4.0));
        (on_screen && free).then_some(chip)
    })
}

fn side_color(frame: Rect, origin: Point) -> Rgb {
    match frame.center().x - origin.x {
        dx if dx > 48.0 => VIOLET,
        dx if dx < -48.0 => TEAL,
        _ => BLUE,
    }
}

/// Sits where the panel hides the fewest buttons.
fn panel_box(scene: &Scene, map_w: f64, map_h: f64) -> Rect {
    let (w, h) = (300.0, 150.0);
    let gap = scene.tuning.control_radius + 26.0;
    let spots = [(-w / 2.0, gap), (-w / 2.0, -gap - h), (gap, -h / 2.0), (-gap - w, -h / 2.0)];
    let fits = |b: Rect| b.x >= 8.0 && b.y >= 8.0 && b.x + w <= map_w - 8.0 && b.y + h <= map_h - 8.0;
    let hidden = |b: Rect| scene.targets.iter().filter(|target| too_close(b, target.frame, 0.0, 0.0)).count();
    spots
        .iter()
        .map(|(dx, dy)| Rect::new(scene.origin.x + dx, scene.origin.y + dy, w, h))
        .min_by_key(|&b| (!fits(b), hidden(b)))
        .unwrap_or(Rect::new(8.0, 8.0, w, h))
}

struct Chip {
    frame: Rect,
    text: String,
    color: Rgb,
    selected: bool,
}

impl Painter {
    pub fn new() -> Self {
        let load = |bytes: &[u8]| fontdue::Font::from_bytes(bytes, fontdue::FontSettings::default()).expect("bundled font is valid");
        Self {
            regular: load(include_bytes!("../assets/Inter-Regular.otf")),
            bold: load(include_bytes!("../assets/Inter-SemiBold.otf")),
            base_alpha: 0,
        }
    }

    pub fn draw(&self, map: &mut Pixmap, scene: &Scene) {
        map.fill(Color::from_rgba8(0, 0, 0, self.base_alpha));
        let selected = scene.frame.ranked.first().copied();
        for (index, &target) in scene.frame.ranked.iter().enumerate().rev() {
            let frame = scene.targets[target].frame;
            let end = edge_towards(frame, scene.origin);
            let color = side_color(frame, scene.origin);
            let is_selected = Some(target) == selected;
            self.path(map, scene, end, index, color, is_selected);
            if is_selected {
                self.outline(map, frame, color);
            }
        }
        let panel = panel_box(scene, map.width() as f64, map.height() as f64);
        for chip in self.place_chips(scene, panel, map.width() as f64, map.height() as f64).iter().rev() {
            self.label_chip(map, chip);
        }
        self.dial(map, scene);
        self.panel(map, scene, panel, selected.map(|index| scene.targets[index].title.as_str()));
    }

    fn path(&self, map: &mut Pixmap, scene: &Scene, end: Point, index: usize, color: Rgb, selected: bool) {
        let r = ray(scene.origin, end, index, scene.time);
        let mut b = PathBuilder::new();
        b.move_to(r.start.x as f32, r.start.y as f32);
        b.cubic_to(
            r.control1.x as f32,
            r.control1.y as f32,
            r.control2.x as f32,
            r.control2.y as f32,
            r.end.x as f32,
            r.end.y as f32,
        );
        let Some(path) = b.finish() else { return };
        // The dark layer underneath keeps the path visible on light apps.
        let layers: &[(f32, f32, Rgb)] = if selected {
            &[(24.0, 0.12, color), (13.0, 0.26, INK), (7.0, 1.0, color), (2.4, 1.0, WHITE)]
        } else {
            &[(5.0, 0.22, INK), (2.0, 0.85, color)]
        };
        for (width, alpha, rgb) in layers {
            map.stroke_path(&path, &paint(*rgb, *alpha), &line(*width), Transform::identity(), None);
        }
        let dots: &[(f32, f32, Rgb)] =
            if selected { &[(9.0, 0.5, INK), (7.5, 1.0, color), (3.5, 1.0, WHITE)] } else { &[(6.0, 0.35, INK), (4.5, 1.0, color)] };
        for (radius, alpha, rgb) in dots {
            if let Some(dot) = circle(end, *radius) {
                map.fill_path(&dot, &paint(*rgb, *alpha), FillRule::Winding, Transform::identity(), None);
            }
        }
    }

    /// Chooses where the names go, strongest first. A name without room is left out. The panel always
    /// names the selected button.
    fn place_chips(&self, scene: &Scene, panel: Rect, map_w: f64, map_h: f64) -> Vec<Chip> {
        let o = scene.origin;
        let mut drawn = vec![panel, Rect::new(o.x - 88.0, o.y - 88.0, 176.0, 176.0)];
        let mut chips = Vec::new();
        for (rank, &index) in scene.frame.ranked.iter().enumerate() {
            let Target { frame, title, .. } = &scene.targets[index];
            if !should_show_label(title, rank) {
                continue;
            }
            let selected = rank == 0;
            let size = if selected { CHIP_SELECTED_TEXT } else { CHIP_TEXT };
            let shown = self.fit_line(title.trim(), size, selected, CHIP_MAX_WIDTH - CHIP_PAD);
            let width = (self.line_width(&shown, size, selected) + CHIP_PAD).clamp(CHIP_MIN_WIDTH, CHIP_MAX_WIDTH);
            // A list row around the button, or a link inside it, is not a neighbour.
            let others: Vec<Rect> =
                scene.targets.iter().map(|t| t.frame).filter(|&other| !holds(other, *frame) && !holds(*frame, other)).collect();
            let size = (width as f64, CHIP_HEIGHT as f64);
            if let Some(place) = label_chip_box(*frame, o, size, (map_w, map_h), &others, &drawn) {
                drawn.push(place);
                chips.push(Chip { frame: place, text: shown.into_iter().collect(), color: side_color(*frame, o), selected });
            }
        }
        chips
    }

    fn label_chip(&self, map: &mut Pixmap, chip: &Chip) {
        let (x, y, w, h) = (chip.frame.x as f32, chip.frame.y as f32, chip.frame.w as f32, chip.frame.h as f32);
        let (fill, border, size) = if chip.selected {
            (((20, 30, 44), 0.88), (PEARL, 0.70), CHIP_SELECTED_TEXT)
        } else {
            (((26, 41, 61), 0.74), (WHITE, 0.32), CHIP_TEXT)
        };
        if chip.selected {
            if let Some(glow) = rounded(x - 2.0, y - 2.0, w + 4.0, h + 4.0, CHIP_RADIUS + 2.0) {
                map.fill_path(&glow, &paint(chip.color, 0.22), FillRule::Winding, Transform::identity(), None);
            }
        }
        if let Some(shape) = rounded(x, y, w, h, CHIP_RADIUS) {
            map.fill_path(&shape, &paint(fill.0, fill.1), FillRule::Winding, Transform::identity(), None);
            map.stroke_path(&shape, &paint(border.0, border.1), &line(1.0), Transform::identity(), None);
        }
        self.text(map, &chip.text, x + 12.0, y + 17.0, size, chip.selected, WHITE, w - 20.0);
    }

    /// Outlines the selected button without covering its label.
    fn outline(&self, map: &mut Pixmap, frame: Rect, color: Rgb) {
        let gap = 4.0;
        let (x, y) = (frame.x as f32 - gap, frame.y as f32 - gap);
        let Some(shape) = rounded(x, y, frame.w as f32 + gap * 2.0, frame.h as f32 + gap * 2.0, 9.0) else { return };
        for (width, alpha, rgb) in [(14.0, 0.16, color), (7.0, 0.40, INK), (3.5, 1.0, color)] {
            map.stroke_path(&shape, &paint(rgb, alpha), &line(width), Transform::identity(), None);
        }
    }

    fn dial(&self, map: &mut Pixmap, scene: &Scene) {
        let o = scene.origin;
        let glow = |map: &mut Pixmap, radius: f32, stops: Vec<GradientStop>| {
            let center = tiny_skia::Point::from_xy(o.x as f32, o.y as f32);
            let shader = RadialGradient::new(center, center, radius, stops, SpreadMode::Pad, Transform::identity());
            if let (Some(shader), Some(shape)) = (shader, circle(o, radius)) {
                let paint = Paint { shader, anti_alias: true, ..Paint::default() };
                map.fill_path(&shape, &paint, FillRule::Winding, Transform::identity(), None);
            }
        };
        let stop = |at, (r, g, b): Rgb, a| GradientStop::new(at, Color::from_rgba8(r, g, b, a));
        glow(map, scene.tuning.control_radius as f32 + 40.0, vec![stop(0.0, PEARL, 70), stop(0.55, TEAL, 28), stop(1.0, TEAL, 0)]);
        if let Some(rim) = circle(o, scene.tuning.control_radius as f32) {
            map.stroke_path(&rim, &paint(INK, 0.18), &line(4.0), Transform::identity(), None);
            let stroke = Stroke { dash: StrokeDash::new(vec![5.0, 10.0], scene.time as f32 * 6.0), ..line(1.4) };
            map.stroke_path(&rim, &paint(PEARL, 0.55), &stroke, Transform::identity(), None);
        }
        if let Some(face) = circle(o, 66.0) {
            map.fill_path(&face, &paint((15, 27, 38), 0.80), FillRule::Winding, Transform::identity(), None);
            map.stroke_path(&face, &paint(PEARL, 0.55), &line(1.6), Transform::identity(), None);
        }
        for tick in 0..16 {
            let angle = tick as f64 * std::f64::consts::PI / 8.0;
            let major = tick % 4 == 0;
            let (inner, outer) = (72.0, if major { 86.0 } else { 80.0 });
            let mut b = PathBuilder::new();
            b.move_to((o.x + angle.cos() * inner) as f32, (o.y + angle.sin() * inner) as f32);
            b.line_to((o.x + angle.cos() * outer) as f32, (o.y + angle.sin() * outer) as f32);
            if let Some(path) = b.finish() {
                map.stroke_path(&path, &paint(TEAL, if major { 1.0 } else { 0.7 }), &line(if major { 2.0 } else { 1.2 }), Transform::identity(), None);
            }
        }
        // The timer runs around the dial, so it is visible without looking at the panel.
        self.arc(map, o, 60.0, scene.frame.click_progress);
        glow(map, 34.0, vec![stop(0.0, (255, 255, 255), 250), stop(0.5, (213, 211, 238), 240), stop(1.0, (127, 116, 173), 210)]);
    }

    fn arc(&self, map: &mut Pixmap, center: Point, radius: f64, progress: f64) {
        if progress <= 0.01 {
            return;
        }
        let steps = (progress * 60.0).ceil() as usize;
        let mut b = PathBuilder::new();
        for step in 0..=steps {
            let angle = -std::f64::consts::FRAC_PI_2 + std::f64::consts::TAU * progress * step as f64 / steps as f64;
            let (x, y) = ((center.x + radius * angle.cos()) as f32, (center.y + radius * angle.sin()) as f32);
            if step == 0 {
                b.move_to(x, y)
            } else {
                b.line_to(x, y)
            }
        }
        if let Some(path) = b.finish() {
            map.stroke_path(&path, &paint(TEAL, 0.95), &line(5.0), Transform::identity(), None);
        }
    }

    fn panel(&self, map: &mut Pixmap, scene: &Scene, place: Rect, title: Option<&str>) {
        let (x, y, w, h) = (place.x as f32, place.y as f32, place.w as f32, place.h as f32);
        if let Some(shape) = rounded(x, y, w, h, 18.0) {
            map.fill_path(&shape, &paint((20, 30, 44), 0.90), FillRule::Winding, Transform::identity(), None);
            map.stroke_path(&shape, &paint(PEARL, 0.40), &line(1.2), Transform::identity(), None);
        }
        let (left, white) = (x + 20.0, WHITE);
        self.text(map, title.unwrap_or("Aim at a button"), left, y + 34.0, 20.0, true, white, w - 40.0);
        let frame = scene.frame;
        let lock = if frame.lock_progress >= 1.0 { "Locked" } else { "Lock" };
        self.text(map, lock, left, y + 62.0, 14.0, false, white, w - 40.0);
        self.bar(map, left, y + 70.0, w - 40.0, frame.lock_progress as f32);
        let click = match frame.prompt {
            Some(prompt) => prompt.to_owned(),
            None => format!("Click in {:.1}s", frame.click_remaining),
        };
        self.text(map, &click, left, y + 106.0, 14.0, false, white, w - 40.0);
        self.bar(map, left, y + 114.0, w - 40.0, frame.click_progress as f32);
    }

    fn bar(&self, map: &mut Pixmap, x: f32, y: f32, w: f32, progress: f32) {
        for (width, alpha, rgb) in [(w, 0.18, (255, 255, 255)), (w * progress, 1.0, TEAL)] {
            if width >= 1.0 {
                if let Some(shape) = rounded(x, y, width, 7.0, 3.5) {
                    map.fill_path(&shape, &paint(rgb, alpha), FillRule::Winding, Transform::identity(), None);
                }
            }
        }
    }

    fn fit_line(&self, text: &str, size: f32, bold: bool, max_width: f32) -> Vec<char> {
        let font = if bold { &self.bold } else { &self.regular };
        let measure = |c: char| font.metrics(c, size).advance_width;
        let clean: Vec<char> = text.chars().map(|c| if c.is_whitespace() { ' ' } else { c }).collect();
        if clean.iter().map(|&c| measure(c)).sum::<f32>() <= max_width {
            return clean;
        }
        let mut width = measure('\u{2026}');
        let mut shown: Vec<char> = clean
            .into_iter()
            .take_while(|&c| {
                width += measure(c);
                width <= max_width
            })
            .collect();
        shown.push('\u{2026}');
        shown
    }

    fn line_width(&self, chars: &[char], size: f32, bold: bool) -> f32 {
        let font = if bold { &self.bold } else { &self.regular };
        chars.iter().map(|&c| font.metrics(c, size).advance_width).sum()
    }

    #[allow(clippy::too_many_arguments)]
    fn text(&self, map: &mut Pixmap, text: &str, x: f32, baseline: f32, size: f32, bold: bool, rgb: Rgb, max_width: f32) {
        let font = if bold { &self.bold } else { &self.regular };
        let shown = self.fit_line(text, size, bold, max_width);
        let mut pen = x;
        for c in shown {
            let (metrics, coverage) = font.rasterize(c, size);
            if let Some(mut glyph) = Pixmap::new(metrics.width as u32, metrics.height as u32) {
                for (pixel, &a) in glyph.pixels_mut().iter_mut().zip(&coverage) {
                    let mul = |v: u8| (v as u16 * a as u16 / 255) as u8;
                    *pixel = PremultipliedColorU8::from_rgba(mul(rgb.0), mul(rgb.1), mul(rgb.2), a).unwrap_or(PremultipliedColorU8::TRANSPARENT);
                }
                let top = baseline - metrics.ymin as f32 - metrics.height as f32;
                map.draw_pixmap((pen + metrics.xmin as f32).round() as i32, top.round() as i32, glyph.as_ref(), &PixmapPaint::default(), Transform::identity(), None);
            }
            pen += metrics.advance_width;
        }
    }
}

#[cfg(target_os = "linux")]
/// The part of the picture that is not empty, for desktops that cannot blend windows.
pub fn opaque_rows(map: &Pixmap, threshold: u8) -> Vec<u8> {
    let stride = (map.width() as usize).div_ceil(32) * 4;
    let mut bits = vec![0u8; stride * map.height() as usize];
    for (y, row) in map.pixels().chunks_exact(map.width() as usize).enumerate() {
        for (x, pixel) in row.iter().enumerate() {
            if pixel.alpha() > threshold {
                bits[y * stride + x / 8] |= 1 << (x % 8);
            }
        }
    }
    bits
}

#[cfg(test)]
mod tests {
    use super::*;
    use auphen_core::Role;

    const MAP_W: u32 = 1200;
    const MAP_H: u32 = 800;

    fn button(title: &str, x: f64, y: f64, w: f64, h: f64) -> Target {
        Target::new(Role::Button, title, Rect::new(x, y, w, h))
    }

    fn render(targets: &[Target], ranked: Vec<usize>) -> (Pixmap, Point) {
        let painter = Painter::new();
        let mut map = Pixmap::new(MAP_W, MAP_H).expect("test pixmap");
        let origin = Point::new(600.0, 400.0);
        let frame = Frame { ranked, click_remaining: 1.0, ..Frame::default() };
        painter.draw(&mut map, &Scene { origin, targets, frame: &frame, tuning: Tuning::new(1, 1), time: 0.0 });
        (map, origin)
    }

    fn chip_metrics(painter: &Painter, title: &str, selected: bool) -> (f32, f32) {
        let size = if selected { CHIP_SELECTED_TEXT } else { CHIP_TEXT };
        let shown = painter.fit_line(title.trim(), size, selected, CHIP_MAX_WIDTH - CHIP_PAD);
        let text_w = painter.line_width(&shown, size, selected);
        ((text_w + CHIP_PAD).clamp(CHIP_MIN_WIDTH, CHIP_MAX_WIDTH), CHIP_HEIGHT)
    }

    fn sample(map: &Pixmap, x: f32, y: f32) -> PremultipliedColorU8 {
        let x = x.round().clamp(0.0, map.width() as f32 - 1.0) as u32;
        let y = y.round().clamp(0.0, map.height() as f32 - 1.0) as u32;
        map.pixel(x, y).expect("pixel in bounds")
    }

    fn is_chip_fill(pixel: PremultipliedColorU8) -> bool {
        pixel.alpha() > 60 && pixel.red() < 90 && pixel.green() < 100 && pixel.blue() < 130
    }

    fn chip_box(painter: &Painter, frame: Rect, origin: Point, title: &str, selected: bool) -> (f32, f32, f32, f32) {
        let (w, h) = chip_metrics(painter, title, selected);
        let place = label_chip_box(frame, origin, (w as f64, h as f64), (MAP_W as f64, MAP_H as f64), &[], &[]).expect("chip fits on the map");
        (place.x as f32, place.y as f32, place.w as f32, place.h as f32)
    }

    fn fill_count(map: &Pixmap, x: f32, y: f32, w: f32, h: f32) -> usize {
        let x0 = x.round().max(0.0) as u32;
        let y0 = y.round().max(0.0) as u32;
        let x1 = (x + w).round().clamp(0.0, map.width() as f32) as u32;
        let y1 = (y + h).round().clamp(0.0, map.height() as f32) as u32;
        let mut n = 0;
        for py in y0..y1 {
            for px in x0..x1 {
                if is_chip_fill(map.pixel(px, py).expect("pixel in bounds")) {
                    n += 1;
                }
            }
        }
        n
    }

    fn interior_clear(map: &Pixmap, frame: Rect) {
        let inset = 14.0;
        let x0 = (frame.x + inset).ceil() as u32;
        let y0 = (frame.y + inset).ceil() as u32;
        let x1 = (frame.x + frame.w - inset).floor() as u32;
        let y1 = (frame.y + frame.h - inset).floor() as u32;
        assert!(x1 > x0 && y1 > y0, "button too small to sample interior");
        for y in y0..y1 {
            for x in x0..x1 {
                let alpha = map.pixel(x, y).expect("pixel in bounds").alpha();
                assert_eq!(alpha, 0, "button interior should stay uncovered at {x},{y}");
            }
        }
    }

    #[test]
    fn titled_paths_draw_name_chips_near_the_path_end() {
        let painter = Painter::new();
        let save = button("Save", 1000.0, 80.0, 88.0, 40.0);
        let open = button("Open", 1000.0, 220.0, 88.0, 40.0);
        let print = button("Print", 1000.0, 360.0, 88.0, 40.0);
        let help = button("Help", 1000.0, 620.0, 88.0, 40.0);
        let targets = [save.clone(), open.clone(), print.clone(), help.clone()];
        let (map, origin) = render(&targets, vec![0, 1, 2, 3]);

        for (target, selected, title) in [(&save, true, "Save"), (&open, false, "Open"), (&print, false, "Print")] {
            let (x, y, w, h) = chip_box(&painter, target.frame, origin, title, selected);
            let end = edge_towards(target.frame, origin);
            let cx = x + w / 2.0;
            let cy = y + h / 2.0;
            let dist = (cx as f64 - end.x).hypot(cy as f64 - end.y);
            assert!(dist < 90.0, "{title} chip should sit near the path end, distance {dist}");
            assert!(fill_count(&map, x, y, w, h) > 200, "{title} should rasterize a chip near the path end");
            assert!(is_chip_fill(sample(&map, x + w - 6.0, y + 4.0)), "{title} chip padding should be filled");
        }

        let (sx, sy, sw, _) = chip_box(&painter, save.frame, origin, "Save", true);
        let (ox, oy, ow, _) = chip_box(&painter, open.frame, origin, "Open", false);
        let selected = sample(&map, sx + sw - 6.0, sy + 4.0);
        let match_chip = sample(&map, ox + ow - 6.0, oy + 4.0);
        assert!(selected.alpha() > match_chip.alpha(), "selected chip should be stronger than a match chip");

        let (hx, hy, hw, hh) = chip_box(&painter, help.frame, origin, "Help", false);
        assert!(fill_count(&map, hx, hy, hw, hh) < 40, "weaker ranked paths should not get a name chip");
    }

    #[test]
    fn empty_and_unlabeled_targets_do_not_draw_chips_or_panic() {
        let painter = Painter::new();
        let blank = button("", 1000.0, 80.0, 88.0, 40.0);
        let spaces = button("   ", 1000.0, 220.0, 88.0, 40.0);
        let named = button("Save", 1000.0, 80.0, 88.0, 40.0);
        let (blank_map, origin) = render(&[blank.clone(), spaces.clone()], vec![0, 1]);

        let (x, y, w, h) = chip_box(&painter, named.frame, origin, "Save", true);
        assert_eq!(fill_count(&blank_map, x, y, w, h), 0, "empty title must not draw an empty chip");

        let (sx, sy, sw, sh) = chip_box(&painter, spaces.frame, origin, "Open", false);
        assert_eq!(fill_count(&blank_map, sx, sy, sw, sh), 0, "whitespace title must not draw an empty chip");

        let (named_map, _) = render(std::slice::from_ref(&named), vec![0]);
        assert!(fill_count(&named_map, x, y, w, h) > 200, "the same place should fill when the button is named");
    }

    #[test]
    fn chips_leave_the_button_interior_uncovered() {
        let save = button("Save document", 1000.0, 70.0, 120.0, 64.0);
        let open = button("Open", 1000.0, 220.0, 120.0, 64.0);
        let (map, _) = render(&[save.clone(), open.clone()], vec![0, 1]);
        interior_clear(&map, save.frame);
        interior_clear(&map, open.frame);
    }

    /// Chips for these targets, each with the button it names.
    fn chips(targets: &[Target], ranked: Vec<usize>) -> Vec<(Rect, usize)> {
        let frame = Frame { ranked: ranked.clone(), ..Frame::default() };
        let scene = Scene { origin: Point::new(600.0, 400.0), targets, frame: &frame, tuning: Tuning::new(1, 1), time: 0.0 };
        let panel = panel_box(&scene, MAP_W as f64, MAP_H as f64);
        let owner = |text: &str| ranked.iter().copied().find(|&index| targets[index].title == text).expect("a chip names a ranked button");
        Painter::new().place_chips(&scene, panel, MAP_W as f64, MAP_H as f64).iter().map(|chip| (chip.frame, owner(&chip.text))).collect()
    }

    fn distance(a: Rect, b: Rect) -> f64 {
        let dx = (a.x - b.x - b.w).max(b.x - a.x - a.w).max(0.0);
        dx.hypot((a.y - b.y - b.h).max(b.y - a.y - a.h).max(0.0))
    }

    #[test]
    fn chips_never_sit_on_or_nearer_to_another_button() {
        // Toolbars of icons and of wide buttons, above, beside and below the dial, at the edge and stacked.
        for (w, gap) in [(28.0, 4.0), (62.0, 8.0), (62.0, 100.0), (150.0, 30.0)] {
            for y in [2.0, 110.0, 390.0, 700.0, 770.0] {
                for rows in [1, 2] {
                    let titles = ["New", "Open", "Save", "Share", "Export as a very long name that is cut", "Delete"];
                    let targets: Vec<Target> = (0..rows)
                        .flat_map(|row| titles.iter().enumerate().map(move |(column, title)| (row, column, title)))
                        .map(|(row, column, title)| {
                            button(&format!("{title}{row}"), 20.0 + column as f64 * (w + gap), y + row as f64 * 34.0, w, 28.0)
                        })
                        .collect();
                    for first in 0..targets.len() {
                        let ranked: Vec<usize> = (0..3).map(|step| (first + step) % targets.len()).filter(|&i| !targets[i].title.starts_with("Export")).collect();
                        let chips = chips(&targets, ranked);
                        for (at, &(chip, owner)) in chips.iter().enumerate() {
                            let own = distance(chip, targets[owner].frame);
                            assert!(own > 0.0, "{} is covered by its own name", targets[owner].title);
                            for (index, other) in targets.iter().enumerate().filter(|&(index, _)| index != owner) {
                                let near = distance(chip, other.frame);
                                assert!(near >= own, "the name of {} is {near} from {}, and {own} from its own button ({index})", targets[owner].title, other.title);
                            }
                            assert!(chips[..at].iter().all(|&(earlier, _)| distance(chip, earlier) > 0.0), "names overlap");
                        }
                    }
                }
            }
        }
    }

    #[test]
    fn the_selected_button_in_a_toolbar_gets_its_name_above_it() {
        let targets: Vec<Target> =
            ["New", "Open", "Save", "Share"].iter().enumerate().map(|(i, title)| button(title, 40.0 + i as f64 * 40.0, 110.0, 32.0, 32.0)).collect();
        let (chip, owner) = chips(&targets, vec![2, 1, 3])[0];
        assert_eq!(owner, 2);
        assert!(chip.y + chip.h < targets[2].frame.y);
        assert!((chip.center().x - targets[2].frame.center().x).abs() < 1.0);
    }

    #[test]
    fn a_button_inside_a_list_row_still_gets_its_name() {
        let rows = (0..3).map(|i| Target::new(Role::Row, format!("Message {i}"), Rect::new(700.0, 100.0 + i as f64 * 40.0, 400.0, 40.0)));
        let mut targets: Vec<Target> = rows.collect();
        targets.push(button("Star", 1060.0, 146.0, 28.0, 28.0));
        let (chip, owner) = chips(&targets, vec![3])[0];
        assert_eq!(owner, 3);
        assert!(holds(targets[1].frame, chip), "the name stays in its own row");
    }
}
