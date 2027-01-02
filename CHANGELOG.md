# Changes

## 2.1.0

- Risky buttons in Spanish, French, German and Portuguese have to be chosen twice too, such as "Eliminar" and "Nachricht senden". Thanks to [@mvanhorn](https://github.com/mvanhorn).
- On Linux and Windows, the three best matches show their names next to the buttons, which helps with icons. Thanks to [@mvanhorn](https://github.com/mvanhorn).
- On macOS, button names no longer cover other buttons. In a toolbar, "Delete" could be written on top of Print.
- A name is left out when there is no clear room for it.

## 2.0.0

The idea is the same: aim in a direction, lock on, click. It now works for shaky hands, and on more systems.

### New systems

- Windows 10 and 11
- Linux on X11, and on Wayland with Hyprland (Omarchy) and Sway
- Android 10 and later

### Better aiming

- Tremor no longer makes the selected button jump around, which used to stop the timer from ever finishing.
- The timer no longer restarts when the aim crosses an invisible line.
- Away from the dial, the button under the pointer is selected. In crowded toolbars, a neighbour used to win.
- Auphen notices tremor and adds more help. It never gives less help than you chose.

### Safer clicking

- Nothing is clicked until you move, both when the dial opens and after each click.
- Risky buttons such as Delete and Send have to be chosen twice.
- The Mac app no longer guesses where buttons might be. When an app described few of them, it offered spots such as the middle of the toolbar or the close button, and the timer could click them.
- Only a tap of Control on its own opens the overlay. `Control-C` and other shortcuts no longer do.

### Fixed on macOS

- The app only started from inside Xcode, because it looked for part of itself in the wrong folder.
- App profiles for Finder, Safari, Xcode, Photoshop and Blender were never loaded.
- Usage numbers were written to disk 30 times a second, and the averages were wrong.
- The overlay opened on the main screen even when the pointer was on another one.
- The dial now says when it finds no buttons.

## 1.0.0

The first version, for macOS.
