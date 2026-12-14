#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="GnomeTab"
BUILD_CONFIG="${1:-release}"
INSTALL_TO_APPLICATIONS="${2:-}"

cd "$ROOT_DIR"

echo "==> Building $APP_NAME ($BUILD_CONFIG)..."
swift build -c "$BUILD_CONFIG"

BIN_PATH="$(swift build -c "$BUILD_CONFIG" --show-bin-path)/$APP_NAME"
APP_BUNDLE="$ROOT_DIR/build/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

# Generate AppIcon.icns programmatically using Swift + iconutil
echo "==> Generating AppIcon.icns..."
ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import Foundation

let outDir = CommandLine.arguments[1]

func renderIcon(px: Int) -> Data? {
    let size = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let s = size / 512.0

    let bgRect = rect.insetBy(dx: 36 * s, dy: 36 * s)
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 96 * s, yRadius: 96 * s)
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.17, green: 0.23, blue: 0.35, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.15, alpha: 1.0)
    )
    gradient?.draw(in: bgPath, angle: -90)

    NSColor(white: 1.0, alpha: 0.14).setStroke()
    bgPath.lineWidth = max(1, 4 * s)
    bgPath.stroke()

    let topBarRect = NSRect(x: 82 * s, y: 298 * s, width: 348 * s, height: 110 * s)
    let topBar = NSBezierPath(roundedRect: topBarRect, xRadius: 26 * s, yRadius: 26 * s)
    NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 0.92).setFill()
    topBar.fill()
    NSColor(white: 1.0, alpha: 0.14).setStroke()
    topBar.lineWidth = max(1, 2.5 * s)
    topBar.stroke()

    let selTile = NSBezierPath(roundedRect: NSRect(x: 186 * s, y: 318 * s, width: 78 * s, height: 74 * s), xRadius: 14 * s, yRadius: 14 * s)
    NSColor(white: 1.0, alpha: 0.28).setFill()
    selTile.fill()

    let colors: [NSColor] = [
        NSColor(calibratedRed: 0.36, green: 0.43, blue: 0.54, alpha: 1.0),
        NSColor(calibratedRed: 0.96, green: 0.50, blue: 0.18, alpha: 1.0),
        NSColor(calibratedRed: 0.32, green: 0.64, blue: 0.96, alpha: 1.0),
        NSColor(calibratedRed: 0.44, green: 0.78, blue: 0.54, alpha: 1.0)
    ]
    for (idx, color) in colors.enumerated() {
        let x = (110 + CGFloat(idx) * 84) * s
        let iconPath = NSBezierPath(roundedRect: NSRect(x: x, y: 332 * s, width: 52 * s, height: 52 * s), xRadius: 12 * s, yRadius: 12 * s)
        color.setFill()
        iconPath.fill()
    }

    let tri = NSBezierPath()
    tri.move(to: NSPoint(x: 215 * s, y: 314 * s))
    tri.line(to: NSPoint(x: 235 * s, y: 314 * s))
    tri.line(to: NSPoint(x: 225 * s, y: 303 * s))
    tri.close()
    NSColor.white.setFill()
    tri.fill()

    let trayRect = NSRect(x: 82 * s, y: 102 * s, width: 312 * s, height: 174 * s)
    let tray = NSBezierPath(roundedRect: trayRect, xRadius: 26 * s, yRadius: 26 * s)
    NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 0.94).setFill()
    tray.fill()
    NSColor(white: 1.0, alpha: 0.14).setStroke()
    tray.lineWidth = max(1, 2.5 * s)
    tray.stroke()

    let t1 = NSBezierPath(roundedRect: NSRect(x: 108 * s, y: 140 * s, width: 122 * s, height: 102 * s), xRadius: 10 * s, yRadius: 10 * s)
    NSColor(calibratedRed: 0.92, green: 0.94, blue: 0.98, alpha: 0.95).setFill()
    t1.fill()

    let t1Header = NSBezierPath(roundedRect: NSRect(x: 108 * s, y: 218 * s, width: 122 * s, height: 24 * s), xRadius: 6 * s, yRadius: 6 * s)
    NSColor(calibratedRed: 0.25, green: 0.56, blue: 0.92, alpha: 1.0).setFill()
    t1Header.fill()

    let t2 = NSBezierPath(roundedRect: NSRect(x: 246 * s, y: 140 * s, width: 122 * s, height: 102 * s), xRadius: 10 * s, yRadius: 10 * s)
    NSColor(calibratedRed: 0.88, green: 0.93, blue: 0.90, alpha: 0.92).setFill()
    t2.fill()

    let t2Header = NSBezierPath(roundedRect: NSRect(x: 246 * s, y: 218 * s, width: 122 * s, height: 24 * s), xRadius: 6 * s, yRadius: 6 * s)
    NSColor(calibratedRed: 0.30, green: 0.72, blue: 0.44, alpha: 1.0).setFill()
    t2Header.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in specs {
    if let data = renderIcon(px: px) {
        try data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
    }
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$(dirname "$ICONSET_DIR")"

# Bundle AltGr WEur v1.6 keyboard layout (with Alt+S -> ß) and generated EU flag icon
echo "==> Bundling AltGr WEur v1.6 keyboard layout..."
KB_DIR="$RESOURCES_DIR/KeyboardLayouts"
mkdir -p "$KB_DIR"
cp "$ROOT_DIR/Resources/KeyboardLayouts/altgr-weur.keylayout" "$KB_DIR/altgr-weur-v1.6.keylayout"

EU_ICONSET_DIR="$(mktemp -d)/altgr-weur.iconset"
mkdir -p "$EU_ICONSET_DIR"

swift - "$EU_ICONSET_DIR" <<'SWIFT'
import AppKit
import Foundation

let outDir = CommandLine.arguments[1]

func renderEUFlag(px: Int) -> Data? {
    let size = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let flagW = size * 0.92
    let flagH = flagW * (2.0 / 3.0)
    let flagRect = NSRect(
        x: (size - flagW) / 2.0,
        y: (size - flagH) / 2.0,
        width: flagW,
        height: flagH
    )

    let corner = max(1.0, size * 0.05)
    let flagPath = NSBezierPath(roundedRect: flagRect, xRadius: corner, yRadius: corner)
    NSColor(calibratedRed: 0.0, green: 0.20, blue: 0.60, alpha: 1.0).setFill()
    flagPath.fill()

    // 12 golden 5-pointed stars arranged in a circle (official EU flag geometry)
    let cx = flagRect.midX
    let cy = flagRect.midY
    let ringRadius = flagH * (1.0 / 3.0)
    let outerStarR = flagH * (1.0 / 16.5)
    let innerStarR = outerStarR * 0.40

    NSColor(calibratedRed: 1.0, green: 0.80, blue: 0.0, alpha: 1.0).setFill()

    for i in 0..<12 {
        let angle = CGFloat(i) * (2.0 * .pi / 12.0) + (.pi / 2.0)
        let sx = cx + ringRadius * cos(angle)
        let sy = cy + ringRadius * sin(angle)

        let star = NSBezierPath()
        for p in 0..<10 {
            let r = (p % 2 == 0) ? outerStarR : innerStarR
            let theta = (.pi / 2.0) + CGFloat(p) * (.pi / 5.0)
            let pt = NSPoint(x: sx + r * cos(theta), y: sy + r * sin(theta))
            if p == 0 {
                star.move(to: pt)
            } else {
                star.line(to: pt)
            }
        }
        star.close()
        star.fill()
    }

    NSColor(white: 1.0, alpha: 0.16).setStroke()
    flagPath.lineWidth = max(0.75, size * 0.015)
    flagPath.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512)
]

for (name, px) in specs {
    if let data = renderEUFlag(px: px) {
        try data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
    }
}
SWIFT

iconutil -c icns "$EU_ICONSET_DIR" -o "$KB_DIR/altgr-weur-v1.6.icns"
rm -rf "$(dirname "$EU_ICONSET_DIR")"

# Code sign with a persistent certificate if available so macOS Accessibility & Screen Recording
# permissions survive app updates automatically (otherwise fall back to ad-hoc signing).
SIGN_IDENTITY="${GNOMETAB_CODESIGN_IDENTITY:-}"
if [[ -z "$SIGN_IDENTITY" ]]; then
    for candidate in "GnomeTab Code Signing" "Developer ID Application:" "Apple Development:"; do
        FOUND_LINE="$(security find-identity -v -p codesigning 2>/dev/null | grep "$candidate" | head -n 1 || true)"
        if [[ -n "$FOUND_LINE" ]]; then
            SIGN_IDENTITY="$(echo "$FOUND_LINE" | awk '{print $2}')"
            SIGN_LABEL="$(echo "$FOUND_LINE" | sed -E 's/.*"([^"]+)".*/\1/')"
            break
        fi
    done
fi

if [[ -n "$SIGN_IDENTITY" ]]; then
    CERT_HASH="$SIGN_IDENTITY"
    if [[ ! "$CERT_HASH" =~ ^[0-9A-Fa-f]{40}$ ]]; then
        CERT_HASH="$(security find-identity -v -p codesigning 2>/dev/null | grep "$SIGN_IDENTITY" | head -n 1 | awk '{print $2}' || true)"
    fi
    echo "==> Signing $APP_BUNDLE with persistent identity (${SIGN_LABEL:-$SIGN_IDENTITY})..."
    if [[ -n "$CERT_HASH" ]]; then
        codesign --force --deep --sign "$CERT_HASH" \
            --identifier "com.gnometab.app" \
            --requirements "=designated => identifier \"com.gnometab.app\" and certificate leaf = H\"$CERT_HASH\"" \
            "$APP_BUNDLE"
    else
        codesign --force --deep --sign "$SIGN_IDENTITY" --identifier "com.gnometab.app" "$APP_BUNDLE"
    fi
else
    echo "==> Signing $APP_BUNDLE (ad-hoc; run ./Scripts/setup-signing-cert.sh once to preserve TCC permissions across updates)..."
    codesign --force --deep --sign - --identifier "com.gnometab.app" "$APP_BUNDLE"
fi

echo "==> Built successfully: $APP_BUNDLE"

if [[ "$INSTALL_TO_APPLICATIONS" == "--install" ]]; then
    echo "==> Installing to /Applications/$APP_NAME.app..."
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"
    echo "==> Installed to /Applications/$APP_NAME.app"
fi
