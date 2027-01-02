# How Auphen is built

## The interaction

Every version follows the same steps, about 30 times a second while the dial is open:

1. **Smooth the pointer.** How much depends on the tremor level.
2. **Rank the buttons.** Near the dial, by how well they match the direction. Away from the dial, the button under the pointer comes first.
3. **Lock on.** The timer starts when a button is selected and starts over when another one takes its place.
4. **Click** when the timer ends, unless the button is risky and has not been confirmed.
5. **Wait** until the pointer has clearly moved before the next click.

The tremor level is the higher of what the person chose and what is measured while the hand is nearly still.

## The code

| Part | macOS | Linux and Windows | Android |
|---|---|---|---|
| Interaction | `AuphenCore`, `AppCoordinator` | `desktop/core` | `app.auphen.core` |
| Finding buttons | Accessibility, on-device text recognition | AT-SPI, UI Automation | AccessibilityNodeInfo |
| Overlay | Core Animation | `tiny-skia` on X11, layer-shell or a layered window | A view in an accessibility overlay |
| Opening it | Tap Control | Tap Ctrl, or `auphen toggle` on Wayland | A button on the screen |
| Pressing | Accessibility, then a mouse click | Accessibility, then a mouse click | Accessibility, then a tap |

`desktop/core` and `app.auphen.core` do not depend on any system, so they can be tested anywhere. When you change how the interaction behaves, change all three.

## Rules

- No internet connections. The Android app does not even ask for the permission.
- Read the screen only while the dial is open.
- Press the real button through accessibility first. Use a mouse click or tap only when that fails.
- Never click without a deliberate movement.
- Only offer buttons and labels that were really found. Never a guessed position.
- Never draw a name on another button, or closer to another button than to its own.

## Checking it

- Unit tests cover the interaction on every system.
- `desktop/tests/linux.sh`, `desktop/tests/windows.ps1` and `android/tests/device.sh` start the real app next to a sample app, move a simulated hand, and check which buttons were pressed.
- `cargo run --release --example simulate` measures accuracy for virtual people with different amounts of tremor.
