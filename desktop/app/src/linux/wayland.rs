//! The overlay for Hyprland, Sway and other desktops with layer-shell.

use super::{desktop, listen, wake};
use crate::platform::{Error, Event, Platform};
use auphen_core::{Point, Rect, Screen};
use smithay_client_toolkit::compositor::{CompositorHandler, CompositorState, Region};
use smithay_client_toolkit::output::{OutputHandler, OutputState};
use smithay_client_toolkit::registry::{ProvidesRegistryState, RegistryState};
use smithay_client_toolkit::seat::pointer::{PointerEvent, PointerEventKind, PointerHandler};
use smithay_client_toolkit::seat::{Capability, SeatHandler, SeatState};
use smithay_client_toolkit::shell::wlr_layer::{
    Anchor, KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface, LayerSurfaceConfigure,
};
use smithay_client_toolkit::shell::WaylandSurface;
use smithay_client_toolkit::shm::{slot::SlotPool, Shm, ShmHandler};
use smithay_client_toolkit::{
    delegate_compositor, delegate_layer, delegate_output, delegate_pointer, delegate_registry, delegate_seat, delegate_shm, registry_handlers,
};
use std::sync::mpsc::{channel, Receiver};
use std::time::{Duration, Instant};
use tiny_skia::Pixmap;
use wayland_client::globals::registry_queue_init;
use wayland_client::protocol::{wl_output, wl_pointer, wl_seat, wl_shm, wl_surface};
use wayland_client::{delegate_noop, Connection, EventQueue, QueueHandle};
use wayland_protocols_wlr::virtual_pointer::v1::client::zwlr_virtual_pointer_manager_v1::ZwlrVirtualPointerManagerV1;
use wayland_protocols_wlr::virtual_pointer::v1::client::zwlr_virtual_pointer_v1::ZwlrVirtualPointerV1;

const LEFT: u32 = 0x110;

pub struct Wayland {
    queue: EventQueue<State>,
    state: State,
    commands: Receiver<Event>,
    waiter: wake::Waiter,
}

struct State {
    registry: RegistryState,
    seats: SeatState,
    outputs: OutputState,
    compositor: CompositorState,
    shm: Shm,
    layers: LayerShell,
    pool: SlotPool,
    pointer: Option<wl_pointer::WlPointer>,
    clicker: Option<ZwlrVirtualPointerV1>,
    surface: Option<LayerSurface>,
    size: Option<(u32, u32)>,
    /// Where the overlay starts in the desktop's shared coordinates.
    offset: Point,
    position: Option<Point>,
    events: Vec<Event>,
    clock: Instant,
}

impl Wayland {
    pub fn new() -> Result<Self, Error> {
        let conn = Connection::connect_to_env()?;
        let (globals, queue) = registry_queue_init::<State>(&conn)?;
        let handle: QueueHandle<State> = queue.handle();
        let layers = LayerShell::bind(&globals, &handle)
            .map_err(|_| "this Wayland desktop does not allow overlays (GNOME is one of these). Log in to an X11 session, or use Hyprland or Sway")?;
        let shm = Shm::bind(&globals, &handle)?;
        let clicker = globals.bind::<ZwlrVirtualPointerManagerV1, _, _>(&handle, 1..=2, ()).ok();
        let state = State {
            registry: RegistryState::new(&globals),
            seats: SeatState::new(&globals, &handle),
            outputs: OutputState::new(&globals, &handle),
            compositor: CompositorState::bind(&globals, &handle)?,
            pool: SlotPool::new(4096, &shm)?,
            shm,
            layers,
            pointer: None,
            clicker: clicker.map(|manager| manager.create_virtual_pointer(None, &handle, ())),
            surface: None,
            size: None,
            offset: Point::default(),
            position: None,
            events: Vec::new(),
            clock: Instant::now(),
        };
        let (sender, commands) = channel();
        let (waiter, waker) = wake::pair()?;
        listen(sender, waker)?;
        let mut this = Self { queue, state, commands, waiter };
        this.queue.roundtrip(&mut this.state)?;
        this.queue.roundtrip(&mut this.state)?;
        Ok(this)
    }

    /// Reads what the desktop sent, waiting no longer than `limit`.
    fn pump(&mut self, limit: Duration) -> Result<(), Error> {
        self.queue.dispatch_pending(&mut self.state)?;
        self.queue.flush()?;
        if let Some(guard) = self.queue.prepare_read() {
            self.waiter.wait(guard.connection_fd(), limit);
            // Nothing to read is normal after a timeout or a command.
            match guard.read() {
                Ok(_) => {}
                Err(wayland_client::backend::WaylandError::Io(error)) if error.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(error) => return Err(error.into()),
            }
        }
        self.queue.dispatch_pending(&mut self.state)?;
        Ok(())
    }

    fn accept_clicks(&mut self, accept: bool) -> Result<(), Error> {
        let Some(surface) = &self.state.surface else { return Ok(()) };
        if accept {
            surface.wl_surface().set_input_region(None);
        } else {
            let nothing = Region::new(&self.state.compositor)?;
            surface.wl_surface().set_input_region(Some(nothing.wl_region()));
        }
        surface.commit();
        self.queue.roundtrip(&mut self.state)?;
        Ok(())
    }
}

impl Platform for Wayland {
    fn show(&mut self) -> Result<Screen, Error> {
        let handle = self.queue.handle();
        self.state.offset = desktop::focused_output().unwrap_or_default();
        self.state.size = None;
        self.state.position = None;
        let surface = self.state.compositor.create_surface(&handle);
        let layer = self.state.layers.create_layer_surface(&handle, surface, Layer::Overlay, Some("auphen"), None);
        layer.set_anchor(Anchor::all());
        layer.set_exclusive_zone(-1);
        layer.set_keyboard_interactivity(KeyboardInteractivity::None);
        layer.commit();
        self.state.surface = Some(layer);
        let started = Instant::now();
        while self.state.size.is_none() {
            if started.elapsed() > Duration::from_secs(2) {
                self.hide()?;
                return Err("the desktop did not show the overlay".into());
            }
            self.pump(Duration::from_millis(50))?;
        }
        let (width, height) = self.state.size.unwrap_or_default();
        // The pointer position arrives once something is on screen under it.
        if let Some(empty) = Pixmap::new(width, height) {
            self.present(&empty)?;
        }
        while self.state.position.is_none() && started.elapsed() < Duration::from_millis(400) {
            self.pump(Duration::from_millis(20))?;
        }
        Ok(Screen { frame: Rect::new(self.state.offset.x, self.state.offset.y, width as f64, height as f64) })
    }

    fn hide(&mut self) -> Result<(), Error> {
        self.state.surface = None;
        self.queue.flush()?;
        Ok(())
    }

    fn pointer(&mut self) -> Result<Point, Error> {
        let (width, height) = self.state.size.unwrap_or_default();
        let center = Point::new(self.state.offset.x + width as f64 / 2.0, self.state.offset.y + height as f64 / 2.0);
        Ok(self.state.position.unwrap_or(center))
    }

    fn present(&mut self, map: &Pixmap) -> Result<(), Error> {
        let Some(layer) = &self.state.surface else { return Ok(()) };
        let (width, height) = (map.width() as i32, map.height() as i32);
        let (buffer, canvas) = self.state.pool.create_buffer(width, height, width * 4, wl_shm::Format::Argb8888)?;
        for (out, &[r, g, b, a]) in canvas.as_chunks_mut::<4>().0.iter_mut().zip(map.data().as_chunks::<4>().0) {
            *out = [b, g, r, a];
        }
        buffer.attach_to(layer.wl_surface())?;
        layer.wl_surface().damage_buffer(0, 0, width, height);
        layer.commit();
        self.queue.flush()?;
        Ok(())
    }

    fn poll(&mut self, timeout: Duration) -> Result<Vec<Event>, Error> {
        let started = Instant::now();
        loop {
            self.pump(timeout.saturating_sub(started.elapsed()).min(Duration::from_secs(3600)))?;
            let mut events = std::mem::take(&mut self.state.events);
            events.extend(self.commands.try_iter());
            if !events.is_empty() || started.elapsed() >= timeout {
                return Ok(events);
            }
        }
    }

    fn click(&mut self, at: Point) -> Result<(), Error> {
        let Some(clicker) = self.state.clicker.clone() else {
            return Err("this desktop does not let Auphen click".into());
        };
        let (width, height) = self.state.size.unwrap_or_default();
        let local = Point::new(at.x - self.state.offset.x, at.y - self.state.offset.y);
        self.accept_clicks(false)?;
        let time = || self.state.clock.elapsed().as_millis() as u32;
        clicker.motion_absolute(time(), local.x.max(0.0) as u32, local.y.max(0.0) as u32, width, height);
        clicker.frame();
        clicker.button(time(), LEFT, wl_pointer::ButtonState::Pressed);
        clicker.frame();
        self.queue.flush()?;
        std::thread::sleep(Duration::from_millis(40));
        clicker.button(time() + 40, LEFT, wl_pointer::ButtonState::Released);
        clicker.frame();
        self.queue.roundtrip(&mut self.state)?;
        std::thread::sleep(Duration::from_millis(30));
        self.state.position = Some(at);
        self.accept_clicks(true)
    }
}

impl CompositorHandler for State {
    fn scale_factor_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: i32) {}
    fn transform_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: wl_output::Transform) {}
    fn frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: u32) {}
    fn surface_enter(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
    fn surface_leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
}

impl LayerShellHandler for State {
    fn closed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &LayerSurface) {
        self.events.push(Event::Cancel);
    }
    fn configure(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &LayerSurface, configure: LayerSurfaceConfigure, _: u32) {
        self.size = Some(configure.new_size);
    }
}

impl PointerHandler for State {
    fn pointer_frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_pointer::WlPointer, events: &[PointerEvent]) {
        for event in events {
            if self.surface.as_ref().is_none_or(|layer| *layer.wl_surface() != event.surface) {
                continue;
            }
            let at = Point::new(self.offset.x + event.position.0, self.offset.y + event.position.1);
            match event.kind {
                PointerEventKind::Enter { .. } | PointerEventKind::Motion { .. } => self.position = Some(at),
                PointerEventKind::Press { button: LEFT, .. } => self.events.push(Event::Click(at)),
                PointerEventKind::Press { .. } => self.events.push(Event::Cancel),
                _ => {}
            }
        }
    }
}

impl SeatHandler for State {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seats
    }
    fn new_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
    fn new_capability(&mut self, _: &Connection, handle: &QueueHandle<Self>, seat: wl_seat::WlSeat, capability: Capability) {
        if capability == Capability::Pointer && self.pointer.is_none() {
            self.pointer = self.seats.get_pointer(handle, &seat).ok();
        }
    }
    fn remove_capability(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat, capability: Capability) {
        if capability == Capability::Pointer {
            if let Some(pointer) = self.pointer.take() {
                pointer.release();
            }
        }
    }
    fn remove_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
}

impl OutputHandler for State {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.outputs
    }
    fn new_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
}

impl ShmHandler for State {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

impl ProvidesRegistryState for State {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry
    }
    registry_handlers![OutputState, SeatState];
}

delegate_compositor!(State);
delegate_layer!(State);
delegate_output!(State);
delegate_pointer!(State);
delegate_registry!(State);
delegate_seat!(State);
delegate_shm!(State);
delegate_noop!(State: ignore ZwlrVirtualPointerManagerV1);
delegate_noop!(State: ignore ZwlrVirtualPointerV1);
