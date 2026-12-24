# Auphen YC Demo Script

## 15-Second Pitch

Auphen is a local macOS assistive control layer. It turns small desktop buttons into large glowing paths, so people with motor difficulty can aim directionally and click once instead of precisely targeting tiny UI controls.

## 60-Second Demo

1. Open Auphen from Xcode.
2. Open the menu bar item and verify Accessibility + Screen Recording are ready.
3. Open Finder.
4. Tap `Control`.
5. Move toward a glowing path.
6. Hold still until the timer fills, or click once.
7. The real Finder target activates.
8. Tap `Control` again to close, then repeat once in Calendar or Safari to show cross-app behavior.

## What To Say While Demoing

“The app scans the active desktop UI locally. It prefers real macOS Accessibility controls, augments incomplete apps with local OCR, and falls back to layout prediction. The user does not need to hit the button exactly; they move toward the path, Auphen latches the intent, and one click activates the target.”

## Best Apps To Demo

- Finder: strongest native Accessibility coverage.
- Calendar: good visual proof for layout prediction and large target paths.
- Safari: useful to show OCR and predicted targets, but some web content remains incomplete.

## Avoid In The Live Demo

- Do not start in Photoshop or Blender unless you already tested that session.
- Do not claim icon-only controls are solved by OCR.
- Do not claim cloud AI or trained local models are already integrated.
- Do not run with debug HUD on unless explaining internals.

## If Something Fails

- If no targets appear, open the Auphen menu and grant Accessibility.
- If OCR/visual labels do not appear, grant Screen Recording.
- If the UI feels slow, reduce visible targets to 3-5 in Settings.
- If clicking does not activate in one app, switch to Finder and demonstrate the proven path.

## YC Framing

Problem: Millions of desktop users struggle with precise pointing, and professional apps keep getting denser.

Insight: The cursor should not require exact target acquisition. The interface can infer intent from direction and expose larger motor paths.

Demo claim: Today’s MVP proves a native overlay, real app scanning, local privacy, predictive ranking, and click-to-activate flow.

Next wedge: Start with macOS power users and accessibility communities, then expand into app-specific profiles for design, code, and productivity tools.
