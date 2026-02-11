# Apostrophe for macOS

A macOS (Apple Silicon) fork of [Apostrophe](https://gitlab.gnome.org/World/apostrophe), the GNOME Markdown editor.

![Apostrophe](screenshots/main.png)

## About This Fork

This is an independent fork of Apostrophe, ported to run natively on macOS (aarch64-darwin / Apple Silicon). The upstream project is a GNOME-native GTK4 markdown editor developed by Manuel Genovés.

**Why a fork?** The upstream project [explicitly bans AI-assisted contributions](https://gitlab.gnome.org/World/apostrophe#use-of-generative-ai). This fork was developed with AI assistance (Claude) and I am proud of that — AI is a tool, and I use it. Since upstream does not accept AI-assisted work, this lives as an independent fork. All changes are clearly documented.

This fork is distributed under the same **GPL-3.0-or-later** license as the original, in full compliance with the license terms. All original copyright notices and license headers are preserved. This is a modified version per GPLv3 §5.

## What Works

- Full markdown editor with GTK4 syntax highlighting
- **Native macOS preview window** using Apple's WKWebView (via PyObjC) — replaces WebKit2GTK which is unavailable on macOS
- Live preview updates as you type (Ctrl+P to toggle)
- Scroll synchronization between editor and preview
- File open / save / export via pandoc
- Spell checking, focus mode, Hemingway mode
- Light / dark / sepia themes
- All dependencies isolated in a Nix flake — `nix develop` to enter, `exit` to leave clean

## Known Issues

- **"File changed on disk" banner** appears after saving (pre-existing upstream race condition in the file monitor)
- Some GTK allocation warnings on macOS (cosmetic, does not affect functionality)
- Preview opens in a separate native window rather than a side panel (macOS WKWebView cannot embed in a GTK window)

## Changes from Upstream

Two commits on top of upstream `main` (v3.4, commit `437c521`):

### 1. Base macOS port (`dadc7b9`)
- Added `flake.nix` + `flake.lock` for a fully reproducible Nix dev environment
- Fixed `locale.textdomain` / `locale.bindtextdomain` not available on macOS (wrapped in `try/except`)
- Made all WebKit2GTK imports conditional — the editor works without it
- Fixed multiprocessing `spawn` vs `fork` issue on macOS for the markup parser (macOS defaults to `spawn` which can't pickle GTK objects)

### 2. Native WKWebView preview (`43a1353`)
- Created `apostrophe/preview_web_view_macos.py` — a native `NSWindow` + `WKWebView` using PyObjC
- Wired into `PreviewHandler`: automatically uses native preview when WebKit2GTK is unavailable
- Added `pyobjc-core`, `pyobjc-framework-Cocoa`, `pyobjc-framework-WebKit`, `pyobjc-framework-Quartz` to Nix flake
- Proper cleanup on window close to avoid PyObjC/GObject conflicts
- Scroll sync and live preview updates work via the same `scroll.js` injection as upstream
- External links open in the default browser

### Files changed (vs upstream)
```
apostrophe.in                          |   8 +-   (locale fix)
apostrophe/inline_preview.py           |  12 +-   (conditional WebKit import)
apostrophe/preview_handler.py          | 136 +++  (macOS preview path)
apostrophe/preview_web_view.py         |  20 +-   (conditional WebKit import)
apostrophe/preview_web_view_macos.py   | 326 +++   (NEW — native WKWebView)
apostrophe/text_view_markup_handler.py |   7 +-   (fork context fix)
flake.lock                             |  27 +++   (NEW — Nix lock)
flake.nix                              | 121 +++   (NEW — Nix dev shell)
```

## Prerequisites

### 1. Install Nix

If you don't have Nix yet:

```bash
curl -L https://nixos.org/nix/install | sh
```

Follow the prompts. On macOS this installs the multi-user daemon. After installation, restart your terminal.

### 2. Enable Flakes

Nix flakes are an experimental feature that needs to be opted in. Add this to `~/.config/nix/nix.conf` (create the file if it doesn't exist):

```
experimental-features = nix-command flakes
```

Then restart the Nix daemon:

```bash
sudo launchctl stop org.nixos.nix-daemon
sudo launchctl start org.nixos.nix-daemon
```

## Install as macOS App

Build the `.app` bundle and copy it to `/Applications`:

```bash
nix build github:storozhenko98/apostrophe-macos#app
cp -r result/Applications/Apostrophe.app /Applications/
```

Then launch Apostrophe from Finder, Spotlight, or the Dock like any other app.

Or run directly without installing:

```bash
nix run github:storozhenko98/apostrophe-macos
```

**Note:** Nix must remain installed — the app's dependencies (GTK4, libadwaita, Python, pandoc, etc.) are served from the Nix store at runtime.

## Building from Source

### Clone

```bash
git clone https://github.com/storozhenko98/apostrophe-macos.git
cd apostrophe-macos
```

### Quick build & run (via Nix)

```bash
nix build   # produces result/bin/apostrophe
nix run     # or just launch directly
```

### Development workflow

Enter the dev shell:

```bash
nix develop
```

This downloads and sets up all dependencies (GTK4, libadwaita, GtkSourceView5, libspelling, pandoc, Python + PyObjC, etc.) in an isolated environment. First run takes a few minutes; subsequent runs are instant.

Build:

```bash
meson setup builddir --prefix=$PWD/install -Dprofile=development
ninja -C builddir
```

Run:

```bash
python3 builddir/local-apostrophe
```

The editor opens. Press **Ctrl+P** to toggle the live preview window.

Leave the dev environment:

```bash
exit
```

Everything is contained in the Nix store — nothing is installed globally on your system.

## License

This project is licensed under the **GNU General Public License v3.0 or later** (GPL-3.0-or-later), the same license as the original Apostrophe project.

- Original project: [Apostrophe](https://gitlab.gnome.org/World/apostrophe) by Manuel Genovés and contributors
- Original developer: Wolf Vollprecht
- This fork: macOS port by [@storozhenko98](https://github.com/storozhenko98), developed with AI assistance

See the source file headers for individual copyright notices. The full license text is available at <https://www.gnu.org/licenses/gpl-3.0.html>.

## Contributing

Contributions are welcome — including AI-assisted ones. Open an issue or PR.
