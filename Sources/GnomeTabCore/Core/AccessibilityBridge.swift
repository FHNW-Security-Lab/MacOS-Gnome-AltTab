import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation

// Standard ApplicationServices/HIServices symbol mapping an AXUIElement window to its exact CGWindowID.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ outWindowID: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Dynamic bridge to macOS SkyLight / HIServices single-window activation APIs.
/// Unlike `NSRunningApplication.activate()` or `AXFrontmost = true` (which raise ALL windows of an app),
/// `_SLPSSetFrontProcessWithOptions` with `kCPSUserGenerated` (0x200) + `SLPSPostEventRecordTo` raises
/// and focuses ONLY the specific `CGWindowID`, leaving sibling windows of the same app at their current Z-order.
public enum SkyLightWindowFocus {
    private typealias GetProcessForPIDFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFrontProcessWithOptionsFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UInt32) -> OSStatus
    private typealias SLPSSetFrontProcessWithOptionsFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias SLPSPostEventRecordToFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError

    /// `kCPSUserGenerated` (0x200): focuses only the specified `wid` without raising sibling windows.
    public static let modeUserGenerated: UInt32 = 0x200
    /// `kSetFrontProcessFrontWindowOnly` (0x01): HIServices fallback flag to raise only the front window.
    private static let frontWindowOnlyOption: UInt32 = 0x01

    private static let skyLightHandle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        RTLD_LAZY
    )
    private static let hiServicesHandle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices",
        RTLD_LAZY
    )

    private static let getProcessForPID: GetProcessForPIDFn? = hiServicesHandle
        .flatMap { dlsym($0, "GetProcessForPID") }
        .map { unsafeBitCast($0, to: GetProcessForPIDFn.self) }

    private static let setFrontProcessWithOptions: SetFrontProcessWithOptionsFn? = hiServicesHandle
        .flatMap { dlsym($0, "SetFrontProcessWithOptions") }
        .map { unsafeBitCast($0, to: SetFrontProcessWithOptionsFn.self) }

    private static let slpsSetFrontProcessWithOptions: SLPSSetFrontProcessWithOptionsFn? = skyLightHandle
        .flatMap { dlsym($0, "_SLPSSetFrontProcessWithOptions") }
        .map { unsafeBitCast($0, to: SLPSSetFrontProcessWithOptionsFn.self) }

    private static let slpsPostEventRecordTo: SLPSPostEventRecordToFn? = skyLightHandle
        .flatMap { dlsym($0, "SLPSPostEventRecordTo") }
        .map { unsafeBitCast($0, to: SLPSPostEventRecordToFn.self) }

    public static var isAvailable: Bool {
        getProcessForPID != nil && slpsSetFrontProcessWithOptions != nil && slpsPostEventRecordTo != nil
    }

    /// Builds the 248-byte (`0xf8`) SkyLight focus event record used by `SLPSPostEventRecordTo` to make
    /// a specific window the key window inside Chromium/Brave/Electron/AppKit apps without raising sibling windows.
    public static func buildKeyWindowEventRecord(windowID: CGWindowID, eventKind: UInt8) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x08] = eventKind
        for i in 0x20..<0x30 {
            bytes[i] = 0xff
        }
        bytes[0x3a] = 0x10
        var wid = windowID
        withUnsafeBytes(of: &wid) { raw in
            for (offset, byte) in raw.enumerated() {
                bytes[0x3c + offset] = byte
            }
        }
        return bytes
    }

    /// Focuses and raises ONLY the specified `windowID` of `pid`, keeping all other windows of `pid`
    /// at their existing Z-order behind other applications. Returns `true` if SkyLight succeeded.
    @discardableResult
    public static func focusSingleWindow(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard windowID != 0,
              let getPSN = getProcessForPID,
              let setFront = slpsSetFrontProcessWithOptions,
              let postRecord = slpsPostEventRecordTo else {
            return false
        }

        var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: 0)
        guard getPSN(pid, &psn) == noErr else { return false }

        let frontErr = setFront(&psn, windowID, modeUserGenerated)
        guard frontErr == .success else { return false }

        var downRecord = buildKeyWindowEventRecord(windowID: windowID, eventKind: 0x01)
        _ = downRecord.withUnsafeMutableBufferPointer { buf in
            postRecord(&psn, buf.baseAddress!)
        }

        var upRecord = buildKeyWindowEventRecord(windowID: windowID, eventKind: 0x02)
        _ = upRecord.withUnsafeMutableBufferPointer { buf in
            postRecord(&psn, buf.baseAddress!)
        }

        return true
    }

    /// HIServices fallback that activates only the frontmost window of `pid` (never all windows).
    @discardableResult
    public static func focusFrontWindowOnlyFallback(pid: pid_t) -> Bool {
        guard let getPSN = getProcessForPID,
              let setFront = setFrontProcessWithOptions else {
            return false
        }
        var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: 0)
        guard getPSN(pid, &psn) == noErr else { return false }
        return setFront(&psn, frontWindowOnlyOption) == noErr
    }
}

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

    /// Activates ONLY the selected window (if provided), keeping sibling windows of the same app
    /// at their current Z-order behind other apps. Falls back to standard app activation only when
    /// the app has no open windows to focus.
    public static func activate(app: AppGroup, window: WindowItem?) {
        guard let runningApp = NSRunningApplication(processIdentifier: app.pid) else { return }

        if runningApp.isHidden {
            runningApp.unhide()
        }

        var targetElement = window?.axElement

        // If the window came from CGWindowList (e.g. instant discovery or another Space), try resolving its live AXUIElement.
        if targetElement == nil, let wid = window?.windowID, wid != 0 {
            targetElement = windows(for: app.pid).first(where: { $0.windowID == wid })?.element
        }

        let resolvedWID: CGWindowID = {
            if let wid = window?.windowID, wid != 0 { return wid }
            if let element = targetElement { return windowID(for: element) }
            return 0
        }()

        let wasMinimized = window?.isMinimized ?? false

        if let element = targetElement, wasMinimized {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }

        // Fast path: raise and focus ONLY this single window via SkyLight (never pulling sibling windows forward).
        if resolvedWID != 0, SkyLightWindowFocus.focusSingleWindow(pid: app.pid, windowID: resolvedWID) {
            if let element = targetElement {
                AXUIElementSetMessagingTimeout(element, 0.25)
                AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            }

            if wasMinimized {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    _ = SkyLightWindowFocus.focusSingleWindow(pid: app.pid, windowID: resolvedWID)
                    if let element = targetElement {
                        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
                    }
                }
            }
            return
        }

        // Secondary single-window fallback if SkyLight is unavailable or window has no CGWindowID.
        if let element = targetElement {
            AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            if !SkyLightWindowFocus.focusFrontWindowOnlyFallback(pid: app.pid) {
                runningApp.activate()
            }
            return
        }

        // Windowless app (e.g. menu bar only): activate the application normally.
        let appElement = AXUIElementCreateApplication(app.pid)
        AXUIElementSetMessagingTimeout(appElement, 0.4)
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        runningApp.activate()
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
