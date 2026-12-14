# GnomeTab — GNOME-Style Grouped Application Switcher for macOS

**GnomeTab** brings the classic GNOME Shell grouped Alt+Tab application switcher to macOS:

- **Top Application Bar**: Groups running apps by application, sorted by most-recently-used (MRU), with a crisp highlight tile and downward triangle (`▼`) beneath the selected app. Starts on the first (current) app by default (configurable between **First (current) app** and **Second (previous) app** in Settings).
- **Anchored Window Preview Tray**: Hidden by default on `⌥+Tab` (configurable in Settings under **Window previews on open**) and expands on demand with `↓` or `⌥+~` / `⌥+` `` ` `` to show live window thumbnails (via macOS `ScreenCaptureKit`) directly beneath the selected app icon. Pressing `⌥+~` opens the tray immediately and cycles only the current app's windows.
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
  - Enabled by default (`Settings → Scrolling` or menu bar) to reverse **Mouse** scroll wheel independently of your **Trackpad (Touchpad)** — keeping Natural scrolling on the trackpad and Traditional scrolling on external mice, with per-axis vertical/horizontal toggles.
- **Per-Keyboard Linux Modifier Remapping (`Settings → Key Remap`)**:
  - Separate opt-in toggles (OFF by default, independent of keyboard layout) powered by macOS's native per-device HID `UserKeyMapping` (`hidutil`) with automatic USB/Bluetooth hot-plug and wake re-application:
    - **External Keyboards (All Current & Future USB & Bluetooth)**: `Left Ctrl → ⌘ Command` (Copy/Paste/Cut `Ctrl+C/V/X/A/Z`), `Super (Win) → ⌃ Control` (Terminal `^C`), `Left Alt → ⌥ Option/Alt` (Alt+Tab & Tiling). Watches IORegistry `IOHIDEventService` arrival + `IOHIDManager` hot-plug events so every newly connected USB or Bluetooth keyboard is remapped automatically.
    - **Built-in MacBook Keyboard**: Choose either **`Fn` (corner)** or **`Control (⌃)`** as your Copy/Paste (`⌘`) key, with `Option → ⌃ Control` and `Command (beside Space) → ⌥ Alt`.
- **Bundled AltGr WEur v1.6 Keyboard Layout (`Settings → Layout`)**:
  - Separate opt-in layout (OFF by default) bundling **AltGr WEur v1.6** (with **`⌥+S → ß`** and **`⇧⌥+S → ẞ`** in addition to `⌥+8 → ß`) + EU flag icon inside `GnomeTab.app`.
  - One-click **Install & Set Default** / **Make Sole Default Layout** installs to `~/Library/Keyboard Layouts` (no admin password needed), promotes it to macOS's `#1` default layout in `com.apple.HIToolbox`, and activates immediately.
  - Optional **Keep AltGr WEur v1.6 active across all app switches** and **Reserve Right Option (AltGr) for typing symbols (`¡ ² ³ |`)** toggles.
- **Instant & Lightweight**: Caches thumbnails on window focus changes (so minimized and other-Space windows keep crisp previews) and refreshes live screenshots asynchronously without blocking the overlay.

## Download (Prebuilt Release)

Download the latest release from [GitHub Releases](https://github.com/FHNW-Security-Lab/MacOS-Gnome-AltTab/releases):

1. Download `GnomeTab-v1.4.4-macos-arm64.dmg` (or `GnomeTab-v1.4.4-macos-arm64.zip`).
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

## Permissions & Keeping Permissions Across Updates

On first launch, GnomeTab opens **Settings → Permissions**:

1. **Accessibility** *(required)*: Lets GnomeTab intercept `⌥+Tab` / `⌘+Tab`, tile windows, reverse mouse scrolling, and raise individual windows.
2. **Screen Recording** *(recommended)*: Used solely via Apple's `ScreenCaptureKit` to render live window thumbnails in the bottom preview tray. Without it, GnomeTab still works with clean placeholder window cards.

### Preserving Permissions Across Updates
macOS TCC resets Accessibility and Screen Recording permissions whenever an **ad-hoc signed** (`codesign --sign -`) app binary changes hash. To keep permissions automatically across updates when building locally:

```bash
# Run once to create a personal "GnomeTab Code Signing" certificate in your login Keychain
./Scripts/setup-signing-cert.sh

# All subsequent builds automatically sign with that stable certificate & designated requirement
./Scripts/build-app.sh release --install
```

*(For public releases shared across different Macs, set `GNOMETAB_CODESIGN_IDENTITY="Developer ID Application: ..."` when running `./Scripts/build-app.sh`.)*
