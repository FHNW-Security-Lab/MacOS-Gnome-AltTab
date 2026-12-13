import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// Standard ApplicationServices/HIServices symbol mapping an AXUIElement window to its exact CGWindowID.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ outWindowID: UnsafeMutablePointer<CGWindowID>) -> AXError

public struct AXWindowSnapshot {
    public let element: AXUIElement
    public let windowID: CGWindowID
    public let title: String
    public let role: String
    public let subrole: String
    public let bounds: CGRect
    public let isMinimized: Bool
    public let isFullscreen: Bool
}

public enum AccessibilityBridge {
    /// Returns the exact CGWindowID for an AXUIElement, or 0 if unavailable.
    public static func windowID(for element: AXUIElement) -> CGWindowID {
        var wid: CGWindowID = 0
        let err = _AXUIElementGetWindow(element, &wid)
        return err == .success ? wid : 0
    }

    /// Reads an attribute value from an AXUIElement safely.
    public static func copyAttribute(_ attribute: String, from element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success else { return nil }
        return value
    }

    public static func stringAttribute(_ attribute: String, from element: AXUIElement) -> String? {
        copyAttribute(attribute, from: element) as? String
    }

    public static func boolAttribute(_ attribute: String, from element: AXUIElement) -> Bool? {
        if let num = copyAttribute(attribute, from: element) as? NSNumber {
            return num.boolValue
        }
        return nil
    }

    public static func pointAttribute(_ attribute: String, from element: AXUIElement) -> CGPoint? {
        guard let raw = copyAttribute(attribute, from: element),
              CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        let axValue = raw as! AXValue
        var pt = CGPoint.zero
        return AXValueGetValue(axValue, .cgPoint, &pt) ? pt : nil
    }

    public static func sizeAttribute(_ attribute: String, from element: AXUIElement) -> CGSize? {
        guard let raw = copyAttribute(attribute, from: element),
              CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        let axValue = raw as! AXValue
        var sz = CGSize.zero
        return AXValueGetValue(axValue, .cgSize, &sz) ? sz : nil
    }

    /// Returns the currently focused window's CGWindowID for a process, if accessible.
    public static func focusedWindowID(for pid: pid_t) -> CGWindowID? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        guard let raw = copyAttribute(kAXFocusedWindowAttribute as String, from: appElement) ??
                        copyAttribute(kAXMainWindowAttribute as String, from: appElement),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else {
            return nil
        }
        let winElement = raw as! AXUIElement
        let wid = windowID(for: winElement)
        return wid != 0 ? wid : nil
    }

    /// Enumerates real user-facing windows for a running application via a single batched Accessibility query per window.
    public static func windows(for pid: pid_t) -> [AXWindowSnapshot] {
        let appElement = AXUIElementCreateApplication(pid)
        // Guard against hung/unresponsive apps blocking background refreshes.
        AXUIElementSetMessagingTimeout(appElement, 0.15)

        guard let rawWindows = copyAttribute(kAXWindowsAttribute as String, from: appElement) as? [AXUIElement] else {
            return []
        }

        let requestedAttrs: [CFString] = [
            kAXRoleAttribute as CFString,
            kAXSubroleAttribute as CFString,
            kAXTitleAttribute as CFString,
            kAXPositionAttribute as CFString,
            kAXSizeAttribute as CFString,
            kAXMinimizedAttribute as CFString,
            "AXFullScreen" as CFString
        ]
        let attrsArray = requestedAttrs as CFArray

        var results: [AXWindowSnapshot] = []
        results.reserveCapacity(rawWindows.count)

        for win in rawWindows {
            AXUIElementSetMessagingTimeout(win, 0.10)

            var rawValues: CFArray?
            let err = AXUIElementCopyMultipleAttributeValues(win, attrsArray, [], &rawValues)

            let role: String
            let subrole: String
            let title: String
            let pos: CGPoint
            let size: CGSize
            let isMinimized: Bool
            let isFullscreen: Bool

            if err == .success, let arr = rawValues as? [AnyObject], arr.count == 7 {
                role = (arr[0] as? String) ?? ""
                subrole = (arr[1] as? String) ?? ""
                title = (arr[2] as? String) ?? ""
                pos = extractPoint(from: arr[3]) ?? .zero
                size = extractSize(from: arr[4]) ?? .zero
                isMinimized = (arr[5] as? NSNumber)?.boolValue ?? false
                isFullscreen = (arr[6] as? NSNumber)?.boolValue ?? false
            } else {
                // Fallback if a process does not implement CopyMultipleAttributeValues cleanly.
                role = stringAttribute(kAXRoleAttribute as String, from: win) ?? ""
                subrole = stringAttribute(kAXSubroleAttribute as String, from: win) ?? ""
                title = stringAttribute(kAXTitleAttribute as String, from: win) ?? ""
                pos = pointAttribute(kAXPositionAttribute as String, from: win) ?? .zero
                size = sizeAttribute(kAXSizeAttribute as String, from: win) ?? .zero
                isMinimized = boolAttribute(kAXMinimizedAttribute as String, from: win) ?? false
                isFullscreen = boolAttribute("AXFullScreen", from: win) ?? false
            }

            if !role.isEmpty && role != (kAXWindowRole as String) {
                continue
            }

            let bounds = CGRect(origin: pos, size: size)

            // Filter out invisible 1x1 helper windows, tooltips, floating HUD palettes, and system popovers.
            if !isMinimized && (size.width < 100 || size.height < 60) {
                continue
            }

            let acceptedSubrole: Bool
            switch subrole {
            case kAXStandardWindowSubrole:
                acceptedSubrole = true
            case "":
                // Untitled windows without AXStandardWindow subrole are typically hidden helper containers.
                acceptedSubrole = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case kAXDialogSubrole:
                // Allow real dialog windows (like Settings/Preferences) while rejecting tiny popovers.
                acceptedSubrole = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                                  size.width >= 180 && size.height >= 120
            default:
                acceptedSubrole = false
            }

            guard acceptedSubrole else { continue }

            let wid = windowID(for: win)
            results.append(AXWindowSnapshot(
                element: win,
                windowID: wid,
                title: title,
                role: role,
                subrole: subrole,
                bounds: bounds,
                isMinimized: isMinimized,
                isFullscreen: isFullscreen
            ))
        }

        return results
    }

    private static func extractPoint(from obj: AnyObject) -> CGPoint? {
        guard CFGetTypeID(obj) == AXValueGetTypeID() else { return nil }
        let axValue = obj as! AXValue
        var pt = CGPoint.zero
        return AXValueGetValue(axValue, .cgPoint, &pt) ? pt : nil
    }

    private static func extractSize(from obj: AnyObject) -> CGSize? {
        guard CFGetTypeID(obj) == AXValueGetTypeID() else { return nil }
        let axValue = obj as! AXValue
        var sz = CGSize.zero
        return AXValueGetValue(axValue, .cgSize, &sz) ? sz : nil
    }

    /// Activates an application and brings a specific window (if provided) to the front, un-minimizing as needed.
    public static func activate(app: AppGroup, window: WindowItem?) {
        guard let runningApp = NSRunningApplication(processIdentifier: app.pid) else { return }

        if runningApp.isHidden {
            runningApp.unhide()
        }

        let appElement = AXUIElementCreateApplication(app.pid)
        AXUIElementSetMessagingTimeout(appElement, 0.4)

        var targetElement = window?.axElement

        // If the window came from CGWindowList (e.g. another Space), try resolving its live AXUIElement.
        if targetElement == nil, let wid = window?.windowID, wid != 0 {
            targetElement = windows(for: app.pid).first(where: { $0.windowID == wid })?.element
        }

        let wasMinimized = window?.isMinimized ?? false

        if let element = targetElement {
            if wasMinimized {
                AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }

        // Bring application frontmost reliably from an accessory process.
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        runningApp.activate()

        // Re-raise the specific window briefly after activation so it stays above sibling windows of the same app
        // (and settles cleanly after macOS un-minimize transitions).
        if let element = targetElement {
            let delay: TimeInterval = wasMinimized ? 0.08 : 0.02
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            }
        }
    }

    /// Closes a window via its AXCloseButton if available. Returns true if the close action succeeded.
    @discardableResult
    public static func close(window: WindowItem) -> Bool {
        let element = window.axElement ?? windows(for: window.pid).first(where: { $0.windowID == window.windowID })?.element
        guard let win = element else { return false }

        if let rawButton = copyAttribute(kAXCloseButtonAttribute as String, from: win),
           CFGetTypeID(rawButton) == AXUIElementGetTypeID() {
            let closeButton = rawButton as! AXUIElement
            return AXUIElementPerformAction(closeButton, kAXPressAction as CFString) == .success
        }
        return false
    }

    /// Toggles minimized state of a window via Accessibility.
    @discardableResult
    public static func toggleMinimize(window: WindowItem) -> Bool {
        let element = window.axElement ?? windows(for: window.pid).first(where: { $0.windowID == window.windowID })?.element
        guard let win = element else { return false }

        let nextValue: CFBoolean = window.isMinimized ? kCFBooleanFalse : kCFBooleanTrue
        return AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, nextValue) == .success
    }
}
