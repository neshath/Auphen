# Auphen - Extending to Linux, Windows & Omarchy OS

![Illustration of Auphen: glowing paths run from the cursor to small buttons, and the Save button is locked on, ready to auto-click](docs/auphen-hero.png)

Auphen is a local-first macOS assistive interaction layer that makes dense desktop apps easier to control.

Press `CTRL`, move toward a glowing path, click once, and Auphen activates the underlying UI target.

## Why It Exists

Precise cursor control is hard for many people: motor impairments, tremor, fatigue, injury, or high-density professional apps all increase targeting effort. macOS Accessibility exposes many controls, but it does not give users a fast visual way to steer toward the right action.

Auphen turns nearby UI into large predictive paths, so the user aims directionally instead of landing exactly on a small button.

## Current Demo

- Native menu bar macOS app.
- Full-screen transparent overlay above other apps.
- Hotkey-triggered scan of the active app.
- Curved glowing radial paths from the cursor origin.
- Latched path highlighting and endpoint labels.
- One-click activation of the selected target.
- Local Accessibility scan, local OCR scan, and per-app layout prediction fallback.
- Local-only settings and metrics.

## Demo Flow

1. Grant Accessibility and Screen Recording permissions.
2. Open Finder, Calendar, or Safari.
3. Press `ctrl`.
4. Move toward a glowing path.
5. Click once near the path or endpoint.
6. Auphen activates the real UI target and closes the overlay.

## Privacy

Auphen is designed for local-first assistive control.

- No network sockets.
- No cloud sync.
- No analytics SDK.
- No telemetry uploads.
- OCR runs locally through Apple Vision.
- Screenshots are not uploaded.
- Metrics are stored locally in Application Support.

## How It Works

Auphen combines three target sources:

- `Accessibility`: real controls exposed by the frontmost app through macOS Accessibility.
- `Visual`: local OCR text targets from the frontmost window for apps with incomplete Accessibility metadata.
- `Predicted`: app-specific layout maps for common toolbar/sidebar/control regions.

Targets are ranked using cursor motion, distance, role, confidence, and profile preferences. The overlay renders only the top-ranked candidates to keep the visual field usable.

## Requirements

- macOS 14 or later
- Xcode 16 or later
- Accessibility permission
- Screen Recording permission for OCR fallback

## Build

```bash
swift test --disable-sandbox
xcodebuild -project Auphen.xcodeproj -scheme Auphen -derivedDataPath /private/tmp/AuphenDerivedData build
```

## Run

Open `Auphen.xcodeproj` in Xcode and press Run.

The default hotkey is `Option + Space`.

## Known Limits

- Not every app exposes complete Accessibility metadata.
- OCR targets improve coverage but do not yet detect every icon-only button.
- Predicted layout targets are heuristics, not guaranteed controls.
- Current capture uses a compatibility path that should be replaced with ScreenCaptureKit before distribution.
- This is a demo/MVP, not a notarized production release.

## Next Technical Milestones

- ScreenCaptureKit-based capture pipeline.
- Lightweight local vision model for icon/button detection.
- Per-app learned layout atlas from successful user activations.
- Safer confirmation mode for high-risk actions.
- Performance budget enforcement for dense UIs.

## Sponsor Auphen

Small buttons are hard to hit when you live with tremor, fatigue, injury or a motor impairment. Auphen turns them into large glowing paths: aim in a direction, click once, done.

It works today as a macOS demo. It runs locally, with no cloud and no telemetry.

Your sponsorship will fund:

- Bringing Auphen to Linux, Windows and Omarchy OS
- Better detection of icon-only buttons
- Testing with people who have motor impairments
- A signed, easy-to-install macOS release

**[Sponsor on GitHub](https://github.com/sponsors/neshath)** or **[Buy Me a Coffee](https://buymeacoffee.com/nesh3d)**

Sponsoring as a company or foundation? [Open an issue](https://github.com/neshath/Auphen/issues/new?title=Sponsorship) to get in touch.
