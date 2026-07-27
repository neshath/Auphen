# Architecture

## Modules

- `AuphenCore`
  - motion analysis
  - prediction
  - Accessibility scanning
  - local OCR target scanning
  - per-app layout mapping
  - ranking
  - profiles
  - metrics
  - rendering helpers
  - activation

- `AuphenApp`
  - app entry point
  - menu bar status item
  - hotkey registration
  - overlay window
  - settings window
  - coordinator wiring

## Data Flow

1. The hotkey toggles overlay visibility.
2. Motion samples are updated from cursor position.
3. The frontmost app profile is selected or overridden by the user setting.
4. Accessibility, visual OCR, and predicted layout targets are merged.
5. Targets are cached, deduplicated, and ranked.
6. The overlay renders latched Bezier guidance paths and endpoint labels.
7. Clicking near a path or endpoint activates the selected target.
8. Metrics are stored locally.

## Storage

- User defaults for settings
- JSON for profiles and metrics

## Constraints

- no cloud
- no telemetry
- no network calls
- local OCR only, no screenshot upload
- coordinate clicks are used only when real Accessibility activation is unavailable
- predicted layout targets are labeled as predictions, not guaranteed real controls
