# GnomeTab — GNOME-Style Grouped Application Switcher for macOS

**GnomeTab** brings the classic GNOME Shell grouped Alt+Tab application switcher to macOS:

- **Top Application Bar**: Groups running apps by application, sorted by most-recently-used (MRU), with a crisp highlight tile and downward triangle (`▼`) beneath the selected app.
- **Anchored Window Preview Tray**: Displays live window thumbnails (via macOS `ScreenCaptureKit`) for the selected application directly beneath its app icon, with full titles below each preview.
- **Native GNOME Keyboard Ergonomics**:
  - `⌥ Option + Tab` (or `⌘ Command + Tab` / `⌃ Control + Tab`, configurable in Settings): Switch between grouped applications.
  - `⌥ Option + Shift + Tab`: Cycle applications backward.
  - `⌥ Option + `` ` `` (or `^`/`§` — the key above Tab on both US ANSI and EU ISO keyboards): Cycle directly through windows of the selected (or current) application.
  - `↓` / `↑`: Enter or leave the window preview tray.
  - `←` / `→`: Navigate apps (top bar) or windows (preview tray).
  - `Q` / `W` / `H` / `M`: Quit selected app, close highlighted window, hide app, or minimize window while the switcher is open.
  - `Esc`: Cancel without switching; releasing the modifier key (or clicking any app/window) switches immediately.
- **GNOME Window Tiling**:
  - `⌥ Alt + ←` / `⌥ Alt + →`: Snap active window to the left or right half of the screen.
  - `⌥ Alt + ↑`: Maximize active window to fill the visible screen (not macOS native Full Screen Spaces).
  - `⌥ Alt + ↓`: Restore window back to its previous size and position.
  - `⌥ Alt + 1` / `⌥ Alt + 2` / `⌥ Alt + 3`: Snap active window to the left, middle, or right third of the screen.
  - All modifiers (including `⌘ Super / Command`, `⌃⌥`, `⌃⌘`) and optional window gaps are configurable under **Settings → Tiling**.
- **Scroll Reverser (Mouse ≠ Touchpad)**:
  - Opt-in under **Settings → Scrolling** (or the menu bar) to reverse **Mouse** and **Trackpad (Touchpad)** independently — e.g. keep **Natural** scrolling on your MacBook trackpad while using **Traditional** scroll wheel direction on an external mouse, with per-axis vertical/horizontal toggles.
- **Bundled AltGr WEur v1.6 Keyboard Layout**:
  - Includes the Western European **AltGr WEur v1.6** `.keylayout` (with **`⌥+S → ß`** and **`⇧⌥+S → ẞ`** in addition to `⌥+8 → ß`) + EU flag icon inside `GnomeTab.app`.
  - One-click **Install & Set Default** / **Make Sole Default Layout** under **Settings → Keyboard** (or the menu bar) installs to `~/Library/Keyboard Layouts` (no admin password needed), promotes it to macOS's `#1` default layout in `com.apple.HIToolbox`, and activates immediately.
  - Optional **Keep AltGr WEur v1.6 active across all app switches** and **Reserve Right Option (AltGr) for typing symbols (`¡ ² ³ |`)** toggles.
- **Instant & Lightweight**: Caches thumbnails on window focus changes (so minimized and other-Space windows keep crisp previews) and refreshes live screenshots asynchronously without blocking the overlay.

## Download (Prebuilt Release)

Download the latest release from [GitHub Releases](https://github.com/FHNW-Security-Lab/MacOS-Gnome-AltTab/releases):

1. Download `GnomeTab-v1.3.2-macos-arm64.dmg` (or `GnomeTab-v1.3.2-macos-arm64.zip`).
2. Drag `GnomeTab.app` into `/Applications`.
3. Because the release is ad-hoc signed (not notarized with an Apple Developer ID), if macOS Gatekeeper blocks the first launch, clear the quarantine attribute once:
   ```bash
   xattr -dr com.apple.quarantine /Applications/GnomeTab.app
   open /Applications/GnomeTab.app
   ```

## Build from Source

```bash
# Run unit tests
swift test

# Build GnomeTab.app in ./build/GnomeTab.app
./Scripts/build-app.sh release

# Build and install directly into /Applications/GnomeTab.app
./Scripts/build-app.sh release --install

# Launch
open build/GnomeTab.app
```

## Permissions

On first launch, GnomeTab opens **Settings → Permissions**:

1. **Accessibility** *(required)*: Lets GnomeTab intercept `⌥+Tab` / `⌘+Tab`, list each app's windows (including minimized windows), and raise specific windows.
2. **Screen Recording** *(recommended)*: Used solely via Apple's `ScreenCaptureKit` to render live window thumbnails in the bottom preview tray. Without it, GnomeTab still works with clean placeholder window cards.
