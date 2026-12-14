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
  - Separate opt-in toggles (OFF by default, independent of keyboard layout) powered by macOS's native per-device HID `UserKeyMapping` (`hidutil`) with automatic USB/Bluetooth hot-plug, wake, unlock, and background drift self-healing:
    - **External Keyboards (All Current & Future USB & Bluetooth)**: `Left Ctrl → ⌘ Command` (Copy/Paste/Cut `Ctrl+C/V/X/A/Z`), `Super (Win) → ⌃ Control` (Terminal `^C`), `Left Alt → ⌥ Option/Alt` (Alt+Tab & Tiling). Watches IORegistry `IOHIDEventService` arrival + `IOHIDManager` hot-plug events so every newly connected USB or Bluetooth keyboard is remapped automatically.
    - **Built-in MacBook Keyboard**: Choose either **`Fn` (corner)** or **`Control (⌃)`** as your Copy/Paste (`⌘`) key, with `Option → ⌃ Control` and `Command (beside Space) → ⌥ Alt`.
    - **macOS System Settings Auto-Compensation**: Reads both live IORegistry `HIDKeyboardModifierMappingPairs` and persisted `CFPreferences` (`com.apple.keyboard.modifiermapping.<VendorID>-<ProductID>-0`) per keyboard, computing `UserKeyMapping = desired ∘ system⁻¹` so existing macOS Modifier Key swaps never double-swap or invert keys during hot-plug or wake.
- **Bundled AltGr WEur v1.6 Keyboard Layout (`Settings → Layout`)**:
  - Separate opt-in layout (OFF by default) bundling **AltGr WEur v1.6** (with **`⌥+S → ß`** and **`⇧⌥+S → ẞ`** in addition to `⌥+8 → ß`) + EU flag icon inside `GnomeTab.app`.
  - One-click **Install & Set Default** / **Make Sole Default Layout** installs to `~/Library/Keyboard Layouts` (no admin password needed), promotes it to macOS's `#1` default layout in `com.apple.HIToolbox`, and activates immediately.
  - Optional **Keep AltGr WEur v1.6 active across all app switches** and **Reserve Right Option (AltGr) for typing symbols (`¡ ² ³ |`)** toggles.
- **Instant & Lightweight**: Caches thumbnails on window focus changes (so minimized and other-Space windows keep crisp previews) and refreshes live screenshots asynchronously without blocking the overlay.

## Download (Prebuilt Release)

Download the latest release from [GitHub Releases](https://github.com/FHNW-Security-Lab/MacOS-Gnome-AltTab/releases):

1. Download `GnomeTab-v1.4.6-macos-arm64.dmg` (or `GnomeTab-v1.4.6-macos-arm64.zip`).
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

#### Why permissions reset on prebuilt GitHub Releases
Prebuilt GitHub Releases are **ad-hoc signed** (`codesign --sign -`) because they are not signed with a paid Apple Developer ID certificate. For ad-hoc apps, macOS TCC binds Accessibility and Screen Recording permissions to the exact **SHA-256 binary hash (CDHash)**. Whenever a new release changes even a single byte, macOS treats it as a different app and revokes both permissions.

You can check whether your currently running `GnomeTab.app` will survive updates right inside **Settings → Permissions → Update Persistence (Code Signing)**:
- **Ad-Hoc Signed (Permissions Reset on Update)** — permissions must be re-granted after each update.
- **Signed with `<Certificate Name>`** — macOS matches `identifier "com.gnometab.app"` + the certificate fingerprint instead of the binary hash, so permissions persist automatically across updates.

#### Keeping permissions automatically on your Mac (one-time free setup)
Create and trust a personal `"GnomeTab Code Signing"` certificate in your login Keychain once:

```bash
# 1. Run once — creates & trusts "GnomeTab Code Signing" in your login Keychain
#    (uses macOS /usr/bin/openssl LibreSSL for full Keychain compatibility; macOS prompts once for your password)
./Scripts/setup-signing-cert.sh

# 2. Build, sign with your persistent certificate, and install into /Applications/GnomeTab.app
./Scripts/build-app.sh release --install

# 3. Relaunch GnomeTab
pkill -x GnomeTab 2>/dev/null || true
open /Applications/GnomeTab.app
```

**What to expect after running this once:**
1. The **first** time you switch from an ad-hoc build to your newly signed build, re-grant Accessibility & Screen Recording once (if they appear enabled but inactive in System Settings, toggle them off and back on, or remove `GnomeTab` with `−` and add it again).
2. Confirm in **Settings → Permissions** that **Update Persistence (Code Signing)** shows green: **`Signed with GnomeTab Code Signing`**.
3. Every future `./Scripts/build-app.sh release --install` automatically detects `"GnomeTab Code Signing"` in your login Keychain and signs with a stable designated requirement — your Accessibility and Screen Recording permissions will survive all subsequent updates without touching System Settings.

#### Public multi-Mac releases
For releases distributed across different Macs without requiring each user to trust a local certificate, sign with an official Apple Developer ID certificate:

```bash
GNOMETAB_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./Scripts/build-app.sh release
```
