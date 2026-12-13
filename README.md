# mac-cli

Control your Mac from a terminal, including from your phone over SSH. Launch apps, manage media and clipboard, view your screen, or try an experimental touch interface for individual windows.

`mac phone` is experimental. It has automated tests, but live streaming, window resizing, and the Rex phone experience still need verification. Contributions and reports are welcome.

## Requirements

- macOS 14 or later with an unlocked graphical session for screen and input features.
- Xcode or Swift 5.9 or later to build from source.
- Screen Recording and Accessibility permissions for the app that runs `mac`, as needed. Some commands may also trigger macOS Automation permission prompts.

## Install with Homebrew

```sh
brew install govijr/tap/mac-cli
```

The formula builds from source and requires Xcode or the Xcode Command Line Tools.

## Install from source

```sh
git clone https://github.com/govijr/mac-cli.git
cd mac-cli
swift build -c release
.build/release/mac --help
```

Optionally copy `.build/release/mac` into a directory on your `PATH`, such as `/opt/homebrew/bin` on Apple Silicon Homebrew installations. Run `mac --help` for available commands.

## Commands

| Command | What it does |
|---|---|
| `mac apps` / `mac front` | running apps (`*` = frontmost) / frontmost app |
| `mac open <app>` / `mac quit <app>` | open or switch to / quit (fuzzy name match) |
| `mac clip` / `mac clip <text>` / `… \| mac clip` | read / set the clipboard |
| `mac vol [0-100\|up\|down\|mute\|unmute]` | output volume |
| `mac sc` / `mac sc <name> [input]` | list / run Shortcuts |
| `mac now`, `play`, `pause`, `next`, `prev` | Music or Spotify |
| `mac lock` / `mac sleep` | lock screen (needs Accessibility) / sleep |
| `mac type <text>` / `mac key <combo>…` | type text / press keys (`cmd+tab`, `cmd+shift+4`) |
| `mac shot [cells…]` | screenshot in the terminal with a lettered grid |
| `mac phone [--port N]` | touch launcher and single-window remote control in Rex’s browser |
| `mac view [--fps N]` | live view you can tap, drag, scroll and type into |

### `mac phone`

Run this in a Rex terminal on your Mac from your phone. The Mac needs an unlocked graphical session. No separate phone app or web build is required.

```sh
swift build -c release
.build/release/mac phone
```

1. Tap the complete private localhost link in Rex. Rex forwards the port and opens the page in its in-app browser. If the port is busy, use `mac phone --port 9001`.
2. On first use, allow **Accessibility** and **Screen & System Audio Recording** for the host running the command in System Settings → Privacy & Security. Restart the host if prompted and use the new link.
3. Pick a running app or search installed apps. Start with a normal Safari window. The Mac opens or activates the app, fits its focused window to the phone where possible, and sends just that window as JPEG frames. The Mac pointer and keyboard are shared with the phone.

| Gesture or control | Result |
|---|---|
| Tap or double-tap | Click or double-click |
| Swipe on the window | Scroll vertically |
| Pinch, then move two fingers | Zoom and pan locally |
| Top-right corners | Toggle 2× zoom or return to fit |
| Hand | Toggle between scroll and drag |
| Keyboard | Compose text, then send it. Send an empty field for Return |
| ⌘ | Show shortcuts and navigation keys |
| Swipe across the bottom toolbar | Switch running apps |
| Home, back chevron, or swipe up on the toolbar | Restore the window and return to the launcher |

The server binds only to `127.0.0.1` (default port 7842). Anyone who can reach it and has the full link can operate the Mac. Keep the link out of recordings and logs, and never expose this port publicly. **Ctrl-C** stops the server and invalidates its link. Closing or backgrounding the page asks the Mac to restore the window. If the connection drops, restoration is attempted after about 12 seconds without a frame or input request. Force-killing the process prevents cleanup.

Only one focused window is controlled at once. Full-screen windows keep their size. Apps may enforce a minimum width or refuse resizing. Separate menus, sheets, and dialogs may be missing from the capture. If focus changes, reopen the app. Use `mac view` when you need the entire desktop.

### `mac shot`

The screen is split into columns `a–h` and rows `1–6`. `mac shot c3` zooms into that cell; chain cells to zoom further (`mac shot c3 b2`).

Options: `--no-grid`, `--mode blocks|iterm|kitty` (auto-detected; `blocks` works in any truecolor terminal), `--width N`, `--save file.png`.

Needs Screen Recording permission for the terminal running it.

### `mac view`

A live picture of the main display. In terminals with the kitty graphics protocol (Rex, Ghostty, kitty, WezTerm) it sends full-resolution frames and, where supported, pixel-precise mouse reports (mode 1016); anywhere else it falls back to coloured half-blocks. Unchanged frames aren't re-sent. Default 2 fps.

The terminal app running `mac view` is left out of the capture so it doesn't film itself. Options: `--mode auto|kitty|blocks`, `--hide <app>` (hide another app too), `--show-self`, `--fps N`.

| Input | Does |
|---|---|
| tap / click | click on the Mac (tap twice quickly for a double-click; right button = right-click) |
| drag | drag on the Mac |
| swipe / wheel | scroll the Mac, or pan the view after `s` |
| `+` `-` `0` | zoom in / out / reset (up to 16×) |
| arrows or `h j k l` | pan |
| `c` | centre on the Mac's pointer (shown as a pink ●) |
| `i` | type mode: keys go to the Mac; `Ctrl-]` to leave |
| `:` | command: `type hi`, `key cmd+tab`, `open Safari`, `zoom c3`, `zoom 4`, `fps 4`, `q` |
| `q` | quit |

Needs Screen Recording (to see) and Accessibility (to click and type) permission for the terminal app running it.

## Roadmap

1. ✅ `mac` command CLI
2. ✅ `mac shot` with grid zoom
3. ✅ `mac view` — live view with tap to click, swipe to scroll, zoom and pan
4. `mac phone` — touch launcher and portrait windows (experimental)

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for development and testing guidance. For security reports, see [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE).
