import AppKit
import CoreGraphics
import SwiftUI
import Testing
@testable import GnomeTabCore

@Suite("GnomeTab Switcher Logic Tests")
struct SwitcherLogicTests {
    private func makeIcon() -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64))
    }

    private func makePreferences() -> PreferencesStore {
        let suiteName = "com.gnometab.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return PreferencesStore(defaults: defaults)
    }

    private func makeSampleApps() -> [AppGroup] {
        let icon = makeIcon()
        let now = Date()

        let terminal = AppGroup(
            pid: 101,
            bundleIdentifier: "com.apple.Terminal",
            name: "Terminal",
            icon: icon,
            isActive: true,
            windows: [
                WindowItem(windowID: 1, pid: 101, title: "zsh — AltTab-MacOS", bounds: CGRect(x: 0, y: 0, width: 900, height: 600), lastFocusedAt: now)
            ],
            lastActiveAt: now
        )

        let firefox = AppGroup(
            pid: 102,
            bundleIdentifier: "org.mozilla.firefox",
            name: "Firefox",
            icon: icon,
            windows: [
                WindowItem(windowID: 2, pid: 102, title: "GNOME 3 – Made of Easy – Mozilla Firefox", bounds: CGRect(x: 0, y: 0, width: 1280, height: 800), lastFocusedAt: now.addingTimeInterval(-10)),
                WindowItem(windowID: 3, pid: 102, title: "GNOME: The Free Software Desktop Project", bounds: CGRect(x: 0, y: 0, width: 1280, height: 800), lastFocusedAt: now.addingTimeInterval(-20)),
                WindowItem(windowID: 4, pid: 102, title: "GitHub — Pull Requests", bounds: CGRect(x: 0, y: 0, width: 1280, height: 800), isMinimized: true, lastFocusedAt: now.addingTimeInterval(-30))
            ],
            lastActiveAt: now.addingTimeInterval(-10)
        )

        let settings = AppGroup(
            pid: 103,
            bundleIdentifier: "com.apple.systempreferences",
            name: "System Settings",
            icon: icon,
            windows: [
                WindowItem(windowID: 5, pid: 103, title: "Displays", bounds: CGRect(x: 0, y: 0, width: 760, height: 580), lastFocusedAt: now.addingTimeInterval(-40))
            ],
            lastActiveAt: now.addingTimeInterval(-40)
        )

        let editor = AppGroup(
            pid: 104,
            bundleIdentifier: "org.gnome.gedit",
            name: "gedit",
            icon: icon,
            windows: [],
            lastActiveAt: now.addingTimeInterval(-50)
        )

        return [terminal, firefox, settings, editor]
    }

    @Test("Opening app switcher with default settings selects first app and keeps preview tray hidden")
    func openAppsDefaultsToFirstAppWithHiddenTray() {
        let prefs = makePreferences()
        let controller = SwitcherController(preferences: prefs)
        let apps = makeSampleApps()

        controller.openWithApps(apps, mode: .apps, reverse: false, sticky: false)

        #expect(controller.state.isVisible)
        #expect(controller.state.focusLevel == .apps)
        #expect(controller.state.selectedAppIndex == 0)
        #expect(controller.state.selectedWindowIndex == 0)
        #expect(!controller.state.isTrayVisible)

        // Pressing ↓ expands the preview tray for the selected app; ↑ collapses it again.
        controller.enterWindowTray()
        #expect(controller.state.isTrayVisible)
        #expect(controller.state.focusLevel == .windows)
        #expect(controller.state.selectedAppIndex == 0)

        controller.exitWindowTray()
        #expect(!controller.state.isTrayVisible)
        #expect(controller.state.focusLevel == .apps)

        // Stepping to the next app keeps the tray collapsed until ↓ or ~ is pressed.
        controller.stepApp(reverse: false)
        #expect(controller.state.selectedAppIndex == 1)
        #expect(!controller.state.isTrayVisible)
    }

    @Test("Opening app switcher selects 2nd MRU app and shows window tray immediately when configured")
    func openAppsSelectsSecondMostRecentAppAndShowsTrayImmediately() {
        let prefs = makePreferences()
        prefs.initialAppSelection = .secondApp
        prefs.previewTrayBehavior = .immediate
        prefs.showTrayForSingleWindow = true

        let controller = SwitcherController(preferences: prefs)
        let apps = makeSampleApps()

        controller.openWithApps(apps, mode: .apps, reverse: false, sticky: false)

        #expect(controller.state.isVisible)
        #expect(controller.state.focusLevel == .apps)
        #expect(controller.state.selectedAppIndex == 1)
        #expect(controller.state.selectedWindowIndex == 0)
        #expect(controller.state.isTrayVisible)
    }

    @Test("Opening app switcher in reverse selects last app and hides tray for windowless app")
    func openAppsReverseSelectsLastApp() {
        let prefs = makePreferences()
        let controller = SwitcherController(preferences: prefs)
        controller.openWithApps(makeSampleApps(), mode: .apps, reverse: true, sticky: false)

        #expect(controller.state.selectedAppIndex == 3)
        #expect(!controller.state.isTrayVisible)
    }

    @Test("Tab cycles apps with wrap-around and resets window focus level")
    func stepAppWrapsAroundBothDirectionsAndResetsWindowIndex() {
        let prefs = makePreferences()
        let controller = SwitcherController(preferences: prefs)
        controller.openWithApps(makeSampleApps(), mode: .apps, reverse: false, sticky: false)

        #expect(controller.state.selectedAppIndex == 0)
        controller.stepApp(reverse: false) // 1 (Firefox with 3 windows)
        #expect(controller.state.selectedAppIndex == 1)

        controller.stepWindow(reverse: false)
        #expect(controller.state.focusLevel == .windows)
        #expect(controller.state.isTrayVisible)
        #expect(controller.state.selectedWindowIndex == 1)

        controller.stepApp(reverse: false)
        #expect(controller.state.selectedAppIndex == 2)
        #expect(controller.state.selectedWindowIndex == 0)
        #expect(controller.state.focusLevel == .apps)
        #expect(!controller.state.isTrayVisible)

        controller.stepApp(reverse: false) // 3
        controller.stepApp(reverse: false) // 0
        #expect(controller.state.selectedAppIndex == 0)

        controller.stepApp(reverse: true) // 3
        #expect(controller.state.selectedAppIndex == 3)
    }

    @Test("Backtick key cycles through windows of selected app with wrap-around")
    func backtickCyclesWithinAppWindowsAndWraps() {
        let prefs = makePreferences()
        let controller = SwitcherController(preferences: prefs)
        controller.openWithApps(makeSampleApps(), mode: .apps, reverse: false, sticky: false)
        controller.stepApp(reverse: false) // Firefox (3 windows)

        controller.stepWindow(reverse: false)
        #expect(controller.state.focusLevel == .windows)
        #expect(controller.state.isTrayVisible)
        #expect(controller.state.selectedWindowIndex == 1)

        controller.stepWindow(reverse: false)
        #expect(controller.state.selectedWindowIndex == 2)

        controller.stepWindow(reverse: false)
        #expect(controller.state.selectedWindowIndex == 0)

        controller.stepWindow(reverse: true)
        #expect(controller.state.selectedWindowIndex == 2)
    }

    @Test("Arrow keys navigate cleanly between app bar and window preview tray")
    func arrowKeyNavigationAcrossAppAndWindowLevels() {
        let prefs = makePreferences()
        prefs.previewTrayBehavior = .manual
        let controller = SwitcherController(preferences: prefs)
        controller.openWithApps(makeSampleApps(), mode: .apps, reverse: false, sticky: false)

        #expect(!controller.state.isTrayVisible)
        controller.stepApp(reverse: false) // Firefox (3 windows)
        #expect(!controller.state.isTrayVisible)

        controller.enterWindowTray()
        #expect(controller.state.isTrayVisible)
        #expect(controller.state.focusLevel == .windows)
        #expect(controller.state.selectedWindowIndex == 0)

        controller.navigateHorizontal(delta: 1)
        #expect(controller.state.selectedWindowIndex == 1)

        controller.navigateHorizontal(delta: -1)
        #expect(controller.state.selectedWindowIndex == 0)

        controller.exitWindowTray()
        #expect(controller.state.focusLevel == .apps)
        #expect(!controller.state.isTrayVisible)

        controller.navigateHorizontal(delta: 1)
        #expect(controller.state.selectedAppIndex == 2)
    }

    @Test("Alt+Backtick opens directly into current app's 2nd window and cycles only that app")
    func openCurrentAppWindowsDirectlyTargetsCurrentAppSecondWindow() {
        let prefs = makePreferences()
        let controller = SwitcherController(preferences: prefs)

        var apps = makeSampleApps()
        apps.swapAt(0, 1) // Firefox (3 windows) is now the active/first app

        controller.openWithApps(apps, mode: .windows, reverse: false, sticky: false)

        #expect(controller.state.selectedAppIndex == 0)
        #expect(controller.state.focusLevel == .windows)
        #expect(controller.state.selectedWindowIndex == 1)
        #expect(controller.state.isTrayVisible)

        controller.stepWindow(reverse: false)
        #expect(controller.state.selectedAppIndex == 0)
        #expect(controller.state.selectedWindowIndex == 2)

        controller.stepWindow(reverse: false)
        #expect(controller.state.selectedAppIndex == 0)
        #expect(controller.state.selectedWindowIndex == 0)
    }

    @Test("App and window sorting follows MRU with active app pinned first")
    func windowAndAppSortingRespectsMRU() {
        let now = Date()
        let icon = makeIcon()

        let w1 = WindowItem(windowID: 10, pid: 1, title: "Oldest", bounds: .zero, lastFocusedAt: now.addingTimeInterval(-100))
        let w2 = WindowItem(windowID: 11, pid: 1, title: "Newest", bounds: .zero, lastFocusedAt: now)
        let w3 = WindowItem(windowID: 12, pid: 1, title: "Middle", bounds: .zero, lastFocusedAt: now.addingTimeInterval(-30))

        let sortedWins = WindowDiscovery.sortWindows([w1, w2, w3])
        #expect(sortedWins.map(\.windowID) == [11, 12, 10])

        let appA = AppGroup(pid: 1, bundleIdentifier: nil, name: "Alpha", icon: icon, isActive: false, windows: [w2], lastActiveAt: now.addingTimeInterval(-50))
        let appB = AppGroup(pid: 2, bundleIdentifier: nil, name: "Beta", icon: icon, isActive: true, windows: [], lastActiveAt: now.addingTimeInterval(-200))
        let appC = AppGroup(pid: 3, bundleIdentifier: nil, name: "Gamma", icon: icon, isActive: false, windows: [], lastActiveAt: now.addingTimeInterval(-10))

        let sortedApps = WindowDiscovery.sortAppGroups([appA, appB, appC])
        #expect(sortedApps.map(\.pid) == [2, 3, 1])
    }

    @Test("Layout metrics anchor window tray beneath selected app and clamp to screen edges")
    func layoutMetricsAlignsTrayUnderSelectedAppAndClampsToScreen() {
        let metrics = SwitcherLayoutMetrics.compute(
            screenWidth: 1440,
            appCount: 5,
            selectedAppIndex: 1,
            windowCount: 2,
            preferredIconSize: 76,
            preferredThumbnailWidth: 270
        )

        let trayCenter = metrics.trayLeft + metrics.trayWidth / 2.0
        #expect(trayCenter < 720)
        #expect(metrics.trayLeft >= 36)
        #expect(metrics.trayLeft + metrics.trayWidth <= 1440 - 36)

        let wideMetrics = SwitcherLayoutMetrics.compute(
            screenWidth: 1280,
            appCount: 5,
            selectedAppIndex: 0,
            windowCount: 5,
            preferredIconSize: 76,
            preferredThumbnailWidth: 270
        )
        #expect(wideMetrics.trayLeft >= 36)
        #expect(wideMetrics.trayLeft + wideMetrics.trayWidth <= 1280 - 36)
    }

    @Test("ThumbnailCache evicts least recently accessed entries when over capacity")
    func thumbnailCacheEvictsOldestEntriesAtCapacity() {
        let cache = ThumbnailCache(maxEntries: 2)
        let img1 = NSImage(size: NSSize(width: 10, height: 10))
        let img2 = NSImage(size: NSSize(width: 20, height: 20))
        let img3 = NSImage(size: NSSize(width: 30, height: 30))

        cache.store(img1, for: 1)
        cache.store(img2, for: 2)
        _ = cache.image(for: 1)
        cache.store(img3, for: 3)

        #expect(cache.image(for: 1) != nil)
        #expect(cache.image(for: 3) != nil)
        #expect(cache.image(for: 2) == nil)
    }

    @MainActor
    @Test("SwitcherOverlayView renders cleanly in both App and Window modes")
    func overlayViewRendersCleanly() throws {
        let prefs = makePreferences()
        prefs.appearance = .classicGnome
        prefs.previewTrayBehavior = .immediate

        let state = SwitcherState()
        state.isVisible = true
        state.isTrayVisible = true
        state.selectedAppIndex = 1
        state.selectedWindowIndex = 0
        state.focusLevel = .apps
        state.hasAccessibilityPermission = true
        state.hasScreenRecordingPermission = true

        func appIcon(path: String, fallbackSymbol: String) -> NSImage {
            if FileManager.default.fileExists(atPath: path) {
                return NSWorkspace.shared.icon(forFile: path)
            }
            return NSImage(systemSymbolName: fallbackSymbol, accessibilityDescription: nil) ?? makeIcon()
        }

        func mockBrowserThumb(headerColor: NSColor, accentColor: NSColor, bannerTitle: String) -> NSImage {
            let size = NSSize(width: 540, height: 346)
            return NSImage(size: size, flipped: false) { rect in
                NSColor.white.setFill()
                rect.fill()

                // Browser toolbar
                NSColor(calibratedWhite: 0.92, alpha: 1).setFill()
                NSRect(x: 0, y: rect.height - 34, width: rect.width, height: 34).fill()
                NSColor(calibratedWhite: 0.99, alpha: 1).setFill()
                NSBezierPath(roundedRect: NSRect(x: 56, y: rect.height - 26, width: rect.width - 90, height: 18), xRadius: 4, yRadius: 4).fill()

                // Hero header banner
                headerColor.setFill()
                NSRect(x: 20, y: rect.height - 175, width: rect.width - 40, height: 118).fill()

                accentColor.setFill()
                NSRect(x: 20, y: rect.height - 175, width: rect.width - 40, height: 18).fill()

                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.boldSystemFont(ofSize: 24),
                    .foregroundColor: NSColor.white
                ]
                NSString(string: bannerTitle).draw(at: NSPoint(x: 38, y: rect.height - 120), withAttributes: attrs)

                // Content cards
                NSColor(calibratedWhite: 0.90, alpha: 1).setFill()
                NSBezierPath(roundedRect: NSRect(x: 20, y: 24, width: 235, height: 120), xRadius: 6, yRadius: 6).fill()
                NSBezierPath(roundedRect: NSRect(x: 275, y: 24, width: 245, height: 120), xRadius: 6, yRadius: 6).fill()
                return true
            }
        }

        let thumb1 = mockBrowserThumb(
            headerColor: NSColor(calibratedRed: 0.16, green: 0.34, blue: 0.68, alpha: 1),
            accentColor: NSColor(calibratedRed: 0.95, green: 0.56, blue: 0.12, alpha: 1),
            bannerTitle: "GNOME 3 — Made of Easy"
        )
        let thumb2 = mockBrowserThumb(
            headerColor: NSColor(calibratedRed: 0.28, green: 0.62, blue: 0.22, alpha: 1),
            accentColor: NSColor(calibratedRed: 0.18, green: 0.45, blue: 0.78, alpha: 1),
            bannerTitle: "GNOME Desktop Project"
        )

        state.apps = [
            AppGroup(pid: 1, bundleIdentifier: "com.apple.Terminal", name: "Terminal", icon: appIcon(path: "/System/Applications/Utilities/Terminal.app", fallbackSymbol: "terminal"), windows: [
                WindowItem(windowID: 1, pid: 1, title: "zsh — AltTab-MacOS", bounds: CGRect(x: 0, y: 0, width: 900, height: 600))
            ]),
            AppGroup(pid: 2, bundleIdentifier: "org.mozilla.firefox", name: "Firefox", icon: appIcon(path: "/Applications/Safari.app", fallbackSymbol: "globe"), windows: [
                WindowItem(windowID: 2, pid: 2, title: "GNOME 3 – Made of Easy – Mozilla Firefox", bounds: CGRect(x: 0, y: 0, width: 1280, height: 820), thumbnail: thumb1),
                WindowItem(windowID: 3, pid: 2, title: "GNOME: The Free Software Desktop Project", bounds: CGRect(x: 0, y: 0, width: 1280, height: 820), thumbnail: thumb2)
            ]),
            AppGroup(pid: 3, bundleIdentifier: "com.apple.systempreferences", name: "System Settings", icon: appIcon(path: "/System/Applications/System Settings.app", fallbackSymbol: "gear"), windows: [
                WindowItem(windowID: 4, pid: 3, title: "Displays", bounds: CGRect(x: 0, y: 0, width: 800, height: 600))
            ]),
            AppGroup(pid: 4, bundleIdentifier: "com.apple.TextEdit", name: "TextEdit", icon: appIcon(path: "/System/Applications/TextEdit.app", fallbackSymbol: "doc.text"), windows: [
                WindowItem(windowID: 5, pid: 4, title: "notes.txt", bounds: CGRect(x: 0, y: 0, width: 700, height: 600))
            ]),
            AppGroup(pid: 5, bundleIdentifier: "com.apple.news", name: "News", icon: appIcon(path: "/System/Applications/News.app", fallbackSymbol: "newspaper"), windows: [
                WindowItem(windowID: 6, pid: 5, title: "Today", bounds: CGRect(x: 0, y: 0, width: 1000, height: 700))
            ])
        ]

        func renderToPNG(filename: String) throws {
            let canvas = ZStack {
                // GNOME 3 striped blue desktop wallpaper backdrop for visual verification
                HStack(spacing: 0) {
                    ForEach(0..<18, id: \.self) { i in
                        LinearGradient(
                            colors: i % 2 == 0
                                ? [Color(red: 0.25, green: 0.45, blue: 0.72), Color(red: 0.16, green: 0.30, blue: 0.56)]
                                : [Color(red: 0.29, green: 0.50, blue: 0.78), Color(red: 0.19, green: 0.35, blue: 0.62)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                }
                SwitcherOverlayView(state: state, preferences: prefs)
            }
            .frame(width: 1120, height: 680)

            let renderer = ImageRenderer(content: canvas)
            renderer.scale = 2.0
            let cgImage = try #require(renderer.cgImage)
            #expect(cgImage.width > 1000)

            if let outDir = ProcessInfo.processInfo.environment["GNOMETAB_RENDER_PREVIEW_DIR"] {
                let rep = NSBitmapImageRep(cgImage: cgImage)
                if let data = rep.representation(using: .png, properties: [:]) {
                    let url = URL(fileURLWithPath: outDir).appendingPathComponent(filename)
                    try data.write(to: url)
                }
            }
        }

        // Snapshot 1: App Mode (matching GNOME 3 screenshot)
        try renderToPNG(filename: "preview_app_mode.png")

        // Snapshot 2: Window Mode (focused on 2nd window thumbnail)
        state.focusLevel = .windows
        state.selectedWindowIndex = 1
        try renderToPNG(filename: "preview_window_mode.png")
    }

    @Test("Window tiling halves, maximize, and thirds cover visible screen seamlessly")
    func windowTilingGeometryIsExact() {
        // Odd width (1441) verifies zero 1px gaps on halves and thirds
        let visible = CGRect(x: 0, y: 25, width: 1441, height: 815)

        let maxRect = WindowTilingGeometry.targetRect(for: .maximize, in: visible, gap: 0)
        #expect(maxRect == visible)

        let leftHalf = WindowTilingGeometry.targetRect(for: .leftHalf, in: visible, gap: 0)
        let rightHalf = WindowTilingGeometry.targetRect(for: .rightHalf, in: visible, gap: 0)
        #expect(leftHalf.minX == visible.minX)
        #expect(leftHalf.maxX == rightHalf.minX)
        #expect(rightHalf.maxX == visible.maxX)
        #expect(leftHalf.height == visible.height)
        #expect(rightHalf.height == visible.height)

        let leftThird = WindowTilingGeometry.targetRect(for: .leftThird, in: visible, gap: 0)
        let midThird = WindowTilingGeometry.targetRect(for: .middleThird, in: visible, gap: 0)
        let rightThird = WindowTilingGeometry.targetRect(for: .rightThird, in: visible, gap: 0)
        #expect(leftThird.minX == visible.minX)
        #expect(leftThird.maxX == midThird.minX)
        #expect(midThird.maxX == rightThird.minX)
        #expect(rightThird.maxX == visible.maxX)

        // Verify non-zero gap preserves exact outer and inner margins
        let g: CGFloat = 10
        let leftG = WindowTilingGeometry.targetRect(for: .leftThird, in: visible, gap: g)
        let midG = WindowTilingGeometry.targetRect(for: .middleThird, in: visible, gap: g)
        let rightG = WindowTilingGeometry.targetRect(for: .rightThird, in: visible, gap: g)
        #expect(leftG.minX == visible.minX + g)
        #expect(midG.minX - leftG.maxX == g)
        #expect(rightG.minX - midG.maxX == g)
        #expect(rightG.maxX == visible.maxX - g)
    }

    @Test("AppKit to Accessibility coordinate conversion handles multi-monitor arrangements")
    func multiMonitorCoordinateConversion() {
        let primaryHeight: CGFloat = 900

        // Primary display (1440x900) with 25pt menu bar and 60pt Dock -> visibleFrame y=60, h=815
        let primaryVisible = CGRect(x: 0, y: 60, width: 1440, height: 815)
        let primaryAX = WindowTilingGeometry.appKitToAX(primaryVisible, primaryScreenHeight: primaryHeight)
        #expect(primaryAX == CGRect(x: 0, y: 25, width: 1440, height: 815))
        #expect(WindowTilingGeometry.axToAppKit(primaryAX, primaryScreenHeight: primaryHeight) == primaryVisible)

        // Secondary display stacked ABOVE primary (1920x1080 at y=900..1980, 25pt menu bar -> visible y=900, h=1055)
        let upperVisible = CGRect(x: 0, y: 900, width: 1920, height: 1055)
        let upperAX = WindowTilingGeometry.appKitToAX(upperVisible, primaryScreenHeight: primaryHeight)
        #expect(upperAX == CGRect(x: 0, y: -1055, width: 1920, height: 1055))
        #expect(WindowTilingGeometry.axToAppKit(upperAX, primaryScreenHeight: primaryHeight) == upperVisible)
    }

    @Test("WindowFrameHistory preserves original size across chained tiles and restores on Super+Down")
    func frameHistoryRestoresOriginalFrameCorrectly() {
        let history = WindowFrameHistory()
        let visible = CGRect(x: 0, y: 25, width: 1440, height: 815)
        let original = CGRect(x: 180, y: 120, width: 900, height: 600)
        let leftHalf = WindowTilingGeometry.targetRect(for: .leftHalf, in: visible)
        let maximized = WindowTilingGeometry.targetRect(for: .maximize, in: visible)

        // 1. Tile normal window to Left Half -> saves original frame
        history.willTile(windowID: 42, currentFrame: original, to: leftHalf)

        // 2. Chain directly to Maximize -> must NOT overwrite original with leftHalf
        history.willTile(windowID: 42, currentFrame: leftHalf, to: maximized)

        // 3. Super+Down restores exact original frame
        let restored = history.consumeRestoreFrame(for: 42, currentFrame: maximized, visibleAXRect: visible)
        #expect(restored == original)

        // 4. Subsequent Super+Down on already-restored small window returns nil
        let secondRestore = history.consumeRestoreFrame(for: 42, currentFrame: original, visibleAXRect: visible)
        #expect(secondRestore == nil)

        // 5. Super+Down on a previously untracked maximized window falls back to centered floating rect
        let fallback = history.consumeRestoreFrame(for: 99, currentFrame: maximized, visibleAXRect: visible)
        #expect(fallback != nil)
        #expect(fallback!.width < visible.width)
        #expect(fallback!.height < visible.height)
    }

    @Test("Default settings match preferred GNOME defaults")
    func defaultAppearancePreferences() {
        let prefs = makePreferences()
        #expect(prefs.triggerModifier == .option)
        #expect(prefs.alsoInterceptCommandTab == true)
        #expect(prefs.initialAppSelection == .firstApp)
        #expect(prefs.previewTrayBehavior == .manual)
        #expect(prefs.showTrayForSingleWindow == true)
        #expect(prefs.includeMinimizedWindows == true)
        #expect(prefs.includeOtherSpacesWindows == false)
        #expect(prefs.showAppsWithoutWindows == false)
        #expect(prefs.mouseInteractionEnabled == false)
        #expect(prefs.appearance == .classicGnome)
        #expect(prefs.screenMode == .activeScreen)
        #expect(prefs.showWindowCountBadge == true)
        #expect(prefs.appIconSize == 76)
        #expect(prefs.thumbnailMaxWidth == 400)
        #expect(prefs.windowTilingEnabled == true)
        #expect(prefs.superTilingModifier == .option)
        #expect(prefs.thirdsTilingModifier == .option)
        #expect(prefs.tilingGap == 0)
        #expect(prefs.scrollReverserEnabled == true)
        #expect(prefs.reverseMouseScroll == true)
        #expect(prefs.reverseTrackpadScroll == false)
        // Keyboard layout & modifier remapping stay opt-in (OFF) by default
        #expect(prefs.autoActivateAltGrWEur == false)
        #expect(prefs.enforceAltGrWEurAcrossApps == false)
        #expect(prefs.reserveRightOptionForAltGr == false)
        #expect(prefs.externalKeyboardLinuxModifiers == false)
        #expect(prefs.macBookKeyboardLinuxModifiers == false)
        #expect(prefs.macBookCopyPasteKey == .control)
    }

    @MainActor
    @Test("Instant window discovery completes rapidly without blocking AX IPC")
    func instantDiscoveryLatencyIsLow() {
        let prefs = makePreferences()
        let mru = MRUTracker()
        let cache = ThumbnailCache()
        let discovery = WindowDiscovery(mruTracker: mru, thumbnailCache: cache)

        // First call populates the icon cache; second call reflects steady-state Alt+Tab latency.
        _ = discovery.discoverAppGroupsInstant(preferences: prefs)

        let start = CFAbsoluteTimeGetCurrent()
        _ = discovery.discoverAppGroupsInstant(preferences: prefs)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0

        print("Steady-state discoverAppGroupsInstant latency: \(String(format: "%.2f", elapsedMs)) ms")
        #expect(elapsedMs < 50.0, "Instant discovery must avoid blocking AX IPC")
    }

    @Test("Switcher ignores mouse hover and clicks by default")
    func switcherIgnoresMouseByDefault() {
        let prefs = makePreferences()
        let controller = SwitcherController(preferences: prefs)
        controller.openWithApps(makeSampleApps(), mode: .apps, reverse: false, sticky: false)

        #expect(controller.state.selectedAppIndex == 0)
        #expect(controller.state.selectedWindowIndex == 0)
        #expect(controller.state.focusLevel == .apps)

        // Hovering and clicking apps or windows must be complete no-ops when mouse interaction is disabled.
        controller.selectAppByHover(index: 2)
        controller.selectWindowByHover(index: 1)
        controller.activateAppByClick(index: 1)
        controller.activateWindowByClick(index: 2)

        #expect(controller.state.isVisible == true)
        #expect(controller.state.selectedAppIndex == 0)
        #expect(controller.state.selectedWindowIndex == 0)
        #expect(controller.state.focusLevel == .apps)
    }

    @Test("Ordered-out hidden ghost windows are excluded while verified other-Space windows are kept")
    func offscreenGhostWindowsAreFilteredOut() {
        let verifiedSpace2Window: CGWindowID = 52140
        let teamsHiddenGhostWindow: CGWindowID = 52144
        let everOnscreen: Set<CGWindowID> = [verifiedSpace2Window]

        // Hidden/ordered-out ghost window (never onscreen, not fullscreen) must be excluded.
        #expect(!WindowDiscovery.shouldIncludeOffscreenWindow(
            windowID: teamsHiddenGhostWindow,
            includeOtherSpaces: true,
            isFullscreen: false,
            everOnscreenIDs: everOnscreen
        ))

        // Genuine window previously seen onscreen on another Space must be included when enabled.
        #expect(WindowDiscovery.shouldIncludeOffscreenWindow(
            windowID: verifiedSpace2Window,
            includeOtherSpaces: true,
            isFullscreen: false,
            everOnscreenIDs: everOnscreen
        ))

        // Native macOS Full Screen Space window is included even if not yet visited.
        #expect(WindowDiscovery.shouldIncludeOffscreenWindow(
            windowID: 77777,
            includeOtherSpaces: true,
            isFullscreen: true,
            everOnscreenIDs: everOnscreen
        ))

        // Respects user setting when includeOtherSpaces is disabled.
        #expect(!WindowDiscovery.shouldIncludeOffscreenWindow(
            windowID: verifiedSpace2Window,
            includeOtherSpaces: false,
            isFullscreen: true,
            everOnscreenIDs: everOnscreen
        ))
    }

    @Test("ScrollReverser classifies mouse vs trackpad accurately and reverses CGEvent deltas in-place")
    func scrollReverserClassificationAndDeltaReversal() throws {
        // 1. Device classification
        #expect(ScrollReverserConfig.classify(isContinuous: false, scrollPhase: 0, momentumPhase: 0) == .mouse)
        #expect(ScrollReverserConfig.classify(isContinuous: true, scrollPhase: 0, momentumPhase: 0) == .mouse)
        #expect(ScrollReverserConfig.classify(isContinuous: true, scrollPhase: 2, momentumPhase: 0) == .trackpad)
        #expect(ScrollReverserConfig.classify(isContinuous: true, scrollPhase: 0, momentumPhase: 2) == .trackpad)

        // 2. Default preference checks (Scroll Reverser enabled for mouse by default)
        let prefs = makePreferences()
        #expect(prefs.scrollReverserEnabled == true)
        #expect(prefs.reverseMouseScroll == true)
        #expect(prefs.reverseTrackpadScroll == false)
        #expect(prefs.reverseVerticalScroll == true)
        #expect(prefs.reverseHorizontalScroll == false)

        let mouseOnlyCfg = ScrollReverserConfig(preferences: prefs)
        #expect(mouseOnlyCfg.shouldReverse(device: .mouse))
        #expect(!mouseOnlyCfg.shouldReverse(device: .trackpad))

        prefs.scrollReverserEnabled = false
        let disabledCfg = ScrollReverserConfig(preferences: prefs)
        #expect(!disabledCfg.shouldReverse(device: .mouse))
        #expect(!disabledCfg.shouldReverse(device: .trackpad))

        prefs.scrollReverserEnabled = true
        prefs.reverseMouseScroll = false
        prefs.reverseTrackpadScroll = true
        let trackpadOnlyCfg = ScrollReverserConfig(preferences: prefs)
        #expect(!trackpadOnlyCfg.shouldReverse(device: .mouse))
        #expect(trackpadOnlyCfg.shouldReverse(device: .trackpad))

        // 3. In-place CGEvent scroll delta reversal preserves smooth pixel precision
        let scrollEvent = try #require(CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: 3,
            wheel2: -2,
            wheel3: 0
        ))
        scrollEvent.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 3)
        scrollEvent.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 12.5)
        scrollEvent.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 14)
        scrollEvent.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -2)
        scrollEvent.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -8.25)
        scrollEvent.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -9)

        // Reverse vertical only
        ScrollReverser.reverseDeltas(in: scrollEvent, reverseVertical: true, reverseHorizontal: false)
        #expect(scrollEvent.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -3)
        #expect(abs(scrollEvent.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) - (-12.5)) < 0.01)
        #expect(scrollEvent.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -14)
        // Horizontal unchanged
        #expect(scrollEvent.getIntegerValueField(.scrollWheelEventDeltaAxis2) == -2)
        #expect(scrollEvent.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == -9)

        // Reverse horizontal only
        ScrollReverser.reverseDeltas(in: scrollEvent, reverseVertical: false, reverseHorizontal: true)
        #expect(scrollEvent.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 2)
        #expect(abs(scrollEvent.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2) - 8.25) < 0.01)
        #expect(scrollEvent.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == 9)
    }

    @MainActor
    @Test("KeyboardLayoutManager matches AltGr WEur and distinguishes Right Option (AltGr) from Left Option")
    func altGrWEurMatchingAndRightOptionDetection() throws {
        // Input source matching
        #expect(KeyboardLayoutManager.matchesAltGrWEur(id: "org.unknown.keylayout.AltGrWEurv16", localizedName: "AltGr WEur v1.6"))
        #expect(KeyboardLayoutManager.matchesAltGrWEur(id: "custom.id", localizedName: "AltGr WEur v1.6"))
        #expect(!KeyboardLayoutManager.matchesAltGrWEur(id: "org.unknown.keylayout.AltGrWEurv15", localizedName: "AltGr WEur v1.5"))
        #expect(!KeyboardLayoutManager.matchesAltGrWEur(id: "com.apple.keylayout.US", localizedName: "U.S."))

        // Right Option (AltGr) device bit detection
        let leftOnly = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x00000020)
        let rightOnly = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x00000040)
        let bothOpt = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x00000020 | 0x00000040)
        #expect(!HotkeyManager.isRightOptionOnly(flags: leftOnly))
        #expect(HotkeyManager.isRightOptionOnly(flags: rightOnly))
        #expect(!HotkeyManager.isRightOptionOnly(flags: bothOpt))

        // Isolated install/uninstall file handling using a temporary directory
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("gnometab-kb-test-\(UUID().uuidString)")
        let fakeSystemDir = tempRoot.appendingPathComponent("system", isDirectory: true)
        let fakeUserDir = tempRoot.appendingPathComponent("user", isDirectory: true)
        let fakeSourceLayout = tempRoot.appendingPathComponent("altgr-weur-v1.6.keylayout")
        let fakeSourceIcon = tempRoot.appendingPathComponent("altgr-weur-v1.6.icns")
        try FileManager.default.createDirectory(at: fakeSystemDir, withIntermediateDirectories: true)
        try Data("<keyboard name=\"AltGr WEur v1.6\"/>".utf8).write(to: fakeSourceLayout)
        try Data([0x69, 0x63, 0x6E, 0x73]).write(to: fakeSourceIcon)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let manager = KeyboardLayoutManager(userLayoutsDir: fakeUserDir, systemLayoutsDir: fakeSystemDir)
        #expect(!manager.status.isInstalledInUser)

        _ = manager.installAndActivate(
            sourceLayoutURL: fakeSourceLayout,
            sourceIconURL: fakeSourceIcon,
            registerWithSystem: false
        )
        #expect(FileManager.default.fileExists(atPath: fakeUserDir.appendingPathComponent("altgr-weur-v1.6.keylayout").path))
        #expect(FileManager.default.fileExists(atPath: fakeUserDir.appendingPathComponent("altgr-weur-v1.6.icns").path))
        #expect(manager.status.isInstalledInUser)

        #expect(manager.uninstallUserLayout())
        #expect(!FileManager.default.fileExists(atPath: fakeUserDir.appendingPathComponent("altgr-weur-v1.6.keylayout").path))
        #expect(!manager.status.isInstalledInUser)
    }

    @Test("HIToolboxLayoutUpdater promotes AltGr WEur to macOS default while preserving non-keyboard input methods")
    func hiToolboxDefaultLayoutPromotion() {
        let existingEnabled: [[String: Any]] = [
            ["InputSourceKind": "Keyboard Layout", "KeyboardLayout ID": 15000, "KeyboardLayout Name": "USInternational-PC"],
            ["InputSourceKind": "Non Keyboard Input Method", "Bundle ID": "com.apple.CharacterPaletteIM"],
            ["InputSourceKind": "Non Keyboard Input Method", "Bundle ID": "com.apple.PressAndHold"]
        ]

        #expect(!HIToolboxLayoutUpdater.isDefaultLayout(in: existingEnabled))

        // Promote as #1 default while keeping USInternational-PC as secondary
        let promoted = HIToolboxLayoutUpdater.updatedEnabledSources(from: existingEnabled, disableOtherLayouts: false)
        #expect(HIToolboxLayoutUpdater.isDefaultLayout(in: promoted))
        #expect(promoted.count == 4)
        #expect((promoted[0]["KeyboardLayout ID"] as? Int) == -19906)
        #expect((promoted[1]["KeyboardLayout ID"] as? Int) == 15000)

        // Sole layout mode drops other keyboard layouts while keeping non-keyboard input methods
        let sole = HIToolboxLayoutUpdater.updatedEnabledSources(from: existingEnabled, disableOtherLayouts: true)
        #expect(HIToolboxLayoutUpdater.isDefaultLayout(in: sole))
        #expect(sole.count == 3)
        #expect(sole.filter(HIToolboxLayoutUpdater.isKeyboardLayoutEntry).count == 1)

        // Selected sources replaces only the Keyboard Layout entry
        let existingSelected: [[String: Any]] = [
            ["InputSourceKind": "Non Keyboard Input Method", "Bundle ID": "com.apple.PressAndHold"],
            ["InputSourceKind": "Keyboard Layout", "KeyboardLayout ID": 15000, "KeyboardLayout Name": "USInternational-PC"]
        ]
        let updatedSelected = HIToolboxLayoutUpdater.updatedSelectedSources(from: existingSelected)
        #expect(updatedSelected.count == 2)
        #expect(updatedSelected.contains { HIToolboxLayoutUpdater.isAltGrEntry($0) })
        #expect(updatedSelected.contains { ($0["Bundle ID"] as? String) == "com.apple.PressAndHold" })
    }

    @Test("Bundled AltGr WEur v1.6 keylayout maps Option+S to ß, Shift+Option+S to ẞ, and keeps Option+8 as ß")
    func bundledKeylayoutMapsOptionSToSharpS() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let layoutURL = repoRoot.appendingPathComponent("Resources/KeyboardLayouts/altgr-weur.keylayout")
        let xml = try String(contentsOf: layoutURL, encoding: .utf8)

        #expect(xml.contains(#"id="-19906" name="AltGr WEur v1.6""#))

        // Verify keyMap index="3" (Option) has S (code 1) -> ß and 8 (code 28) -> ß
        let opt3Start = try #require(xml.range(of: #"<keyMap index="3">"#))
        let opt3End = try #require(xml[opt3Start.lowerBound...].range(of: "</keyMap>"))
        let opt3 = String(xml[opt3Start.lowerBound..<opt3End.upperBound])
        #expect(opt3.contains(#"<key code="1" output="ß"/>"#))
        #expect(opt3.contains(#"<key code="28" output="ß"/>"#))

        // Verify keyMap index="4" (Shift+Option) has S (code 1) -> ẞ
        let opt4Start = try #require(xml.range(of: #"<keyMap index="4">"#))
        let opt4End = try #require(xml[opt4Start.lowerBound...].range(of: "</keyMap>"))
        let opt4 = String(xml[opt4Start.lowerBound..<opt4End.upperBound])
        #expect(opt4.contains(#"<key code="1" output="ẞ"/>"#))
    }

    @Test("ModifierRemapper generates valid HID mappings for External and MacBook keyboards")
    func modifierRemapperMappingsAndPayloads() throws {
        // External keyboard: Left Ctrl -> Command, Super -> Control, Right Ctrl <-> Command
        let ext = ModifierRemapper.externalKeyboardMappings
        #expect(ext.contains(HIDKeyMappingPair(src: HIDModifierUsage.leftControl, dst: HIDModifierUsage.leftCommand)))
        #expect(ext.contains(HIDKeyMappingPair(src: HIDModifierUsage.leftCommand, dst: HIDModifierUsage.leftControl)))
        #expect(!ext.contains { $0.src == HIDModifierUsage.leftOption })

        // Built-in MacBook keyboard: Fn -> Command, Control -> Fn, Option -> Control, Command -> Option (Alt beside Space)
        let mac = ModifierRemapper.macBookKeyboardMappings
        #expect(mac.contains(HIDKeyMappingPair(src: HIDModifierUsage.appleFn, dst: HIDModifierUsage.leftCommand)))
        #expect(mac.contains(HIDKeyMappingPair(src: HIDModifierUsage.leftControl, dst: HIDModifierUsage.appleFn)))
        #expect(mac.contains(HIDKeyMappingPair(src: HIDModifierUsage.leftOption, dst: HIDModifierUsage.leftControl)))
        #expect(mac.contains(HIDKeyMappingPair(src: HIDModifierUsage.leftCommand, dst: HIDModifierUsage.leftOption)))

        // JSON payload must be valid JSON parseable by hidutil
        let macPayload = ModifierRemapper.hidutilJSONPayload(for: mac)
        let macObj = try JSONSerialization.jsonObject(with: Data(macPayload.utf8)) as? [String: Any]
        let list = try #require(macObj?["UserKeyMapping"] as? [[String: Any]])
        #expect(list.count == 4)

        let emptyPayload = ModifierRemapper.hidutilJSONPayload(for: [])
        #expect(emptyPayload == #"{"UserKeyMapping":[]}"#)
    }

    @Test("ModifierRemapper composes against active macOS System Settings swaps without double-swapping")
    func modifierRemapperCompensatesSystemModifierSwaps() {
        // Helper simulating macOS HID pipeline: System Settings (S) runs first, then UserKeyMapping (U) runs second.
        func simulate(physical: UInt64, system: [HIDKeyMappingPair], user: [HIDKeyMappingPair]) -> UInt64 {
            let afterSys = system.first(where: { $0.src == physical })?.dst ?? physical
            return user.first(where: { $0.src == afterSys })?.dst ?? afterSys
        }

        let sysCtrlCmdSwap: [HIDKeyMappingPair] = [
            HIDKeyMappingPair(src: HIDModifierUsage.leftCommand, dst: HIDModifierUsage.leftControl),
            HIDKeyMappingPair(src: HIDModifierUsage.leftControl, dst: HIDModifierUsage.leftCommand),
            HIDKeyMappingPair(src: HIDModifierUsage.rightCommand, dst: HIDModifierUsage.rightControl),
            HIDKeyMappingPair(src: HIDModifierUsage.rightControl, dst: HIDModifierUsage.rightCommand)
        ]

        // 1. Built-in MacBook WITH existing System Settings Ctrl<->Cmd swap:
        let macUser = ModifierRemapper.composeUserKeyMapping(
            desired: ModifierRemapper.macBookKeyboardMappings,
            systemPairs: sysCtrlCmdSwap
        )
        #expect(simulate(physical: HIDModifierUsage.appleFn, system: sysCtrlCmdSwap, user: macUser) == HIDModifierUsage.leftCommand)
        #expect(simulate(physical: HIDModifierUsage.leftControl, system: sysCtrlCmdSwap, user: macUser) == HIDModifierUsage.appleFn)
        #expect(simulate(physical: HIDModifierUsage.leftOption, system: sysCtrlCmdSwap, user: macUser) == HIDModifierUsage.leftControl)
        #expect(simulate(physical: HIDModifierUsage.leftCommand, system: sysCtrlCmdSwap, user: macUser) == HIDModifierUsage.leftOption)

        // 2. Built-in MacBook WITHOUT System Settings swap:
        let macClean = ModifierRemapper.composeUserKeyMapping(
            desired: ModifierRemapper.macBookKeyboardMappings,
            systemPairs: []
        )
        #expect(simulate(physical: HIDModifierUsage.appleFn, system: [], user: macClean) == HIDModifierUsage.leftCommand)
        #expect(simulate(physical: HIDModifierUsage.leftControl, system: [], user: macClean) == HIDModifierUsage.appleFn)
        #expect(simulate(physical: HIDModifierUsage.leftOption, system: [], user: macClean) == HIDModifierUsage.leftControl)
        #expect(simulate(physical: HIDModifierUsage.leftCommand, system: [], user: macClean) == HIDModifierUsage.leftOption)

        // 3. External keyboard WITH existing System Settings Ctrl<->Cmd swap: must emit empty U (zero double-swap!)
        let extSwapped = ModifierRemapper.composeUserKeyMapping(
            desired: ModifierRemapper.externalKeyboardMappings,
            systemPairs: sysCtrlCmdSwap
        )
        #expect(extSwapped.isEmpty)
        #expect(simulate(physical: HIDModifierUsage.leftControl, system: sysCtrlCmdSwap, user: extSwapped) == HIDModifierUsage.leftCommand)
        #expect(simulate(physical: HIDModifierUsage.leftCommand, system: sysCtrlCmdSwap, user: extSwapped) == HIDModifierUsage.leftControl)
        #expect(simulate(physical: HIDModifierUsage.leftOption, system: sysCtrlCmdSwap, user: extSwapped) == HIDModifierUsage.leftOption)

        // 4. Brand-new external keyboard WITHOUT System Settings swap:
        let extClean = ModifierRemapper.composeUserKeyMapping(
            desired: ModifierRemapper.externalKeyboardMappings,
            systemPairs: []
        )
        #expect(extClean.count == 4)
        #expect(simulate(physical: HIDModifierUsage.leftControl, system: [], user: extClean) == HIDModifierUsage.leftCommand)
        #expect(simulate(physical: HIDModifierUsage.leftCommand, system: [], user: extClean) == HIDModifierUsage.leftControl)

        // 5. Built-in MacBook with Control selected as Copy/Paste key (both with and without System Settings swap):
        let macCtrlDesired = ModifierRemapper.macBookKeyboardMappings(copyPasteKey: .control)
        let macCtrlWithSys = ModifierRemapper.composeUserKeyMapping(desired: macCtrlDesired, systemPairs: sysCtrlCmdSwap)
        #expect(simulate(physical: HIDModifierUsage.appleFn, system: sysCtrlCmdSwap, user: macCtrlWithSys) == HIDModifierUsage.appleFn)
        #expect(simulate(physical: HIDModifierUsage.leftControl, system: sysCtrlCmdSwap, user: macCtrlWithSys) == HIDModifierUsage.leftCommand)
        #expect(simulate(physical: HIDModifierUsage.leftOption, system: sysCtrlCmdSwap, user: macCtrlWithSys) == HIDModifierUsage.leftControl)
        #expect(simulate(physical: HIDModifierUsage.leftCommand, system: sysCtrlCmdSwap, user: macCtrlWithSys) == HIDModifierUsage.leftOption)

        let macCtrlClean = ModifierRemapper.composeUserKeyMapping(desired: macCtrlDesired, systemPairs: [])
        #expect(simulate(physical: HIDModifierUsage.appleFn, system: [], user: macCtrlClean) == HIDModifierUsage.appleFn)
        #expect(simulate(physical: HIDModifierUsage.leftControl, system: [], user: macCtrlClean) == HIDModifierUsage.leftCommand)
        #expect(simulate(physical: HIDModifierUsage.leftOption, system: [], user: macCtrlClean) == HIDModifierUsage.leftControl)
        #expect(simulate(physical: HIDModifierUsage.leftCommand, system: [], user: macCtrlClean) == HIDModifierUsage.leftOption)

        // 6. External Bluetooth keyboard with zero/missing LocationID produces clean hidutil matching JSON:
        let btKB = ConnectedHIDKeyboard(
            registryID: 999,
            builtIn: false,
            vendorID: 0x046D,
            productID: 0xB35B,
            locationID: 0,
            productName: "MX Keys",
            systemModifierPairs: []
        )
        #expect(btKB.hidutilMatchJSON.contains(#""Built-In":false"#))
        #expect(btKB.hidutilMatchJSON.contains(#""VendorID":1133"#))
        #expect(!btKB.hidutilMatchJSON.contains("LocationID"))

        // 7. Hot-plug / wake race regression: when live IORegistry pairs are still empty on attach,
        // effectiveSystemModifierPairs falls back to persisted CFPreferences pairs so external keyboards never double-swap.
        let effectiveDuringHotplug = ModifierRemapper.effectiveSystemModifierPairs(
            livePairs: [],
            persistedPairs: sysCtrlCmdSwap
        )
        let extHotplugComposed = ModifierRemapper.composeUserKeyMapping(
            desired: ModifierRemapper.externalKeyboardMappings,
            systemPairs: effectiveDuringHotplug
        )
        #expect(extHotplugComposed.isEmpty)
        #expect(simulate(physical: HIDModifierUsage.leftControl, system: sysCtrlCmdSwap, user: extHotplugComposed) == HIDModifierUsage.leftCommand)
        #expect(simulate(physical: HIDModifierUsage.leftCommand, system: sysCtrlCmdSwap, user: extHotplugComposed) == HIDModifierUsage.leftControl)

        // When live IORegistry pairs are present, they take precedence over persisted pairs.
        let customLive = [HIDKeyMappingPair(src: HIDModifierUsage.leftOption, dst: HIDModifierUsage.leftCommand)]
        #expect(ModifierRemapper.effectiveSystemModifierPairs(livePairs: customLive, persistedPairs: sysCtrlCmdSwap) == customLive)

        // 8. Order-independent UserKeyMapping drift detection:
        #expect(ModifierRemapper.mappingsMatch(
            [
                HIDKeyMappingPair(src: HIDModifierUsage.leftOption, dst: HIDModifierUsage.leftControl),
                HIDKeyMappingPair(src: HIDModifierUsage.leftControl, dst: HIDModifierUsage.leftOption)
            ],
            [
                HIDKeyMappingPair(src: HIDModifierUsage.leftControl, dst: HIDModifierUsage.leftOption),
                HIDKeyMappingPair(src: HIDModifierUsage.leftOption, dst: HIDModifierUsage.leftControl)
            ]
        ))
        #expect(!ModifierRemapper.mappingsMatch(sysCtrlCmdSwap, []))
    }

    @Test("SkyLightWindowFocus resolves symbols and builds valid 248-byte single-window focus event records")
    func skyLightSingleWindowFocusRecordAndAvailability() {
        #expect(SkyLightWindowFocus.isAvailable)
        #expect(SkyLightWindowFocus.modeUserGenerated == 0x200)

        let wid: CGWindowID = 0x12345678
        let down = SkyLightWindowFocus.buildKeyWindowEventRecord(windowID: wid, eventKind: 0x01)
        let up = SkyLightWindowFocus.buildKeyWindowEventRecord(windowID: wid, eventKind: 0x02)

        #expect(down.count == 0xf8)
        #expect(down[0x04] == 0xf8)
        #expect(down[0x08] == 0x01)
        #expect(up[0x08] == 0x02)
        #expect(down[0x3a] == 0x10)
        for i in 0x20..<0x30 {
            #expect(down[i] == 0xff)
        }
        // Little-endian CGWindowID at offset 0x3c..0x3f
        #expect(down[0x3c] == 0x78)
        #expect(down[0x3d] == 0x56)
        #expect(down[0x3e] == 0x34)
        #expect(down[0x3f] == 0x12)
    }
}
