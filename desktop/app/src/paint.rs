//! Draws the dial, the glowing paths and the status panel.

use auphen_core::{ray, Frame, Point, Target, Tuning};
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
fn edge_towards(frame: auphen_core::Rect, from: Point) -> Point {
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

fn covers_button(x: f32, y: f32, w: f32, h: f32, frame: auphen_core::Rect) -> bool {
    let (fx, fy, fw, fh) = (frame.x as f32, frame.y as f32, frame.w as f32, frame.h as f32);
    x < fx + fw && x + w > fx && y < fy + fh && y + h > fy
}

fn clamp_chip(x: f32, y: f32, w: f32, h: f32, map_w: f32, map_h: f32) -> (f32, f32) {
    let margin = 8.0;
    (x.clamp(margin, (map_w - margin - w).max(margin)), y.clamp(margin, (map_h - margin - h).max(margin)))
}

/// Place the chip beside the control, on the path-end side, without covering the button.
fn label_chip_box(frame: auphen_core::Rect, origin: Point, chip_w: f32, chip_h: f32, map_w: u32, map_h: u32) -> Option<(f32, f32, f32, f32)> {
    let map_w = map_w as f32;
    let map_h = map_h as f32;
    let toward_origin = frame.center().x < origin.x;
    let y = frame.center().y as f32 - 11.0;
    let right = frame.x as f32 + frame.w as f32 + CHIP_GAP;
    let left = frame.x as f32 - CHIP_GAP - chip_w;
    let candidates = if toward_origin { [right, left] } else { [left, right] };
    for x in candidates {
        let (x, y) = clamp_chip(x, y, chip_w, chip_h, map_w, map_h);
        if !covers_button(x, y, chip_w, chip_h, frame) {
            return Some((x, y, chip_w, chip_h));
        }
    }
    None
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
            let item = &scene.targets[target];
            let frame = item.frame;
            let end = edge_towards(frame, scene.origin);
            let color = match frame.center().x - scene.origin.x {
                dx if dx > 48.0 => VIOLET,
                dx if dx < -48.0 => TEAL,
                _ => BLUE,
            };
            let is_selected = Some(target) == selected;
            self.path(map, scene, end, index, color, is_selected);
            if is_selected {
                self.outline(map, frame, color);
            }
            if should_show_label(&item.title, index) {
                self.label_chip(map, scene.origin, frame, &item.title, color, is_selected);
            }
        }
        self.dial(map, scene);
        self.panel(map, scene, selected.map(|index| scene.targets[index].title.as_str()));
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

    /// Name chip at the path end, beside the control so the button interior stays visible.
    fn label_chip(&self, map: &mut Pixmap, origin: Point, frame: auphen_core::Rect, title: &str, color: Rgb, selected: bool) {
        let title = title.trim();
        if title.is_empty() {
            return;
        }
        let size = if selected { CHIP_SELECTED_TEXT } else { CHIP_TEXT };
        let shown = self.fit_line(title, size, selected, CHIP_MAX_WIDTH - CHIP_PAD);
        if shown.is_empty() {
            return;
        }
        let text_w = self.line_width(&shown, size, selected);
        let chip_w = (text_w + CHIP_PAD).clamp(CHIP_MIN_WIDTH, CHIP_MAX_WIDTH);
        let Some((x, y, w, h)) = label_chip_box(frame, origin, chip_w, CHIP_HEIGHT, map.width(), map.height()) else {
            return;
        };
        let fill = if selected { ((20, 30, 44), 0.88) } else { ((26, 41, 61), 0.46) };
        let border = if selected { (PEARL, 0.70) } else { (WHITE, 0.32) };
        if selected {
            if let Some(glow) = rounded(x - 2.0, y - 2.0, w + 4.0, h + 4.0, CHIP_RADIUS + 2.0) {
                if !covers_button(x - 2.0, y - 2.0, w + 4.0, h + 4.0, frame) {
                    map.fill_path(&glow, &paint(color, 0.22), FillRule::Winding, Transform::identity(), None);
                }
            }
        }
        if let Some(shape) = rounded(x, y, w, h, CHIP_RADIUS) {
            map.fill_path(&shape, &paint(fill.0, fill.1), FillRule::Winding, Transform::identity(), None);
            map.stroke_path(&shape, &paint(border.0, border.1), &line(1.0), Transform::identity(), None);
        }
        let label: String = shown.into_iter().collect();
        self.text(map, &label, x + 12.0, y + 17.5, size, selected, WHITE, w - 20.0);
    }

    /// Outlines the selected button without covering its label.
    fn outline(&self, map: &mut Pixmap, frame: auphen_core::Rect, color: Rgb) {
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

    fn panel(&self, map: &mut Pixmap, scene: &Scene, title: Option<&str>) {
        let (w, h) = (300.0_f32, 150.0_f32);
        let gap = scene.tuning.control_radius + 26.0;
        let (ox, oy, pw, ph) = (scene.origin.x, scene.origin.y, w as f64, h as f64);
        let spots = [(-pw / 2.0, gap), (-pw / 2.0, -gap - ph), (gap, -ph / 2.0), (-gap - pw, -ph / 2.0)];
        let fits = |x: f64, y: f64| x >= 8.0 && y >= 8.0 && x + pw <= map.width() as f64 - 8.0 && y + ph <= map.height() as f64 - 8.0;
        // Sit where the panel hides the fewest buttons.
        let hidden = |x: f64, y: f64| {
            let covers = |f: auphen_core::Rect| f.x < x + pw && f.x + f.w > x && f.y < y + ph && f.y + f.h > y;
            scene.targets.iter().filter(|target| covers(target.frame)).count()
        };
        let (x, y) = spots
            .iter()
            .map(|(dx, dy)| (ox + dx, oy + dy))
            .min_by_key(|&(x, y)| (!fits(x, y), hidden(x, y)))
            .map_or((8.0, 8.0), |(x, y)| (x as f32, y as f32));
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
    use auphen_core::{Rect, Role};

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
        label_chip_box(frame, origin, w, h, MAP_W, MAP_H).expect("chip fits on the map")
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
}
