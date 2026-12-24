//! Reads and presses real controls through AT-SPI, the Linux accessibility service.

use super::desktop::{active_window, ActiveWindow};
use crate::platform::{Error, Scanner};
use auphen_core::{Rect, Role, Target};
use std::collections::{HashSet, VecDeque};
use std::time::{Duration, Instant};
use zbus::blocking::{connection, Connection};
use zbus::zvariant::{DynamicType, OwnedObjectPath, OwnedValue, Type};

const MAXIMUM_VISITED: usize = 1500;
const MAXIMUM_TARGETS: usize = 300;
const TIME_BUDGET: Duration = Duration::from_millis(1500);

const ACCESSIBLE: &str = "org.a11y.atspi.Accessible";
const COMPONENT: &str = "org.a11y.atspi.Component";
const ACTION: &str = "org.a11y.atspi.Action";
const PROPERTIES: &str = "org.freedesktop.DBus.Properties";

const ACTIVE: u32 = 1;
const ENABLED: u32 = 8;
const SENSITIVE: u32 = 24;
const SHOWING: u32 = 25;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
struct Object {
    app: String,
    path: String,
}

pub struct AtSpi {
    bus: Connection,
    /// Wayland apps only know positions inside their own window.
    window_relative: bool,
    objects: Vec<Object>,
}

struct States(Vec<u32>);

impl States {
    fn has(&self, state: u32) -> bool {
        self.0.get(state as usize / 32).is_some_and(|word| word & (1 << (state % 32)) != 0)
    }
}

fn role(number: u32) -> Option<Role> {
    Some(match number {
        43 | 62 | 129 => Role::Button,
        8 | 33 | 35 | 45 => Role::MenuItem,
        88 => Role::Link,
        40 | 52 | 61 | 79 => Role::Field,
        7 | 44 => Role::Toggle,
        11 | 37 => Role::Choice,
        32 | 56 | 91 => Role::Row,
        _ => return None,
    })
}

impl AtSpi {
    pub fn new(window_relative: bool) -> Result<Self, Error> {
        let session = Connection::session()?;
        // Many apps stay silent until an assistive tool says it is there.
        let enabled = zbus::zvariant::Value::from(true);
        let _ = session.call_method(Some("org.a11y.Bus"), "/org/a11y/bus", Some(PROPERTIES), "Set", &("org.a11y.Status", "IsEnabled", enabled));
        let address: String = session
            .call_method(Some("org.a11y.Bus"), "/org/a11y/bus", Some("org.a11y.Bus"), "GetAddress", &())
            .map_err(|_| "the accessibility service is not running. Install at-spi2-core")?
            .body()
            .deserialize()?;
        let bus = connection::Builder::address(address.as_str())?.method_timeout(Duration::from_millis(700)).build()?;
        Ok(Self { bus, window_relative, objects: Vec::new() })
    }

    fn call<B, R>(&self, object: &Object, interface: &str, method: &str, body: &B) -> Option<R>
    where
        B: serde::Serialize + DynamicType,
        R: serde::de::DeserializeOwned + Type,
    {
        let reply = self.bus.call_method(Some(object.app.as_str()), object.path.as_str(), Some(interface), method, body).ok()?;
        reply.body().deserialize().ok()
    }

    fn children(&self, object: &Object) -> Vec<Object> {
        let list: Vec<(String, OwnedObjectPath)> = self.call(object, ACCESSIBLE, "GetChildren", &()).unwrap_or_default();
        list.into_iter().map(|(app, path)| Object { app, path: path.to_string() }).collect()
    }

    fn states(&self, object: &Object) -> States {
        States(self.call(object, ACCESSIBLE, "GetState", &()).unwrap_or_default())
    }

    fn name(&self, object: &Object) -> String {
        let value: Option<OwnedValue> = self.call(object, PROPERTIES, "Get", &(ACCESSIBLE, "Name"));
        value.and_then(|value| String::try_from(value).ok()).unwrap_or_default()
    }

    fn pid(&self, app: &str) -> Option<u32> {
        let bus = Object { app: "org.freedesktop.DBus".into(), path: "/org/freedesktop/DBus".into() };
        self.call(&bus, "org.freedesktop.DBus", "GetConnectionUnixProcessID", &(app))
    }

    fn front_window(&self, active: Option<&ActiveWindow>) -> Option<Object> {
        let root = Object { app: "org.a11y.atspi.Registry".into(), path: "/org/a11y/atspi/accessible/root".into() };
        let mut fallback = None;
        for app in self.children(&root) {
            if active.is_some_and(|window| self.pid(&app.app) != Some(window.pid)) {
                continue;
            }
            for window in self.children(&app) {
                let states = self.states(&window);
                if states.has(ACTIVE) {
                    return Some(window);
                }
                if active.is_some() && states.has(SHOWING) {
                    fallback.get_or_insert(window);
                }
            }
        }
        fallback
    }
}

impl Scanner for AtSpi {
    fn scan(&mut self) -> Result<Vec<Target>, Error> {
        self.objects.clear();
        // Fail loudly if the service went away, rather than looking like an empty app.
        self.bus.call_method(Some("org.a11y.atspi.Registry"), "/org/a11y/atspi/accessible/root", Some(ACCESSIBLE), "GetRole", &())?;
        let active = if self.window_relative { active_window() } else { None };
        let Some(window) = self.front_window(active.as_ref()) else { return Ok(Vec::new()) };
        let (dx, dy) = match (&active, self.window_relative) {
            (Some(window), _) => (window.frame.x, window.frame.y),
            (None, true) => return Err("this Wayland desktop does not say where windows are. Hyprland and Sway are supported".into()),
            (None, false) => (0.0, 0.0),
        };
        let coordinates: u32 = if self.window_relative { 1 } else { 0 };

        let started = Instant::now();
        let mut targets = Vec::new();
        let mut seen = HashSet::from([window.clone()]);
        let mut queue = VecDeque::from([window]);
        let mut visited = 0;
        while let Some(object) = queue.pop_front() {
            visited += 1;
            if visited > MAXIMUM_VISITED || targets.len() >= MAXIMUM_TARGETS || started.elapsed() > TIME_BUDGET {
                break;
            }
            let states = self.states(&object);
            if visited > 1 && !states.has(SHOWING) {
                continue;
            }
            let kind = self.call(&object, ACCESSIBLE, "GetRole", &()).and_then(role);
            if let Some(kind) = kind.filter(|_| states.has(ENABLED) || states.has(SENSITIVE)) {
                if let Some((x, y, w, h)) = self.call::<_, (i32, i32, i32, i32)>(&object, COMPONENT, "GetExtents", &(coordinates)) {
                    if (8..=2200).contains(&w) && (8..=1500).contains(&h) {
                        let frame = Rect::new(x as f64 + dx, y as f64 + dy, w as f64, h as f64);
                        targets.push(Target::new(kind, self.name(&object).trim(), frame));
                        self.objects.push(object.clone());
                    }
                }
            }
            for child in self.children(&object) {
                if seen.insert(child.clone()) {
                    queue.push_back(child);
                }
            }
        }
        Ok(targets)
    }

    fn press(&mut self, index: usize) -> bool {
        // The first action is what a click does. Text fields need a real click to get the cursor.
        let Some(object) = self.objects.get(index) else { return false };
        let is_field = self.call(object, ACCESSIBLE, "GetRole", &()).and_then(role) == Some(Role::Field);
        !is_field && self.call(object, ACTION, "DoAction", &(0i32)).unwrap_or(false)
    }
}
