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

    #[allow(clippy::too_many_arguments)]
    fn text(&self, map: &mut Pixmap, text: &str, x: f32, baseline: f32, size: f32, bold: bool, rgb: Rgb, max_width: f32) {
        let font = if bold { &self.bold } else { &self.regular };
        let measure = |c: char| font.metrics(c, size).advance_width;
        let clean: Vec<char> = text.chars().map(|c| if c.is_whitespace() { ' ' } else { c }).collect();
        let mut shown = clean.clone();
        if clean.iter().map(|&c| measure(c)).sum::<f32>() > max_width {
            let mut width = measure('\u{2026}');
            shown = clean.into_iter().take_while(|&c| { width += measure(c); width <= max_width }).collect();
            shown.push('\u{2026}');
        }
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
