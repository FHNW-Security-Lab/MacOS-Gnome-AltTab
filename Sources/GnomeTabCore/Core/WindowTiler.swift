import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Pure coordinate conversion and tiling rectangle geometry (tested independently of live windows).
public enum WindowTilingGeometry {
    /// Converts an AppKit screen rect (bottom-left primary origin, +Y up) into Accessibility/CG coordinates (top-left primary origin, +Y down).
    public static func appKitToAX(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryScreenHeight - (rect.origin.y + rect.size.height),
            width: rect.size.width,
            height: rect.size.height
        )
    }

    /// Converts an Accessibility/CG rect (top-left primary origin, +Y down) into AppKit screen coordinates (bottom-left primary origin, +Y up).
    public static func axToAppKit(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryScreenHeight - (rect.origin.y + rect.size.height),
            width: rect.size.width,
            height: rect.size.height
        )
    }

    /// Computes the exact target Accessibility frame for a tiling action within a display's usable visible frame.
    /// Produces seamless edge-to-edge tiles with zero 1px rounding gaps on odd screen widths.
    public static func targetRect(
        for action: WindowTileAction,
        in visibleAXRect: CGRect,
        gap: CGFloat = 0
    ) -> CGRect {
        let g = max(0, gap.rounded())
        let inset = visibleAXRect.insetBy(dx: g, dy: g)
        guard inset.width > 0, inset.height > 0 else { return visibleAXRect }

        switch action {
        case .maximize:
            return CGRect(
                x: inset.minX.rounded(),
                y: inset.minY.rounded(),
                width: inset.width.rounded(),
                height: inset.height.rounded()
            )

        case .leftHalf:
            let leftW = floor((inset.width - g) / 2.0)
            return CGRect(
                x: inset.minX.rounded(),
                y: inset.minY.rounded(),
                width: leftW,
                height: inset.height.rounded()
            )

        case .rightHalf:
            let leftW = floor((inset.width - g) / 2.0)
            let rightX = inset.minX.rounded() + leftW + g
            let rightW = inset.maxX.rounded() - rightX
            return CGRect(
                x: rightX,
                y: inset.minY.rounded(),
                width: rightW,
                height: inset.height.rounded()
            )

        case .leftThird:
            let thirdW = floor((inset.width - g * 2.0) / 3.0)
            return CGRect(
                x: inset.minX.rounded(),
                y: inset.minY.rounded(),
                width: thirdW,
                height: inset.height.rounded()
            )

        case .middleThird:
            let thirdW = floor((inset.width - g * 2.0) / 3.0)
            let midX = inset.minX.rounded() + thirdW + g
            return CGRect(
                x: midX,
                y: inset.minY.rounded(),
                width: thirdW,
                height: inset.height.rounded()
            )

        case .rightThird:
            let thirdW = floor((inset.width - g * 2.0) / 3.0)
            let rightX = inset.minX.rounded() + (thirdW + g) * 2.0
            let rightW = inset.maxX.rounded() - rightX
            return CGRect(
                x: rightX,
                y: inset.minY.rounded(),
                width: rightW,
                height: inset.height.rounded()
            )

        case .restore:
            return fallbackRestoredRect(in: visibleAXRect)
        }
    }

    /// Clean centered floating size used when restoring a window that was already maximized before GnomeTab tracked it.
    public static func fallbackRestoredRect(in visibleAXRect: CGRect) -> CGRect {
        let targetW = (visibleAXRect.width * 0.72).rounded()
        let targetH = (visibleAXRect.height * 0.78).rounded()
        let targetX = (visibleAXRect.minX + (visibleAXRect.width - targetW) / 2.0).rounded()
        let targetY = (visibleAXRect.minY + (visibleAXRect.height - targetH) / 2.0).rounded()
        return CGRect(x: targetX, y: targetY, width: targetW, height: targetH)
    }

    /// Checks whether two frames match within a small tolerance (accounting for Terminal/editor character-cell snapping).
    public static func framesApproximatelyMatch(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 24) -> Bool {
        abs(a.origin.x - b.origin.x) <= tolerance &&
        abs(a.origin.y - b.origin.y) <= tolerance &&
        abs(a.size.width - b.size.width) <= tolerance &&
        abs(a.size.height - b.size.height) <= tolerance
    }
}

/// Tracks each window's pre-tiled frame so Super+Down restores its original size and position accurately.
public final class WindowFrameHistory {
    private struct Record {
        var originalFrame: CGRect
        var lastTiledFrame: CGRect
    }

    private var records: [CGWindowID: Record] = [:]

    public init() {}

    /// Records the window's pre-tiled frame before snapping it to `targetFrame`.
    /// Preserves the original un-tiled frame when transitioning directly between tiled states (e.g. Left Half -> Maximize).
    public func willTile(windowID: CGWindowID, currentFrame: CGRect, to targetFrame: CGRect) {
        guard windowID != 0 else { return }

        if var existing = records[windowID] {
            // If the user manually dragged or resized the window away from our last tile, capture their new normal frame.
            if !WindowTilingGeometry.framesApproximatelyMatch(currentFrame, existing.lastTiledFrame) {
                existing.originalFrame = currentFrame
            }
            existing.lastTiledFrame = targetFrame
            records[windowID] = existing
        } else {
            records[windowID] = Record(originalFrame: currentFrame, lastTiledFrame: targetFrame)
        }
    }

    /// Computes the frame to restore on Super+Down, clearing the tiled state for this window.
    public func consumeRestoreFrame(
        for windowID: CGWindowID,
        currentFrame: CGRect,
        visibleAXRect: CGRect
    ) -> CGRect? {
        if windowID != 0, let existing = records.removeValue(forKey: windowID) {
            // Only return saved original frame if it meaningfully differs from the current frame.
            if !WindowTilingGeometry.framesApproximatelyMatch(existing.originalFrame, currentFrame, tolerance: 8) {
                return existing.originalFrame
            }
        }

        // Fallback: if the window currently looks maximized/tiled (e.g. launched maximized), unmaximize to a clean centered frame.
        let fillsWidth = currentFrame.width >= visibleAXRect.width * 0.92
        let fillsHeight = currentFrame.height >= visibleAXRect.height * 0.92
        let isHalfOrThirdHeight = currentFrame.height >= visibleAXRect.height * 0.92
        if (fillsWidth && fillsHeight) || isHalfOrThirdHeight {
            return WindowTilingGeometry.fallbackRestoredRect(in: visibleAXRect)
        }

        return nil
    }

    /// Updates the stored `lastTiledFrame` to the actual clamped frame reported by the window after resizing.
    public func updateActualTiledFrame(windowID: CGWindowID, actualFrame: CGRect) {
        guard windowID != 0, var existing = records[windowID] else { return }
        existing.lastTiledFrame = actualFrame
        records[windowID] = existing
    }
}

/// Applies GNOME-style window tiling and maximizing (visible-screen fill, never macOS native Full Screen Spaces).
public final class WindowTiler {
    public let history = WindowFrameHistory()

    public init() {}

    /// Tiles, maximizes, or restores the currently focused window of the frontmost application.
    @discardableResult
    public func perform(_ action: WindowTileAction, gap: CGFloat = 0) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return false
        }

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.4)

        guard let winElement = focusedWindowElement(for: appElement) else {
            return false
        }
        AXUIElementSetMessagingTimeout(winElement, 0.4)

        // If the window is currently in macOS native Full Screen mode, exit native Full Screen cleanly first.
        let isNativeFullscreen = AccessibilityBridge.boolAttribute("AXFullScreen", from: winElement) ?? false
        if isNativeFullscreen {
            AXUIElementSetAttributeValue(winElement, "AXFullScreen" as CFString, kCFBooleanFalse)
            if action == .restore {
                return true
            }
        }

        guard let currentPos = AccessibilityBridge.pointAttribute(kAXPositionAttribute as String, from: winElement),
              let currentSize = AccessibilityBridge.sizeAttribute(kAXSizeAttribute as String, from: winElement),
              currentSize.width > 10, currentSize.height > 10 else {
            return false
        }

        let currentFrame = CGRect(origin: currentPos, size: currentSize)
        let windowID = AccessibilityBridge.windowID(for: winElement)

        guard let primaryScreen = primaryDisplay(),
              let targetScreen = screenContaining(axFrame: currentFrame, primaryScreenHeight: primaryScreen.frame.height) else {
            return false
        }

        let primaryHeight = primaryScreen.frame.height
        let visibleAXRect = WindowTilingGeometry.appKitToAX(targetScreen.visibleFrame, primaryScreenHeight: primaryHeight)

        let targetFrame: CGRect
        if action == .restore {
            guard let restored = history.consumeRestoreFrame(
                for: windowID,
                currentFrame: currentFrame,
                visibleAXRect: visibleAXRect
            ) else {
                return false
            }
            targetFrame = clampedInside(restored, visibleAXRect: visibleAXRect)
        } else {
            targetFrame = WindowTilingGeometry.targetRect(for: action, in: visibleAXRect, gap: gap)
            history.willTile(windowID: windowID, currentFrame: currentFrame, to: targetFrame)
        }

        let appliedFrame = applyFrame(targetFrame, to: winElement, appElement: appElement, visibleAXRect: visibleAXRect)

        if action != .restore, let actual = appliedFrame {
            history.updateActualTiledFrame(windowID: windowID, actualFrame: actual)
        }

        return true
    }

    private func focusedWindowElement(for appElement: AXUIElement) -> AXUIElement? {
        let raw = AccessibilityBridge.copyAttribute(kAXFocusedWindowAttribute as String, from: appElement)
            ?? AccessibilityBridge.copyAttribute(kAXMainWindowAttribute as String, from: appElement)
        guard let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    private func primaryDisplay() -> NSScreen? {
        NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.screens.first
    }

    private func screenContaining(axFrame: CGRect, primaryScreenHeight: CGFloat) -> NSScreen? {
        let appKitFrame = WindowTilingGeometry.axToAppKit(axFrame, primaryScreenHeight: primaryScreenHeight)

        var bestScreen: NSScreen?
        var bestArea: CGFloat = 0

        for screen in NSScreen.screens {
            let overlap = screen.frame.intersection(appKitFrame)
            if !overlap.isNull {
                let area = overlap.width * overlap.height
                if area > bestArea {
                    bestArea = area
                    bestScreen = screen
                }
            }
        }

        if let bestScreen {
            return bestScreen
        }

        let center = CGPoint(x: appKitFrame.midX, y: appKitFrame.midY)
        if let containingCenter = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
            return containingCenter
        }

        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func clampedInside(_ frame: CGRect, visibleAXRect: CGRect) -> CGRect {
        let w = min(frame.width, visibleAXRect.width)
        let h = min(frame.height, visibleAXRect.height)
        let maxX = max(visibleAXRect.minX, visibleAXRect.maxX - w)
        let maxY = max(visibleAXRect.minY, visibleAXRect.maxY - h)
        let x = min(max(frame.origin.x, visibleAXRect.minX), maxX)
        let y = min(max(frame.origin.y, visibleAXRect.minY), maxY)
        return CGRect(x: x.rounded(), y: y.rounded(), width: w.rounded(), height: h.rounded())
    }

    /// Sets window position and size robustly, working around Chromium/Electron AXEnhancedUserInterface lag
    /// and apps with minimum width constraints.
    private func applyFrame(
        _ frame: CGRect,
        to winElement: AXUIElement,
        appElement: AXUIElement,
        visibleAXRect: CGRect
    ) -> CGRect? {
        let enhancedUIAttr = "AXEnhancedUserInterface"
        let hadEnhancedUI = AccessibilityBridge.boolAttribute(enhancedUIAttr, from: appElement) ?? false
        if hadEnhancedUI {
            AXUIElementSetAttributeValue(appElement, enhancedUIAttr as CFString, kCFBooleanFalse)
        }
        defer {
            if hadEnhancedUI {
                AXUIElementSetAttributeValue(appElement, enhancedUIAttr as CFString, kCFBooleanTrue)
            }
        }

        var size = frame.size
        var origin = frame.origin

        // 3-pass size -> position -> size avoids macOS clamping when shrinking or moving across monitors.
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(winElement, kAXSizeAttribute as CFString, sizeVal)
        }
        if let posVal = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(winElement, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(winElement, kAXSizeAttribute as CFString, sizeVal)
        }

        // If the app enforced a minimum width/height larger than the requested tile (e.g. Right Third),
        // pull its origin slightly inward so it never overflows off the right or bottom edge of the screen.
        guard let actualPos = AccessibilityBridge.pointAttribute(kAXPositionAttribute as String, from: winElement),
              let actualSize = AccessibilityBridge.sizeAttribute(kAXSizeAttribute as String, from: winElement) else {
            return frame
        }

        var adjustedPos = actualPos
        var needsClamp = false

        if actualPos.x + actualSize.width > visibleAXRect.maxX + 1 {
            adjustedPos.x = max(visibleAXRect.minX, visibleAXRect.maxX - actualSize.width)
            needsClamp = true
        }
        if actualPos.y + actualSize.height > visibleAXRect.maxY + 1 {
            adjustedPos.y = max(visibleAXRect.minY, visibleAXRect.maxY - actualSize.height)
            needsClamp = true
        }

        if needsClamp, let clampedVal = AXValueCreate(.cgPoint, &adjustedPos) {
            AXUIElementSetAttributeValue(winElement, kAXPositionAttribute as CFString, clampedVal)
            return CGRect(origin: adjustedPos, size: actualSize)
        }

        return CGRect(origin: actualPos, size: actualSize)
    }
}
