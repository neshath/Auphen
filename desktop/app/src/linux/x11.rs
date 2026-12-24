use super::{listen, wake};
use crate::paint::opaque_rows;
use crate::platform::{Error, Event, Platform};
use auphen_core::{Point, Rect, Screen, TapDetector};
use std::sync::mpsc::{channel, Receiver};
use std::time::{Duration, Instant};
use tiny_skia::Pixmap;
use x11rb::connection::{Connection, RequestConnection};
use x11rb::protocol::randr::ConnectionExt as _;
use x11rb::protocol::shape::{ConnectionExt as _, SK, SO};
use x11rb::protocol::xinput::{self, ConnectionExt as _, XIEventMask};
use x11rb::protocol::xproto::*;
use x11rb::protocol::xtest::ConnectionExt as _;
use x11rb::protocol::Event as XEvent;
use x11rb::rust_connection::RustConnection;
use x11rb::wrapper::ConnectionExt as _;

x11rb::atom_manager! {
    Atoms: AtomsCookie { _NET_WM_NAME, UTF8_STRING, }
}

const CONTROL_KEYS: [u32; 2] = [0xffe3, 0xffe4];

pub struct X11 {
    conn: RustConnection,
    root: Window,
    window: Window,
    gc: Gcontext,
    depth: u8,
    /// Size of the overlay and a matching off-screen buffer.
    buffer: Option<(u16, u16, x11rb::protocol::xproto::Pixmap)>,
    compositor: Atom,
    control: Vec<u8>,
    tap: TapDetector,
    clock: Instant,
    commands: Receiver<Event>,
    waiter: wake::Waiter,
    bytes: Vec<u8>,
}

impl X11 {
    pub fn new() -> Result<Self, Error> {
        let (conn, number) = x11rb::connect(None).map_err(|error| format!("could not reach the X11 display: {error}"))?;
        let screen = conn.setup().roots[number].clone();
        let atoms = Atoms::new(&conn)?.reply()?;
        let compositor = conn.intern_atom(false, format!("_NET_WM_CM_S{number}").as_bytes())?.reply()?.atom;

        // A visual with transparency, or the normal one when the display has none.
        let (depth, visual) = screen
            .allowed_depths
            .iter()
            .filter(|depth| depth.depth == 32)
            .flat_map(|depth| &depth.visuals)
            .find(|visual| visual.class == VisualClass::TRUE_COLOR)
            .map_or((screen.root_depth, screen.root_visual), |visual| (32, visual.visual_id));
        let colormap = conn.generate_id()?;
        conn.create_colormap(ColormapAlloc::NONE, colormap, screen.root, visual)?;
        let window = conn.generate_id()?;
        let settings = CreateWindowAux::new()
            .override_redirect(1)
            .background_pixmap(x11rb::NONE)
            .border_pixel(0)
            .colormap(colormap)
            .event_mask(EventMask::BUTTON_PRESS);
        conn.create_window(depth, window, screen.root, 0, 0, 1, 1, 0, WindowClass::INPUT_OUTPUT, visual, &settings)?.check()?;
        conn.change_property8(PropMode::REPLACE, window, atoms._NET_WM_NAME, atoms.UTF8_STRING, b"Auphen")?;
        let gc = conn.generate_id()?;
        conn.create_gc(gc, window, &CreateGCAux::new().graphics_exposures(0))?;

        // Raw events arrive whichever app is in front, without taking the key away from it.
        conn.xinput_xi_query_version(2, 2)?.reply()?;
        let mask = XIEventMask::RAW_KEY_PRESS | XIEventMask::RAW_KEY_RELEASE | XIEventMask::RAW_BUTTON_PRESS;
        conn.xinput_xi_select_events(screen.root, &[xinput::EventMask { deviceid: 1, mask: vec![mask] }])?.check()?;

        let (low, high) = (conn.setup().min_keycode, conn.setup().max_keycode);
        let keys = conn.get_keyboard_mapping(low, high - low + 1)?.reply()?;
        let control = keys
            .keysyms
            .chunks(keys.keysyms_per_keycode.max(1) as usize)
            .zip(low..=high)
            .filter(|(symbols, _)| symbols.first().is_some_and(|symbol| CONTROL_KEYS.contains(symbol)))
            .map(|(_, code)| code)
            .collect();

        let (sender, commands) = channel();
        let (waiter, waker) = wake::pair()?;
        listen(sender, waker)?;
        conn.flush()?;
        Ok(Self {
            root: screen.root,
            conn,
            window,
            gc,
            depth,
            buffer: None,
            compositor,
            control,
            tap: TapDetector::default(),
            clock: Instant::now(),
            commands,
            waiter,
            bytes: Vec::new(),
        })
    }

    fn screen_at(&self, pointer: Point) -> Result<Rect, Error> {
        let monitors = self.conn.randr_get_monitors(self.root, true).ok().and_then(|cookie| cookie.reply().ok());
        let frames = monitors.into_iter().flat_map(|reply| reply.monitors).map(|m| Rect::new(m.x as f64, m.y as f64, m.width as f64, m.height as f64));
        if let Some(frame) = frames.into_iter().find(|frame| frame.contains(pointer)) {
            return Ok(frame);
        }
        let root = self.conn.get_geometry(self.root)?.reply()?;
        Ok(Rect::new(0.0, 0.0, root.width as f64, root.height as f64))
    }

    fn accept_clicks(&self, accept: bool) -> Result<(), Error> {
        if accept {
            self.conn.shape_mask(SO::SET, SK::INPUT, self.window, 0, 0, x11rb::NONE)?;
        } else {
            self.conn.shape_rectangles(SO::SET, SK::INPUT, ClipOrdering::UNSORTED, self.window, 0, 0, &[])?;
        }
        Ok(())
    }

    /// Without a compositor, transparent pixels would be black, so cut the window to the drawing.
    fn cut_to_drawing(&self, map: &Pixmap) -> Result<(), Error> {
        let (width, height) = (map.width() as u16, map.height() as u16);
        let mask = self.conn.generate_id()?;
        self.conn.create_pixmap(1, mask, self.window, width, height)?;
        let gc = self.conn.generate_id()?;
        self.conn.create_gc(gc, mask, &CreateGCAux::new().foreground(1).background(0))?;
        self.conn.put_image(ImageFormat::XY_PIXMAP, mask, gc, width, height, 0, 0, 0, 1, &opaque_rows(map, 90))?;
        self.conn.shape_mask(SO::SET, SK::BOUNDING, self.window, 0, 0, mask)?;
        self.conn.free_gc(gc)?;
        self.conn.free_pixmap(mask)?;
        Ok(())
    }

    fn translate(&mut self, event: XEvent) -> Option<Event> {
        let now = self.clock.elapsed().as_secs_f64();
        match event {
            XEvent::XinputRawKeyPress(key) if self.control.contains(&(key.detail as u8)) => self.tap.pressed(now),
            XEvent::XinputRawKeyRelease(key) if self.control.contains(&(key.detail as u8)) => {
                return self.tap.released(now).then_some(Event::Toggle);
            }
            XEvent::XinputRawKeyPress(_) | XEvent::XinputRawButtonPress(_) => self.tap.other_input(),
            XEvent::ButtonPress(button) if button.detail == 1 => return Some(Event::Click(Point::new(button.root_x as f64, button.root_y as f64))),
            XEvent::ButtonPress(button) if matches!(button.detail, 2 | 3) => return Some(Event::Cancel),
            _ => {}
        }
        None
    }
}

impl Platform for X11 {
    fn show(&mut self) -> Result<Screen, Error> {
        let pointer = self.pointer()?;
        let frame = self.screen_at(pointer)?;
        let (width, height) = (frame.w as u16, frame.h as u16);
        if self.buffer.map(|(w, h, _)| (w, h)) != Some((width, height)) {
            if let Some((_, _, old)) = self.buffer.take() {
                self.conn.free_pixmap(old)?;
            }
            let buffer = self.conn.generate_id()?;
            self.conn.create_pixmap(self.depth, buffer, self.window, width, height)?;
            self.buffer = Some((width, height, buffer));
        }
        let place = ConfigureWindowAux::new().x(frame.x as i32).y(frame.y as i32).width(width as u32).height(height as u32).stack_mode(StackMode::ABOVE);
        self.conn.configure_window(self.window, &place)?;
        // Start empty, so nothing flashes before the first drawing.
        self.conn.shape_rectangles(SO::SET, SK::BOUNDING, ClipOrdering::UNSORTED, self.window, 0, 0, &[])?;
        self.accept_clicks(true)?;
        self.conn.map_window(self.window)?;
        self.conn.flush()?;
        Ok(Screen { frame })
    }

    fn hide(&mut self) -> Result<(), Error> {
        self.conn.unmap_window(self.window)?;
        self.conn.flush()?;
        Ok(())
    }

    fn pointer(&mut self) -> Result<Point, Error> {
        let reply = self.conn.query_pointer(self.root)?.reply()?;
        Ok(Point::new(reply.root_x as f64, reply.root_y as f64))
    }

    fn present(&mut self, map: &Pixmap) -> Result<(), Error> {
        let Some((width, height, buffer)) = self.buffer else { return Ok(()) };
        self.bytes.clear();
        self.bytes.extend(map.data().as_chunks::<4>().0.iter().flat_map(|&[r, g, b, a]| [b, g, r, a]));
        let stride = width as usize * 4;
        // Stay under the largest request the display accepts.
        let rows = ((self.conn.maximum_request_bytes() - 64) / stride).clamp(1, height as usize);
        for (part, bytes) in self.bytes.chunks(rows * stride).enumerate() {
            let y = (part * rows) as i16;
            self.conn.put_image(ImageFormat::Z_PIXMAP, buffer, self.gc, width, (bytes.len() / stride) as u16, 0, y, 0, self.depth, bytes)?;
        }
        self.conn.copy_area(buffer, self.window, self.gc, 0, 0, 0, 0, width, height)?;
        if self.depth == 32 && self.conn.get_selection_owner(self.compositor)?.reply()?.owner != x11rb::NONE {
            self.conn.shape_mask(SO::SET, SK::BOUNDING, self.window, 0, 0, x11rb::NONE)?;
        } else {
            self.cut_to_drawing(map)?;
            self.conn.copy_area(buffer, self.window, self.gc, 0, 0, 0, 0, width, height)?;
        }
        self.conn.flush()?;
        Ok(())
    }

    fn poll(&mut self, timeout: Duration) -> Result<Vec<Event>, Error> {
        let started = Instant::now();
        loop {
            let mut events = Vec::new();
            while let Some(event) = self.conn.poll_for_event()? {
                events.extend(self.translate(event));
            }
            events.extend(self.commands.try_iter());
            let left = timeout.saturating_sub(started.elapsed());
            if !events.is_empty() || left.is_zero() {
                return Ok(events);
            }
            self.waiter.wait(self.conn.stream(), left);
        }
    }

    fn click(&mut self, at: Point) -> Result<(), Error> {
        self.accept_clicks(false)?;
        self.conn.sync()?;
        let (x, y) = (at.x.round() as i16, at.y.round() as i16);
        self.conn.xtest_fake_input(MOTION_NOTIFY_EVENT, 0, 0, self.root, x, y, 0)?;
        self.conn.xtest_fake_input(BUTTON_PRESS_EVENT, 1, 0, self.root, 0, 0, 0)?;
        self.conn.xtest_fake_input(BUTTON_RELEASE_EVENT, 1, 40, self.root, 0, 0, 0)?;
        self.conn.sync()?;
        std::thread::sleep(Duration::from_millis(60));
        self.accept_clicks(true)?;
        self.conn.flush()?;
        Ok(())
    }
}

