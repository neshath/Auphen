//! The overlay, shortcut and button reader for Windows.

use crate::platform::{Error, Event, Platform, Scanner};
use auphen_core::{Point, Rect, Role, Screen, TapDetector, Target};
use std::cell::RefCell;
use std::ffi::c_void;
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};
use tiny_skia::Pixmap;
use windows::core::w;
use windows::Win32::Foundation::{
    GetLastError, COLORREF, ERROR_ALREADY_EXISTS, HINSTANCE, HWND, LPARAM, LRESULT, POINT, RECT, SIZE, WPARAM,
};
use windows::Win32::Graphics::Gdi::{
    CreateCompatibleDC, CreateDIBSection, DeleteDC, DeleteObject, GetMonitorInfoW, MonitorFromPoint, SelectObject, AC_SRC_ALPHA,
    AC_SRC_OVER, BITMAPINFO, BITMAPINFOHEADER, BI_RGB, BLENDFUNCTION, DIB_RGB_COLORS, HBITMAP, HDC, MONITORINFO, MONITOR_DEFAULTTONEAREST,
};
use windows::Win32::System::Com::{CoCreateInstance, CoInitializeEx, CLSCTX_INPROC_SERVER, COINIT_MULTITHREADED};
use windows::Win32::System::Console::{AttachConsole, GetStdHandle, ATTACH_PARENT_PROCESS, STD_OUTPUT_HANDLE};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Threading::{CreateMutexW, GetCurrentThreadId};
use windows::Win32::System::Variant::VARIANT;
use windows::Win32::UI::Accessibility::*;
use windows::Win32::UI::HiDpi::{SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    SendInput, INPUT, INPUT_0, INPUT_MOUSE, MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP, MOUSEINPUT, MOUSE_EVENT_FLAGS, VK_LCONTROL, VK_RCONTROL,
};
use windows::Win32::UI::WindowsAndMessaging::*;

const MAXIMUM_TARGETS: usize = 300;

pub fn platform() -> Result<Box<dyn Platform>, Error> {
    Ok(Box::new(Windows::new()?))
}

pub fn scanner() -> Result<Box<dyn Scanner>, Error> {
    Ok(Box::new(Automation::new()?))
}

pub fn send_command(_: &str) -> Result<(), Error> {
    Err("this command is only for Linux. On Windows, tap Ctrl to show the overlay".into())
}

/// Shows messages when started from a terminal, without opening a console window otherwise.
pub fn prepare() {
    unsafe {
        if GetStdHandle(STD_OUTPUT_HANDLE).is_ok_and(|handle| handle.is_invalid() || handle.0.is_null()) {
            let _ = AttachConsole(ATTACH_PARENT_PROCESS);
        }
    }
}

fn use_real_pixels() {
    // Fails harmlessly when it is already set.
    unsafe {
        let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    }
}

// Shortcut ---------------------------------------------------------------------------------------

struct Shortcut {
    tap: TapDetector,
    clock: Instant,
    events: Sender<Event>,
    main_thread: u32,
}

static SHORTCUT: OnceLock<Mutex<Shortcut>> = OnceLock::new();

unsafe extern "system" fn on_key(code: i32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    if code == HC_ACTION as i32 {
        if let Some(Ok(mut shortcut)) = SHORTCUT.get().map(|shortcut| shortcut.lock()) {
            // Windows guarantees this pointer for the length of the call.
            let key = unsafe { &*(lparam.0 as *const KBDLLHOOKSTRUCT) }.vkCode;
            let is_control = key == VK_LCONTROL.0 as u32 || key == VK_RCONTROL.0 as u32;
            let is_down = matches!(wparam.0 as u32, WM_KEYDOWN | WM_SYSKEYDOWN);
            let now = shortcut.clock.elapsed().as_secs_f64();
            if !is_control {
                shortcut.tap.other_input();
            } else if is_down {
                shortcut.tap.pressed(now);
            } else if shortcut.tap.released(now) {
                let _ = shortcut.events.send(Event::Toggle);
                unsafe {
                    let _ = PostThreadMessageW(shortcut.main_thread, WM_APP, WPARAM(0), LPARAM(0));
                }
            }
        }
    }
    unsafe { CallNextHookEx(None, code, wparam, lparam) }
}

unsafe extern "system" fn on_mouse(code: i32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    if code == HC_ACTION as i32 && wparam.0 as u32 != WM_MOUSEMOVE {
        if let Some(Ok(mut shortcut)) = SHORTCUT.get().map(|shortcut| shortcut.lock()) {
            shortcut.tap.other_input();
        }
    }
    unsafe { CallNextHookEx(None, code, wparam, lparam) }
}

/// Watches the keyboard on its own thread, so drawing never slows down typing.
fn watch_shortcut(events: Sender<Event>) -> Result<(), Error> {
    let main_thread = unsafe { GetCurrentThreadId() };
    let shortcut = Shortcut { tap: TapDetector::default(), clock: Instant::now(), events, main_thread };
    SHORTCUT.set(Mutex::new(shortcut)).map_err(|_| "the shortcut is already being watched")?;
    let (ready, started) = channel();
    std::thread::spawn(move || unsafe {
        let hooks = SetWindowsHookExW(WH_KEYBOARD_LL, Some(on_key), None, 0).and_then(|_| SetWindowsHookExW(WH_MOUSE_LL, Some(on_mouse), None, 0));
        let _ = ready.send(hooks.map(|_| ()));
        let mut message = MSG::default();
        while GetMessageW(&mut message, None, 0, 0).as_bool() {}
    });
    started.recv()??;
    Ok(())
}

// Overlay ----------------------------------------------------------------------------------------

thread_local! {
    static CLICKS: RefCell<Vec<Event>> = const { RefCell::new(Vec::new()) };
}

unsafe extern "system" fn on_window(window: HWND, message: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    let push = |event| CLICKS.with(|clicks| clicks.borrow_mut().push(event));
    match message {
        WM_MOUSEACTIVATE => return LRESULT(MA_NOACTIVATE as isize),
        WM_LBUTTONDOWN => {
            let mut at = POINT::default();
            if unsafe { GetCursorPos(&mut at) }.is_ok() {
                push(Event::Click(Point::new(at.x as f64, at.y as f64)));
            }
        }
        WM_RBUTTONDOWN | WM_MBUTTONDOWN => push(Event::Cancel),
        _ => return unsafe { DefWindowProcW(window, message, wparam, lparam) },
    }
    LRESULT(0)
}

/// A bitmap the overlay is copied from.
struct Canvas {
    dc: HDC,
    bitmap: HBITMAP,
    bits: *mut u8,
    size: SIZE,
}

impl Canvas {
    fn new(size: SIZE) -> Result<Self, Error> {
        let info = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: size.cx,
                // Negative means the first row is at the top.
                biHeight: -size.cy,
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let mut bits: *mut c_void = std::ptr::null_mut();
        unsafe {
            let dc = CreateCompatibleDC(None);
            let bitmap = CreateDIBSection(Some(dc), &info, DIB_RGB_COLORS, &mut bits, None, 0)?;
            SelectObject(dc, bitmap.into());
            Ok(Self { dc, bitmap, bits: bits.cast(), size })
        }
    }
}

impl Drop for Canvas {
    fn drop(&mut self) {
        unsafe {
            let _ = DeleteDC(self.dc);
            let _ = DeleteObject(self.bitmap.into());
        }
    }
}

struct Windows {
    window: HWND,
    canvas: Option<Canvas>,
    place: POINT,
    commands: Receiver<Event>,
}

const STYLE: WINDOW_EX_STYLE = WINDOW_EX_STYLE(WS_EX_LAYERED.0 | WS_EX_TOPMOST.0 | WS_EX_TOOLWINDOW.0 | WS_EX_NOACTIVATE.0);

impl Windows {
    fn new() -> Result<Self, Error> {
        use_real_pixels();
        unsafe {
            CreateMutexW(None, true, w!("Local\\Auphen"))?;
            if GetLastError() == ERROR_ALREADY_EXISTS {
                return Err("Auphen is already running".into());
            }
            let instance: HINSTANCE = GetModuleHandleW(None)?.into();
            let class = WNDCLASSW {
                lpfnWndProc: Some(on_window),
                hInstance: instance,
                lpszClassName: w!("AuphenOverlay"),
                hCursor: LoadCursorW(None, IDC_ARROW)?,
                ..Default::default()
            };
            if RegisterClassW(&class) == 0 {
                return Err(windows::core::Error::from_win32().into());
            }
            let window = CreateWindowExW(STYLE, w!("AuphenOverlay"), w!("Auphen"), WS_POPUP, 0, 0, 0, 0, None, None, Some(instance), None)?;
            let (events, commands) = channel();
            watch_shortcut(events)?;
            Ok(Self { window, canvas: None, place: POINT::default(), commands })
        }
    }

    fn accept_clicks(&self, accept: bool) {
        let style = if accept { STYLE } else { STYLE | WS_EX_TRANSPARENT };
        unsafe {
            SetWindowLongPtrW(self.window, GWL_EXSTYLE, style.0 as isize);
        }
    }

    fn handle_messages(&self) {
        let mut message = MSG::default();
        unsafe {
            while PeekMessageW(&mut message, None, 0, 0, PM_REMOVE).as_bool() {
                DispatchMessageW(&message);
            }
        }
    }
}

impl Platform for Windows {
    fn base_alpha(&self) -> u8 {
        1
    }

    fn show(&mut self) -> Result<Screen, Error> {
        let mut at = POINT::default();
        let mut info = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
        unsafe {
            GetCursorPos(&mut at)?;
            GetMonitorInfoW(MonitorFromPoint(at, MONITOR_DEFAULTTONEAREST), &mut info).ok()?;
        }
        let RECT { left, top, right, bottom } = info.rcMonitor;
        let size = SIZE { cx: right - left, cy: bottom - top };
        if self.canvas.as_ref().is_none_or(|canvas| canvas.size != size) {
            self.canvas = Some(Canvas::new(size)?);
        }
        self.place = POINT { x: left, y: top };
        self.accept_clicks(true);
        let frame = Rect::new(left as f64, top as f64, size.cx as f64, size.cy as f64);
        Ok(Screen { frame })
    }

    fn hide(&mut self) -> Result<(), Error> {
        unsafe {
            let _ = ShowWindow(self.window, SW_HIDE);
        }
        Ok(())
    }

    fn pointer(&mut self) -> Result<Point, Error> {
        let mut at = POINT::default();
        unsafe { GetCursorPos(&mut at)? };
        Ok(Point::new(at.x as f64, at.y as f64))
    }

    fn present(&mut self, map: &Pixmap) -> Result<(), Error> {
        let Some(canvas) = &self.canvas else { return Ok(()) };
        if (map.width() as i32, map.height() as i32) != (canvas.size.cx, canvas.size.cy) {
            return Ok(());
        }
        // The bitmap has exactly four bytes for each pixel of this size.
        let bits = unsafe { std::slice::from_raw_parts_mut(canvas.bits, map.data().len()) };
        for (out, &[r, g, b, a]) in bits.as_chunks_mut::<4>().0.iter_mut().zip(map.data().as_chunks::<4>().0) {
            *out = [b, g, r, a];
        }
        let blend = BLENDFUNCTION {
            BlendOp: AC_SRC_OVER as u8,
            BlendFlags: 0,
            SourceConstantAlpha: 255,
            AlphaFormat: AC_SRC_ALPHA as u8,
        };
        let source = POINT::default();
        unsafe {
            UpdateLayeredWindow(
                self.window,
                None,
                Some(&self.place),
                Some(&canvas.size),
                Some(canvas.dc),
                Some(&source),
                COLORREF(0),
                Some(&blend),
                ULW_ALPHA,
            )?;
            let _ = ShowWindow(self.window, SW_SHOWNOACTIVATE);
        }
        Ok(())
    }

    fn poll(&mut self, timeout: Duration) -> Result<Vec<Event>, Error> {
        let started = Instant::now();
        loop {
            self.handle_messages();
            let mut events = CLICKS.with(|clicks| std::mem::take(&mut *clicks.borrow_mut()));
            events.extend(self.commands.try_iter());
            let left = timeout.saturating_sub(started.elapsed());
            if !events.is_empty() || left.is_zero() {
                return Ok(events);
            }
            unsafe {
                MsgWaitForMultipleObjectsEx(None, left.as_millis().clamp(1, 3_600_000) as u32, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
            }
        }
    }

    fn click(&mut self, at: Point) -> Result<(), Error> {
        let mouse = |flags: MOUSE_EVENT_FLAGS| INPUT {
            r#type: INPUT_MOUSE,
            Anonymous: INPUT_0 { mi: MOUSEINPUT { dwFlags: flags, ..Default::default() } },
        };
        self.accept_clicks(false);
        unsafe {
            SetCursorPos(at.x.round() as i32, at.y.round() as i32)?;
            std::thread::sleep(Duration::from_millis(25));
            SendInput(&[mouse(MOUSEEVENTF_LEFTDOWN)], size_of::<INPUT>() as i32);
            std::thread::sleep(Duration::from_millis(45));
            SendInput(&[mouse(MOUSEEVENTF_LEFTUP)], size_of::<INPUT>() as i32);
        }
        std::thread::sleep(Duration::from_millis(40));
        self.accept_clicks(true);
        Ok(())
    }
}

// Buttons ----------------------------------------------------------------------------------------

struct Automation {
    automation: IUIAutomation,
    condition: IUIAutomationCondition,
    cache: IUIAutomationCacheRequest,
    elements: Vec<(UIA_CONTROLTYPE_ID, IUIAutomationElement)>,
}

fn role(kind: UIA_CONTROLTYPE_ID) -> Option<Role> {
    #[allow(non_upper_case_globals)]
    Some(match kind {
        UIA_ButtonControlTypeId | UIA_SplitButtonControlTypeId => Role::Button,
        UIA_MenuItemControlTypeId => Role::MenuItem,
        UIA_HyperlinkControlTypeId => Role::Link,
        UIA_EditControlTypeId | UIA_SpinnerControlTypeId => Role::Field,
        UIA_CheckBoxControlTypeId | UIA_RadioButtonControlTypeId => Role::Toggle,
        UIA_ComboBoxControlTypeId | UIA_TabItemControlTypeId => Role::Choice,
        UIA_ListItemControlTypeId | UIA_TreeItemControlTypeId | UIA_DataItemControlTypeId => Role::Row,
        _ => return None,
    })
}

impl Automation {
    fn new() -> Result<Self, Error> {
        use_real_pixels();
        unsafe {
            CoInitializeEx(None, COINIT_MULTITHREADED).ok()?;
            let automation: IUIAutomation = CoCreateInstance(&CUIAutomation, None, CLSCTX_INPROC_SERVER)?;
            let visible = automation.CreatePropertyCondition(UIA_IsOffscreenPropertyId, &VARIANT::from(false))?;
            let enabled = automation.CreatePropertyCondition(UIA_IsEnabledPropertyId, &VARIANT::from(true))?;
            let condition = automation.CreateAndCondition(&visible, &enabled)?;
            // Fetch everything in one request, which is far faster than asking for each value.
            let cache = automation.CreateCacheRequest()?;
            for property in [UIA_NamePropertyId, UIA_ControlTypePropertyId, UIA_BoundingRectanglePropertyId] {
                cache.AddProperty(property)?;
            }
            Ok(Self { automation, condition, cache, elements: Vec::new() })
        }
    }
}

impl Scanner for Automation {
    fn scan(&mut self) -> Result<Vec<Target>, Error> {
        self.elements.clear();
        let mut targets = Vec::new();
        unsafe {
            let window = GetForegroundWindow();
            if window.is_invalid() {
                return Ok(targets);
            }
            // The window may close at any moment, which is not an error worth reporting.
            let Ok(root) = self.automation.ElementFromHandle(window) else { return Ok(targets) };
            let Ok(found) = root.FindAllBuildCache(TreeScope_Descendants, &self.condition, &self.cache) else { return Ok(targets) };
            for index in 0..found.Length()? {
                if targets.len() >= MAXIMUM_TARGETS {
                    break;
                }
                let Ok(element) = found.GetElement(index) else { continue };
                let Ok(kind) = element.CachedControlType() else { continue };
                let (Some(role), Ok(r)) = (role(kind), element.CachedBoundingRectangle()) else { continue };
                let (w, h) = (r.right - r.left, r.bottom - r.top);
                if !(8..=2200).contains(&w) || !(8..=1500).contains(&h) {
                    continue;
                }
                let name = element.CachedName().map(|name| name.to_string()).unwrap_or_default();
                targets.push(Target::new(role, name.trim(), Rect::new(r.left as f64, r.top as f64, w as f64, h as f64)));
                self.elements.push((kind, element));
            }
        }
        Ok(targets)
    }

    fn press(&mut self, index: usize) -> bool {
        let Some((kind, element)) = self.elements.get(index) else { return false };
        // Anything else needs a real click, for example to put the cursor in a text field.
        if !matches!(role(*kind), Some(Role::Button | Role::MenuItem | Role::Link)) {
            return false;
        }
        unsafe {
            element.GetCurrentPatternAs::<IUIAutomationInvokePattern>(UIA_InvokePatternId).and_then(|pattern| pattern.Invoke()).is_ok()
        }
    }
}
