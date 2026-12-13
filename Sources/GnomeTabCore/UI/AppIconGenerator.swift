import AppKit
import Foundation

/// Generates crisp vector-rendered menu bar and application icons programmatically.
public enum AppIconGenerator {
    /// Template icon for the macOS menu bar showing two stacked GNOME switcher panels.
    public static func menuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Top app bar pill
            let topBar = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 10.2, width: 15, height: 6.0), xRadius: 2.0, yRadius: 2.0)
            topBar.lineWidth = 1.4
            topBar.stroke()

            // Selected app dot inside top bar
            let activeApp = NSBezierPath(roundedRect: NSRect(x: 3.4, y: 11.7, width: 3.2, height: 3.0), xRadius: 0.8, yRadius: 0.8)
            activeApp.fill()

            // Other app dots
            let app2 = NSBezierPath(roundedRect: NSRect(x: 7.7, y: 12.1, width: 2.3, height: 2.2), xRadius: 0.6, yRadius: 0.6)
            app2.fill()
            let app3 = NSBezierPath(roundedRect: NSRect(x: 11.3, y: 12.1, width: 2.3, height: 2.2), xRadius: 0.6, yRadius: 0.6)
            app3.fill()

            // Bottom preview tray
            let bottomTray = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 2.0, width: 11.4, height: 6.2), xRadius: 1.8, yRadius: 1.8)
            bottomTray.lineWidth = 1.35
            bottomTray.stroke()

            // Two mini window thumbnails inside bottom tray
            let thumb1 = NSBezierPath(roundedRect: NSRect(x: 3.2, y: 3.7, width: 3.5, height: 2.8), xRadius: 0.6, yRadius: 0.6)
            thumb1.fill()
            let thumb2 = NSBezierPath(roundedRect: NSRect(x: 7.6, y: 3.7, width: 3.5, height: 2.8), xRadius: 0.6, yRadius: 0.6)
            thumb2.fill()

            return true
        }
        image.isTemplate = true
        return image
    }

    /// Renders a high-resolution app icon suitable for bundling into AppIcon.icns.
    public static func appBundleIcon(size: CGFloat = 512) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let s = size / 512.0

            // macOS squircle-like rounded background gradient
            let bgRect = rect.insetBy(dx: 36 * s, dy: 36 * s)
            let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 96 * s, yRadius: 96 * s)
            let gradient = NSGradient(
                starting: NSColor(calibratedRed: 0.16, green: 0.22, blue: 0.34, alpha: 1.0),
                ending: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.15, alpha: 1.0)
            )
            gradient?.draw(in: bgPath, angle: -90)

            NSColor(white: 1.0, alpha: 0.14).setStroke()
            bgPath.lineWidth = 4 * s
            bgPath.stroke()

            // Top GNOME app strip
            let topBarRect = NSRect(x: 82 * s, y: 298 * s, width: 348 * s, height: 110 * s)
            let topBar = NSBezierPath(roundedRect: topBarRect, xRadius: 26 * s, yRadius: 26 * s)
            NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 0.92).setFill()
            topBar.fill()
            NSColor(white: 1.0, alpha: 0.14).setStroke()
            topBar.lineWidth = 2.5 * s
            topBar.stroke()

            // Highlighted app tile (2nd position)
            let selTile = NSBezierPath(roundedRect: NSRect(x: 186 * s, y: 318 * s, width: 78 * s, height: 74 * s), xRadius: 14 * s, yRadius: 14 * s)
            NSColor(white: 1.0, alpha: 0.28).setFill()
            selTile.fill()

            // App icons in strip
            let colors: [NSColor] = [
                NSColor(calibratedRed: 0.35, green: 0.42, blue: 0.52, alpha: 1.0),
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

            // White downward triangle under highlighted tile
            let tri = NSBezierPath()
            tri.move(to: NSPoint(x: 215 * s, y: 314 * s))
            tri.line(to: NSPoint(x: 235 * s, y: 314 * s))
            tri.line(to: NSPoint(x: 225 * s, y: 303 * s))
            tri.close()
            NSColor.white.setFill()
            tri.fill()

            // Bottom window preview tray
            let trayRect = NSRect(x: 82 * s, y: 102 * s, width: 312 * s, height: 174 * s)
            let tray = NSBezierPath(roundedRect: trayRect, xRadius: 26 * s, yRadius: 26 * s)
            NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 0.94).setFill()
            tray.fill()
            NSColor(white: 1.0, alpha: 0.14).setStroke()
            tray.lineWidth = 2.5 * s
            tray.stroke()

            // Two window thumbnails inside tray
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

            return true
        }
        return image
    }
}
