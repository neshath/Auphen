# Auphen - for macOS, Linux, Windows, Omarchy OS & Android

![Illustration of Auphen: glowing paths run from the cursor to small buttons, and the Save button is locked on, ready to auto-click](docs/auphen-hero.png)

Small buttons are hard to hit when you live with tremor, fatigue, injury or a motor impairment. Auphen draws a large glowing path to every button. Aim in a direction, let it lock on, and it clicks for you.

- **Works in the apps you already use.** It finds the real buttons through each system's accessibility tools.
- **Hands-free clicking.** Hold still and the click happens on a timer. No precise press needed.
- **Made for shaky hands.** It smooths tremor, and adds more help when your hand shakes more.
- **Private.** Everything stays on your device. No account, no cloud, no tracking.

## How it works

![Animation: a shaky hand misses the Save button. Then the dial opens, the hand aims roughly toward Save, the path locks on, and Auphen clicks it](docs/animations/how-it-works-2d.webp)

| Under the hood | In 3D |
|---|---|
| ![Animation of three layers: your app, its real buttons, and the dial and paths on top. The click travels down to the real button](docs/animations/how-it-works-layers.webp) | ![3D animation of glowing paths arching from the dial to each button, then locking on to Save and pressing it](docs/animations/how-it-works-3d.webp) |

## Where it runs

| System | Status | Get it |
|---|---|---|
| **macOS** 14 or later | The original. The new aiming in version 2 passes its tests, but still needs trying by hand | [Download](https://github.com/neshath/Auphen/releases) or [build it](#macos) |
| **Windows** 10 and 11 | New in version 2. Tested on Windows Server with a sample app | [Download](https://github.com/neshath/Auphen/releases) |
| **Linux**, X11 | New in version 2. Tested with a sample app | [Download](https://github.com/neshath/Auphen/releases) |
| **Omarchy OS**, Hyprland and Sway | New in version 2. Tested on Sway, not yet on Hyprland itself | [Set it up](#omarchy-hyprland-and-sway) |
| **Android** 10 or later | New in version 2. Tested on an emulator | [Download](https://github.com/neshath/Auphen/releases) |
| **GNOME on Wayland** | Not possible yet. It does not allow this kind of overlay | Log in to an X11 session instead |
| **iPhone and iPad** | Not possible. [Here is why](docs/ios.md) | |

Version 2 is new, and so are the Windows, Linux and Android versions. If something does not work in an app you use, please [tell us](https://github.com/neshath/Auphen/issues/new/choose).

## Using it

**On a computer**

1. Tap `Ctrl` on its own. Shortcuts such as `Ctrl+C` still work as usual. On Omarchy, Hyprland and Sway, use the shortcut you choose below.
2. Move the pointer a little from the dial, toward the button you want.
3. Hold still until the timer fills, or click.
4. Tap `Ctrl` again or right-click to close.

**On Android**

1. Turn on Auphen in Settings, Accessibility.
2. Tap the round Auphen button at the edge of the screen.
3. Put a finger anywhere and slide toward the button you want, then hold still.
4. Lift your finger to cancel. Touch with two fingers to close.

**It will not click by surprise**

- Nothing is clicked when the dial opens. It waits until you move.
- After a click it waits again, so resting your hand does not click twice.
- Risky buttons such as Delete and Send have to be chosen twice. This recognises English, Spanish, French, German and Portuguese labels.

## Setting it up

### macOS

The download is not signed by Apple yet. The first time, open it, then go to System Settings, Privacy & Security and choose **Open Anyway**.

Auphen asks for two permissions:

- **Accessibility**, to find buttons and press them.
- **Screen Recording**, to read button labels in apps that do not describe their buttons. This stays on your Mac.

To build it yourself, open `Auphen.xcodeproj` in Xcode 16 or later and press Run.

### Windows

Unzip the download and start `auphen.exe`. Windows may warn that the app is unknown, because it is not signed yet. Apps running as administrator can only be used if Auphen runs as administrator too.

### Linux on X11

```bash
tar xzf auphen-linux-x86_64.tar.gz
sudo install auphen /usr/local/bin/
auphen
```

It needs `at-spi2-core`, which most desktops already have. Apps based on Chrome or Electron may need to be started with `--force-renderer-accessibility`.

### Omarchy, Hyprland and Sway

Install it as above, then start it with your desktop and choose a shortcut.

```ini
# Hyprland
exec-once = auphen
bind = SUPER, A, exec, auphen toggle
```

```ini
# Sway
exec auphen
bindsym Mod4+a exec auphen toggle
```

### Settings

macOS and Android have a settings screen. On Linux and Windows, edit `config.toml` in `~/.config/auphen` or `%APPDATA%\auphen`. Every option is explained in the file.

## Does it help?

In a simulation that runs the real Auphen code, with virtual people pointing at every button once a shaky hand is added:

| Right button on the first try | Normal mouse | Auphen |
|---|---|---|
| News page, steady hand | 100% | 100% |
| News page, strong tremor | 79% | 99.8% |
| Crowded editor, strong tremor | 68% | 100% |
| Usual time with strong tremor | 2 to 3 s | 4 to 4.5 s |

So Auphen trades speed for accuracy. **These are simulated people, and real people will do worse.** Testing with people who have tremor is the most important next step. If you would like to take part, [open an issue](https://github.com/neshath/Auphen/issues/new/choose).

Run it yourself: `cd desktop && cargo run --release --example simulate`

## What it builds on

Auphen puts more than 20 years of pointing research into something you can use every day. It draws on object pointing, the Bubble Cursor, and the area cursors made for people with motor impairments.

## Known limits

- Auphen can only reach buttons that an app describes. On macOS it also reads labels from the screen.
- On very crowded screens, aiming only from the dial is less exact. Move closer to the button instead.
- Apps that draw their own controls, such as Photoshop and Blender, describe few of them. On macOS, Auphen can add the labels it reads there, but not icons.

## What's next

- Test with people who have tremor and limited hand control
- Signed downloads for macOS and Windows
- Risky button labels in even more languages
- Faster reading of on-screen labels on macOS, with ScreenCaptureKit

## For developers

| Folder | What is in it |
|---|---|
| `Sources`, `Tests` | The macOS app, in Swift |
| `desktop` | The Linux and Windows app, in Rust, with a core that does not depend on either |
| `android` | The Android app, in Java |
| `docs` | [How it is built](docs/architecture.md), and where the animations come from |

Every change is built and tested on all four systems. On Linux, Windows and Android, a simulated hand also uses the real app. See [CONTRIBUTING.md](CONTRIBUTING.md) and the [list of changes](CHANGELOG.md).

## Sponsor Auphen

Your sponsorship will fund:

- Testing with people who have motor impairments
- Signed, easy-to-install releases
- Better detection of icon-only buttons
- Support for more systems and languages

**[Sponsor on GitHub](https://github.com/sponsors/neshath)** or **[Buy Me a Coffee](https://buymeacoffee.com/nesh3d)**

Sponsoring as a company or foundation? [Open an issue](https://github.com/neshath/Auphen/issues/new?title=Sponsorship) to get in touch.

## License

[MIT](LICENSE). The desktop app includes the Inter font under the [SIL Open Font License](desktop/app/assets/OFL.txt).
