import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Tracks Most-Recently-Used (MRU) ordering for both applications and individual windows.
public final class MRUTracker {
    private let lock = NSLock()
    private var appTimestamps: [pid_t: Date] = [:]
    private var windowTimestamps: [CGWindowID: Date] = [:]

    private var workspaceObservers: [NSObjectProtocol] = []
    private var currentAXObserver: AXObserver?
    private var observedPID: pid_t = 0
    private var lastFocusedWindowID: CGWindowID = 0

    /// Called right before focus leaves a window (or when a window gains focus) so thumbnails can be cached while visible.
    public var onWindowFocusChanged: ((_ previousWindowID: CGWindowID, _ currentWindowID: CGWindowID) -> Void)?
    /// Called when an application activates, launches, hides, or changes focus so caches stay warm in the background.
    public var onAppStateChanged: ((_ pid: pid_t) -> Void)?
    /// Called when an application terminates so caches can evict stale entries.
    public var onAppTerminated: ((_ pid: pid_t) -> Void)?
    /// Called on space change so off-space metadata can be refreshed asynchronously.
    public var onSpaceChanged: (() -> Void)?

    public init() {}

    deinit {
        stop()
    }

    public func start() {
        stop()
        seedFromCurrentZOrder()

        let nc = NSWorkspace.shared.notificationCenter

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self?.handleAppActivated(app)
            }
        )

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self?.handleAppTerminated(pid: app.processIdentifier)
            }
        )

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.activationPolicy == .regular else { return }
                self?.onAppStateChanged?(app.processIdentifier)
            }
        )

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didHideApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self?.onAppStateChanged?(app.processIdentifier)
            }
        )

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didUnhideApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self?.onAppStateChanged?(app.processIdentifier)
            }
        )

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                if let front = NSWorkspace.shared.frontmostApplication {
                    self?.recordFocusedWindow(for: front.processIdentifier)
                }
                self?.onSpaceChanged?()
            }
        )

        if let front = NSWorkspace.shared.frontmostApplication {
            handleAppActivated(front)
        }
    }

    public func stop() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            nc.removeObserver(obs)
        }
        workspaceObservers.removeAll()
        detachAXObserver()
    }

    /// Re-attaches the AX observer after Accessibility permissions become available.
    public func refreshAccessibilityObserver() {
        if let front = NSWorkspace.shared.frontmostApplication {
            attachAXObserver(for: front.processIdentifier)
            recordFocusedWindow(for: front.processIdentifier)
        }
    }

    /// Seeds initial MRU timestamps from macOS front-to-back on-screen window z-order.
    public func seedFromCurrentZOrder() {
        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return
        }

        let now = Date()
        var offset: TimeInterval = 0

        lock.lock()
        for entry in infoList {
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let wid = entry[kCGWindowNumber as String] as? CGWindowID else {
                continue
            }
            let ts = now.addingTimeInterval(-offset)
            offset += 0.01

            if appTimestamps[pid] == nil {
                appTimestamps[pid] = ts
            }
            if windowTimestamps[wid] == nil {
                windowTimestamps[wid] = ts
            }
        }
        lock.unlock()
    }

    public func recordAppActivated(pid: pid_t, at date: Date = Date()) {
        lock.lock()
        appTimestamps[pid] = date
        lock.unlock()
    }

    public func recordWindowFocused(windowID: CGWindowID, pid: pid_t, at date: Date = Date()) {
        guard windowID != 0 else { return }

        lock.lock()
        let previous = lastFocusedWindowID
        appTimestamps[pid] = date
        windowTimestamps[windowID] = date
        lastFocusedWindowID = windowID
        lock.unlock()

        if previous != windowID {
            onWindowFocusChanged?(previous, windowID)
        }
    }

    public func lastActiveDate(for pid: pid_t) -> Date {
        lock.lock()
        defer { lock.unlock() }
        return appTimestamps[pid] ?? .distantPast
    }

    public func lastFocusedDate(for windowID: CGWindowID) -> Date {
        lock.lock()
        defer { lock.unlock() }
        return windowTimestamps[windowID] ?? .distantPast
    }

    private func handleAppActivated(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid != ProcessInfo.processInfo.processIdentifier,
              app.activationPolicy == .regular else {
            return
        }
        recordAppActivated(pid: pid)
        attachAXObserver(for: pid)
        recordFocusedWindow(for: pid)
        onAppStateChanged?(pid)
    }

    private func handleAppTerminated(pid: pid_t) {
        lock.lock()
        appTimestamps.removeValue(forKey: pid)
        lock.unlock()
        if observedPID == pid {
            detachAXObserver()
        }
        onAppTerminated?(pid)
    }

    private func recordFocusedWindow(for pid: pid_t) {
        guard AXIsProcessTrusted() else { return }
        if let wid = AccessibilityBridge.focusedWindowID(for: pid) {
            recordWindowFocused(windowID: wid, pid: pid)
        }
    }

    private func attachAXObserver(for pid: pid_t) {
        guard AXIsProcessTrusted() else { return }
        if observedPID == pid && currentAXObserver != nil { return }
        detachAXObserver()

        var observer: AXObserver?
        let callback: AXObserverCallback = { _, element, _, refcon in
            guard let refcon else { return }
            let tracker = Unmanaged<MRUTracker>.fromOpaque(refcon).takeUnretainedValue()
            var pid: pid_t = 0
            AXUIElementGetPid(element, &pid)
            let wid = AccessibilityBridge.windowID(for: element)
            if wid != 0 {
                tracker.recordWindowFocused(windowID: wid, pid: pid)
            } else if pid != 0 {
                tracker.recordFocusedWindow(for: pid)
            }
        }

        let err = AXObserverCreate(pid, callback, &observer)
        guard err == .success, let observer else { return }

        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(observer, appElement, kAXFocusedWindowChangedNotification as CFString, refcon)
        AXObserverAddNotification(observer, appElement, kAXMainWindowChangedNotification as CFString, refcon)

        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        currentAXObserver = observer
        observedPID = pid
    }

    private func detachAXObserver() {
        if let observer = currentAXObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
            currentAXObserver = nil
        }
        observedPID = 0
    }
}
