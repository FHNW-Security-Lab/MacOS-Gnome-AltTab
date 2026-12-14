import AppKit
import CoreGraphics
import Foundation

/// Central controller coordinating GNOME-style grouped app & window switching.
public final class SwitcherController {
    public let state: SwitcherState
    public let preferences: PreferencesStore
    public let permissions: PermissionsManager
    public let mruTracker: MRUTracker
    public let thumbnailService: ThumbnailCaptureService
    public let discovery: WindowDiscovery
    public let windowTiler: WindowTiler

    public var onShowOverlay: ((NSScreen) -> Void)?
    public var onHideOverlay: (() -> Void)?
    public var onSessionEnded: (() -> Void)?

    private var trayExpandWorkItem: DispatchWorkItem?
    private var globalMouseMonitor: Any?

    public init(
        state: SwitcherState = SwitcherState(),
        preferences: PreferencesStore = .shared,
        permissions: PermissionsManager = .shared,
        mruTracker: MRUTracker = MRUTracker(),
        thumbnailService: ThumbnailCaptureService = ThumbnailCaptureService(),
        windowTiler: WindowTiler = WindowTiler()
    ) {
        self.state = state
        self.preferences = preferences
        self.permissions = permissions
        self.mruTracker = mruTracker
        self.thumbnailService = thumbnailService
        self.discovery = WindowDiscovery(mruTracker: mruTracker, thumbnailCache: thumbnailService.cache)
        self.windowTiler = windowTiler

        // Proactively cache screenshots of active windows whenever focus changes so minimized/other-Space windows have previews.
        self.mruTracker.onWindowFocusChanged = { [weak self] previousWID, currentWID in
            if previousWID != 0 {
                self?.thumbnailService.captureSingleWindowInBackground(windowID: previousWID)
            }
            if currentWID != 0 {
                self?.thumbnailService.captureSingleWindowInBackground(windowID: currentWID)
            }
        }

        // Keep Accessibility window snapshots warm in the background whenever apps switch, launch, or change Spaces.
        self.mruTracker.onAppStateChanged = { [weak self] pid in
            self?.discovery.refreshAppAsync(pid: pid)
        }
        self.mruTracker.onAppTerminated = { [weak self] pid in
            self?.discovery.removeCachedApp(pid: pid)
        }
        self.mruTracker.onSpaceChanged = { [weak self] in
            self?.discovery.warmCacheAsync()
        }
    }

    public func startTracking() {
        mruTracker.start()
        discovery.warmCacheAsync { [weak self] in
            self?.prewarmVisibleThumbnails()
        }
    }

    /// Lightly pre-warms thumbnails for currently visible windows in the background so even the first Alt+Tab is instant.
    public func prewarmVisibleThumbnails() {
        guard CGPreflightScreenCaptureAccess() else { return }
        let apps = discovery.discoverAppGroupsInstant(preferences: preferences)
        let windowIDs = apps.flatMap(\.windows).filter { !$0.isMinimized && $0.windowID != 0 }.prefix(12).map(\.windowID)
        guard !windowIDs.isEmpty else { return }
        thumbnailService.refreshThumbnails(prioritizedWindowIDs: Array(windowIDs)) { _, _ in }
    }

    public func stopTracking() {
        mruTracker.stop()
        removeMouseMonitor()
    }

    /// Handles a global hotkey action on the main thread.
    public func handle(_ action: HotkeyAction) {
        switch action {
        case .openApps(let reverse, _):
            openSwitcher(mode: .apps, reverse: reverse, sticky: false)
        case .openCurrentAppWindows(let reverse, _):
            openSwitcher(mode: .windows, reverse: reverse, sticky: false)
        case .stepApp(let reverse):
            stepApp(reverse: reverse)
        case .stepWindow(let reverse):
            stepWindow(reverse: reverse)
        case .navigateRight:
            navigateHorizontal(delta: 1)
        case .navigateLeft:
            navigateHorizontal(delta: -1)
        case .enterWindowTray:
            enterWindowTray()
        case .exitWindowTray:
            exitWindowTray()
        case .commitAndClose:
            commitAndClose()
        case .cancel:
            cancel()
        case .quitSelectedApp:
            quitSelectedApp()
        case .closeSelectedWindow:
            closeSelectedWindow()
        case .toggleHideSelectedApp:
            toggleHideSelectedApp()
        case .toggleMinimizeSelectedWindow:
            toggleMinimizeSelectedWindow()
        case .tileFocusedWindow(let tileAction):
            tileFocusedWindow(tileAction)
        }
    }

    /// Tiles, maximizes, or restores the currently focused window using the configured gap.
    public func tileFocusedWindow(_ action: WindowTileAction) {
        windowTiler.perform(action, gap: CGFloat(preferences.tilingGap))
    }

    /// Opens the switcher in sticky interactive mode (e.g. from the menu bar item).
    public func openInteractivePreview() {
        openSwitcher(mode: .apps, reverse: false, sticky: true)
    }

    /// Opens the switcher instantaneously (< 3 ms) using cached AX snapshots + live CGWindowList,
    /// then reconciles full AX metadata and live thumbnails asynchronously in the background.
    public func openSwitcher(mode: SwitcherFocusLevel, reverse: Bool, sticky: Bool) {
        permissions.refresh()
        let apps = discovery.discoverAppGroupsInstant(preferences: preferences)
        openWithApps(apps, mode: mode, reverse: reverse, sticky: sticky, refreshThumbnails: true)

        // Phase 2 (non-blocking): refresh full AX metadata in parallel so any newly minimized/background changes reconcile cleanly.
        discovery.warmCacheAsync { [weak self] in
            guard let self, self.state.isVisible else { return }
            self.reconcileOpenAppsFromWarmCache()
        }
    }

    /// Merges freshly-refreshed background AX snapshots into the visible switcher without resetting selection or thumbnails.
    private func reconcileOpenAppsFromWarmCache() {
        let selectedPID = state.selectedApp?.pid
        let selectedWID = state.selectedWindow?.windowID

        var freshApps = discovery.discoverAppGroupsInstant(preferences: preferences)
        guard !freshApps.isEmpty else { return }

        // Carry over any already-rendered thumbnails to avoid any visual flicker.
        var existingThumbs: [CGWindowID: NSImage] = [:]
        for app in state.apps {
            for win in app.windows where win.windowID != 0 {
                if let thumb = win.thumbnail {
                    existingThumbs[win.windowID] = thumb
                }
            }
        }
        for i in freshApps.indices {
            for j in freshApps[i].windows.indices {
                let wid = freshApps[i].windows[j].windowID
                if freshApps[i].windows[j].thumbnail == nil, let thumb = existingThumbs[wid] {
                    freshApps[i].windows[j].thumbnail = thumb
                }
            }
        }

        // Only mutate state if app/window composition or titles actually changed.
        if freshApps == state.apps {
            return
        }

        state.apps = freshApps

        if let selectedPID, let newAppIdx = freshApps.firstIndex(where: { $0.pid == selectedPID }) {
            state.selectedAppIndex = newAppIdx
            if let selectedWID, selectedWID != 0,
               let newWinIdx = freshApps[newAppIdx].windows.firstIndex(where: { $0.windowID == selectedWID }) {
                state.selectedWindowIndex = newWinIdx
            } else {
                state.selectedWindowIndex = min(state.selectedWindowIndex, max(0, freshApps[newAppIdx].windows.count - 1))
            }
        } else {
            state.selectedAppIndex = min(state.selectedAppIndex, freshApps.count - 1)
            state.selectedWindowIndex = 0
        }
    }

    /// Testable entry point that opens the switcher with a provided list of grouped applications.
    public func openWithApps(
        _ apps: [AppGroup],
        mode: SwitcherFocusLevel,
        reverse: Bool,
        sticky: Bool,
        refreshThumbnails: Bool = false
    ) {
        guard !apps.isEmpty else { return }
        cancelTrayTimer()

        state.hasAccessibilityPermission = permissions.hasAccessibility
        state.hasScreenRecordingPermission = permissions.hasScreenRecording
        state.apps = apps
        state.isStickyMode = sticky

        switch mode {
        case .apps:
            state.focusLevel = .apps
            if apps.count == 1 {
                state.selectedAppIndex = 0
            } else if reverse {
                state.selectedAppIndex = apps.count - 1
            } else {
                switch preferences.initialAppSelection {
                case .firstApp:
                    state.selectedAppIndex = 0
                case .secondApp:
                    state.selectedAppIndex = 1
                }
            }
            state.selectedWindowIndex = 0
            configureTrayVisibilityForSelectedApp(forceOpen: false)

        case .windows:
            state.selectedAppIndex = 0
            let winCount = apps[0].windows.count
            if winCount > 0 {
                state.focusLevel = .windows
                if winCount == 1 {
                    state.selectedWindowIndex = 0
                } else if reverse {
                    state.selectedWindowIndex = winCount - 1
                } else {
                    state.selectedWindowIndex = 1
                }
                state.isTrayVisible = true
            } else {
                state.focusLevel = .apps
                state.selectedWindowIndex = 0
                state.isTrayVisible = false
            }
        }

        state.isVisible = true
        installOutsideClickMonitor()
        onShowOverlay?(targetScreen(for: apps))

        if refreshThumbnails {
            startThumbnailRefreshForCurrentSelection()
        }
    }

    public func stepApp(reverse: Bool) {
        guard state.isVisible, !state.apps.isEmpty else { return }
        cancelTrayTimer()

        let count = state.apps.count
        let delta = reverse ? -1 : 1
        state.selectedAppIndex = (state.selectedAppIndex + delta + count) % count
        state.selectedWindowIndex = 0
        state.focusLevel = .apps

        configureTrayVisibilityForSelectedApp(forceOpen: false)
        startThumbnailRefreshForCurrentSelection()
    }

    public func stepWindow(reverse: Bool) {
        guard state.isVisible, let app = state.selectedApp else { return }
        let winCount = app.windows.count
        guard winCount > 0 else { return }

        cancelTrayTimer()
        state.isTrayVisible = true

        if state.focusLevel == .apps {
            state.focusLevel = .windows
            if winCount > 1 {
                state.selectedWindowIndex = reverse ? (winCount - 1) : 1
            } else {
                state.selectedWindowIndex = 0
            }
        } else {
            let delta = reverse ? -1 : 1
            state.selectedWindowIndex = (state.selectedWindowIndex + delta + winCount) % winCount
        }
    }

    public func navigateHorizontal(delta: Int) {
        guard state.isVisible else { return }
        switch state.focusLevel {
        case .apps:
            stepApp(reverse: delta < 0)
        case .windows:
            stepWindow(reverse: delta < 0)
        }
    }

    public func enterWindowTray() {
        guard state.isVisible, let app = state.selectedApp, !app.windows.isEmpty else { return }
        cancelTrayTimer()
        state.isTrayVisible = true
        state.focusLevel = .windows
        state.selectedWindowIndex = min(state.selectedWindowIndex, app.windows.count - 1)
    }

    public func exitWindowTray() {
        guard state.isVisible else { return }
        state.focusLevel = .apps
        if preferences.previewTrayBehavior == .manual {
            state.isTrayVisible = false
        }
    }

    public func selectAppByHover(index: Int) {
        guard state.isVisible, preferences.mouseInteractionEnabled, state.apps.indices.contains(index) else { return }
        guard state.selectedAppIndex != index else { return }
        cancelTrayTimer()
        state.selectedAppIndex = index
        state.selectedWindowIndex = 0
        state.focusLevel = .apps
        configureTrayVisibilityForSelectedApp(forceOpen: false)
        startThumbnailRefreshForCurrentSelection()
    }

    public func selectWindowByHover(index: Int) {
        guard state.isVisible, preferences.mouseInteractionEnabled, let app = state.selectedApp,
              app.windows.indices.contains(index) else { return }
        state.focusLevel = .windows
        state.selectedWindowIndex = index
    }

    public func activateAppByClick(index: Int) {
        guard state.isVisible, preferences.mouseInteractionEnabled, state.apps.indices.contains(index) else { return }
        state.selectedAppIndex = index
        state.selectedWindowIndex = 0
        commitAndClose()
    }

    public func activateWindowByClick(index: Int) {
        guard state.isVisible, preferences.mouseInteractionEnabled, let app = state.selectedApp,
              app.windows.indices.contains(index) else { return }
        state.focusLevel = .windows
        state.selectedWindowIndex = index
        commitAndClose()
    }

    public func commitAndClose() {
        guard state.isVisible else { return }
        let targetApp = state.selectedApp
        let targetWindow = state.selectedWindow

        dismissOverlay()

        if let app = targetApp {
            mruTracker.recordAppActivated(pid: app.pid)
            if let win = targetWindow, win.windowID != 0 {
                mruTracker.recordWindowFocused(windowID: win.windowID, pid: app.pid)
            }
            AccessibilityBridge.activate(app: app, window: targetWindow)
        }
    }

    public func cancel() {
        guard state.isVisible else { return }
        dismissOverlay()
    }

    public func quitSelectedApp() {
        guard state.isVisible, let app = state.selectedApp else { return }
        if let runningApp = NSRunningApplication(processIdentifier: app.pid) {
            runningApp.terminate()
        }

        let removedIndex = state.selectedAppIndex
        state.apps.remove(at: removedIndex)
        if state.apps.isEmpty {
            dismissOverlay()
            return
        }
        state.selectedAppIndex = min(removedIndex, state.apps.count - 1)
        state.selectedWindowIndex = 0
        state.focusLevel = .apps
        configureTrayVisibilityForSelectedApp(forceOpen: false)
    }

    public func closeSelectedWindow() {
        guard state.isVisible,
              state.apps.indices.contains(state.selectedAppIndex),
              let win = state.selectedWindow else { return }

        let closed = AccessibilityBridge.close(window: win)
        guard closed else { return }

        if let winIndex = state.apps[state.selectedAppIndex].windows.firstIndex(where: { $0.id == win.id }) {
            state.apps[state.selectedAppIndex].windows.remove(at: winIndex)
            let remaining = state.apps[state.selectedAppIndex].windows.count
            if remaining == 0 {
                if !preferences.showAppsWithoutWindows {
                    state.apps.remove(at: state.selectedAppIndex)
                    if state.apps.isEmpty {
                        dismissOverlay()
                        return
                    }
                    state.selectedAppIndex = min(state.selectedAppIndex, state.apps.count - 1)
                }
                state.selectedWindowIndex = 0
                state.focusLevel = .apps
                configureTrayVisibilityForSelectedApp(forceOpen: false)
            } else {
                state.selectedWindowIndex = min(winIndex, remaining - 1)
            }
        }
    }

    public func toggleHideSelectedApp() {
        guard state.isVisible, let app = state.selectedApp,
              let runningApp = NSRunningApplication(processIdentifier: app.pid) else { return }
        if runningApp.isHidden {
            runningApp.unhide()
        } else {
            runningApp.hide()
        }
    }

    public func toggleMinimizeSelectedWindow() {
        guard state.isVisible,
              state.apps.indices.contains(state.selectedAppIndex),
              let win = state.selectedWindow else { return }
        if AccessibilityBridge.toggleMinimize(window: win),
           let idx = state.apps[state.selectedAppIndex].windows.firstIndex(where: { $0.id == win.id }) {
            state.apps[state.selectedAppIndex].windows[idx].isMinimized.toggle()
        }
    }

    private func dismissOverlay() {
        cancelTrayTimer()
        thumbnailService.cancelPendingCaptures()
        removeMouseMonitor()
        state.isVisible = false
        state.isStickyMode = false
        onHideOverlay?()
        onSessionEnded?()
    }

    private func shouldShowTray(for app: AppGroup?) -> Bool {
        guard let app else { return false }
        let minimumWindows = preferences.showTrayForSingleWindow ? 1 : 2
        return app.windows.count >= minimumWindows
    }

    private func configureTrayVisibilityForSelectedApp(forceOpen: Bool) {
        cancelTrayTimer()
        guard shouldShowTray(for: state.selectedApp) else {
            state.isTrayVisible = false
            return
        }

        if forceOpen {
            state.isTrayVisible = true
            return
        }

        switch preferences.previewTrayBehavior {
        case .immediate:
            state.isTrayVisible = true
        case .shortDelay, .gnomeDelay:
            state.isTrayVisible = false
            let delay = preferences.previewTrayBehavior.delaySeconds ?? 0.2
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.state.isVisible, self.shouldShowTray(for: self.state.selectedApp) else { return }
                self.state.isTrayVisible = true
            }
            trayExpandWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        case .manual:
            state.isTrayVisible = false
        }
    }

    private func cancelTrayTimer() {
        trayExpandWorkItem?.cancel()
        trayExpandWorkItem = nil
    }

    private func startThumbnailRefreshForCurrentSelection() {
        guard permissions.hasScreenRecording else { return }

        var orderedIDs: [CGWindowID] = []
        var seen = Set<CGWindowID>()

        func appendAppWindows(_ index: Int) {
            guard state.apps.indices.contains(index) else { return }
            for win in state.apps[index].windows where win.windowID != 0 && !win.isMinimized {
                if seen.insert(win.windowID).inserted {
                    orderedIDs.append(win.windowID)
                }
            }
        }

        // Priority 1: currently selected app's windows.
        appendAppWindows(state.selectedAppIndex)
        // Priority 2: immediate neighbor apps so pressing Tab feels instant.
        if state.apps.count > 1 {
            appendAppWindows((state.selectedAppIndex + 1) % state.apps.count)
            appendAppWindows((state.selectedAppIndex - 1 + state.apps.count) % state.apps.count)
        }
        // Priority 3: all remaining apps.
        for idx in state.apps.indices {
            appendAppWindows(idx)
        }

        thumbnailService.refreshThumbnails(prioritizedWindowIDs: orderedIDs) { [weak self] wid, image in
            guard let self, self.state.isVisible else { return }
            self.state.updateThumbnail(for: wid, image: image)
        }
    }

    private func targetScreen(for apps: [AppGroup]) -> NSScreen {
        switch preferences.screenMode {
        case .mainScreen:
            return NSScreen.screens.first ?? NSScreen.main ?? NSScreen.screens[0]
        case .mouseScreen:
            let mouse = NSEvent.mouseLocation
            return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        case .activeScreen:
            // Zero-IPC screen lookup using the already-discovered active app's frontmost window bounds.
            if let activeBounds = apps.first(where: { $0.isActive })?.windows.first(where: { !$0.isMinimized && $0.bounds.width > 50 })?.bounds,
               let primaryHeight = NSScreen.screens.first?.frame.height {
                let center = CGPoint(x: activeBounds.midX, y: activeBounds.midY)
                let appKitPoint = NSPoint(x: center.x, y: primaryHeight - center.y)
                if let matched = NSScreen.screens.first(where: { NSMouseInRect(appKitPoint, $0.frame, false) }) {
                    return matched
                }
            }
            let mouse = NSEvent.mouseLocation
            return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main ?? NSScreen.screens[0]
        }
    }

    private func installOutsideClickMonitor() {
        removeMouseMonitor()
        guard preferences.mouseInteractionEnabled else { return }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.state.isVisible else { return }
            self.cancel()
        }
    }

    private func removeMouseMonitor() {
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
    }
}
