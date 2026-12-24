//! On Wayland an app cannot know where its window is, so ask the desktop.

use auphen_core::{Point, Rect};
use serde_json::Value;
use std::process::Command;

fn run(program: &str, arguments: &[&str]) -> Option<Value> {
    let output = Command::new(program).args(arguments).output().ok()?;
    serde_json::from_slice(&output.stdout).ok()
}

/// The process and position of the window in front.
#[derive(Debug, PartialEq)]
pub struct ActiveWindow {
    pub pid: u32,
    pub frame: Rect,
}

pub fn active_window() -> Option<ActiveWindow> {
    if std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_some() {
        hyprland(&run("hyprctl", &["activewindow", "-j"])?)
    } else if std::env::var_os("SWAYSOCK").is_some() {
        sway(&run("swaymsg", &["-t", "get_tree", "-r"])?)
    } else {
        None
    }
}

fn hyprland(window: &Value) -> Option<ActiveWindow> {
    let pair = |name: &str| Some((window[name][0].as_f64()?, window[name][1].as_f64()?));
    let ((x, y), (w, h)) = (pair("at")?, pair("size")?);
    Some(ActiveWindow { pid: window["pid"].as_u64()? as u32, frame: Rect::new(x, y, w, h) })
}

fn sway(node: &Value) -> Option<ActiveWindow> {
    if node["focused"] == true && node["pid"].is_u64() {
        let number = |rect: &str, key: &str| node[rect][key].as_f64();
        return Some(ActiveWindow {
            pid: node["pid"].as_u64()? as u32,
            frame: Rect::new(
                number("rect", "x")? + number("window_rect", "x")?,
                number("rect", "y")? + number("window_rect", "y")?,
                number("window_rect", "width")?,
                number("window_rect", "height")?,
            ),
        });
    }
    ["nodes", "floating_nodes"].iter().filter_map(|key| node[key].as_array()).flatten().find_map(sway)
}

/// Where the focused screen starts in the desktop's shared coordinates.
pub fn focused_output() -> Option<Point> {
    let (list, at): (Value, fn(&Value) -> (&Value, &Value)) = if std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_some() {
        (run("hyprctl", &["monitors", "-j"])?, |o| (&o["x"], &o["y"]))
    } else if std::env::var_os("SWAYSOCK").is_some() {
        (run("swaymsg", &["-t", "get_outputs", "-r"])?, |o| (&o["rect"]["x"], &o["rect"]["y"]))
    } else {
        return None;
    };
    let output = list.as_array()?.iter().find(|output| output["focused"] == true)?;
    let (x, y) = at(output);
    Some(Point::new(x.as_f64()?, y.as_f64()?))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn reads_hyprland_windows() {
        let window = json!({"at": [20, 60], "size": [900, 700], "pid": 42});
        assert_eq!(hyprland(&window), Some(ActiveWindow { pid: 42, frame: Rect::new(20.0, 60.0, 900.0, 700.0) }));
        assert_eq!(hyprland(&json!({})), None);
    }

    #[test]
    fn finds_the_focused_sway_window() {
        let window = json!({"focused": true, "pid": 7, "rect": {"x": 100, "y": 50, "width": 400, "height": 300},
            "window_rect": {"x": 2, "y": 24, "width": 396, "height": 274}});
        let tree = json!({"focused": false, "nodes": [{"focused": false, "nodes": []}, {"focused": false, "floating_nodes": [window]}]});
        assert_eq!(sway(&tree), Some(ActiveWindow { pid: 7, frame: Rect::new(102.0, 74.0, 396.0, 274.0) }));
    }
}
