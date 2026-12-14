import AppKit
import Combine
import SwiftUI

/// Main macOS application delegate managing the menu bar item, global hotkeys, overlay panel, and settings window.
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = PreferencesStore.shared
    private let permissions = PermissionsManager.shared
    private let keyboardLayout = KeyboardLayoutManager.shared
    private lazy var modifierRemapper = ModifierRemapper(preferences: preferences)
    private lazy var controller = SwitcherController(preferences: preferences, permissions: permissions)

    private var hotkeyManager: HotkeyManager?
    private lazy var scrollReverser = ScrollReverser(preferences: preferences)
    private var switcherPanel: SwitcherPanel?
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()
    private var appSwitchLayoutObserver: NSObjectProtocol?

    private var shortcutStatusMenuItem: NSMenuItem?
    private var tilingToggleMenuItem: NSMenuItem?
    private var scrollReverserToggleMenuItem: NSMenuItem?
    private var altGrLayoutMenuItem: NSMenuItem?
    private var permissionStatusMenuItem: NSMenuItem?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupOverlayPanel()
        setupControllerCallbacks()
        setupStatusBar()
        setupHotkeyManager()

        controller.startTracking()
        modifierRemapper.startMonitoring()

        permissions.onAccessibilityGranted = { [weak self] in
            guard let self else { return }
            self.hotkeyManager?.start()
            self.scrollReverser.syncWithPreferences()
            self.controller.mruTracker.refreshAccessibilityObserver()
            self.controller.discovery.warmCacheAsync()
            self.updateStatusMenu()
        }

        permissions.onScreenRecordingGranted = { [weak self] in
            self?.controller.prewarmVisibleThumbnails()
            self?.updateStatusMenu()
        }

        permissions.startMonitoring()

        if permissions.hasAccessibility {
            hotkeyManager?.start()
            scrollReverser.syncWithPreferences()
        } else {
            // Open Settings -> Permissions cleanly on first launch so the user can grant Accessibility in one click.
            openSettingsWindow()
        }

        preferences.$mouseInteractionEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                self?.switcherPanel?.setMouseInteractionEnabled(enabled)
            }
            .store(in: &cancellables)

        preferences.$scrollReverserEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.scrollReverser.syncWithPreferences()
                self?.updateStatusMenu()
            }
            .store(in: &cancellables)

        preferences.$externalKeyboardLinuxModifiers
            .combineLatest(preferences.$macBookKeyboardLinuxModifiers, preferences.$macBookCopyPasteKey)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _, _ in
                self?.modifierRemapper.applyCurrentPreferences(clearDisabled: true)
            }
            .store(in: &cancellables)

        keyboardLayout.$status
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusMenu()
            }
            .store(in: &cancellables)

        if preferences.autoActivateAltGrWEur {
            keyboardLayout.installAndActivate()
        }

        appSwitchLayoutObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.preferences.enforceAltGrWEurAcrossApps else { return }
            self.keyboardLayout.ensureActiveIfNeeded()
        }

        preferences.$triggerModifier
            .combineLatest(preferences.$alsoInterceptCommandTab, preferences.$windowTilingEnabled)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _, _ in
                self?.updateStatusMenu()
            }
            .store(in: &cancellables)
    }

    public func applicationWillTerminate(_ notification: Notification) {
        if let obs = appSwitchLayoutObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            appSwitchLayoutObserver = nil
        }
        hotkeyManager?.stop()
        scrollReverser.stop()
        modifierRemapper.stopMonitoring()
        controller.stopTracking()
        permissions.stopMonitoring()
    }

    private func setupOverlayPanel() {
        let overlayView = SwitcherOverlayView(
            state: controller.state,
            preferences: preferences,
            onHoverApp: { [weak self] idx in self?.controller.selectAppByHover(index: idx) },
            onClickApp: { [weak self] idx in self?.controller.activateAppByClick(index: idx) },
            onHoverWindow: { [weak self] idx in self?.controller.selectWindowByHover(index: idx) },
            onClickWindow: { [weak self] idx in self?.controller.activateWindowByClick(index: idx) },
            onDismiss: { [weak self] in self?.controller.cancel() },
            onOpenPermissions: { [weak self] in
                self?.controller.cancel()
                self?.openSettingsWindow()
            }
        )
        let panel = SwitcherPanel(rootView: overlayView)
        panel.setMouseInteractionEnabled(preferences.mouseInteractionEnabled)
        switcherPanel = panel
    }

    private func setupControllerCallbacks() {
        controller.onShowOverlay = { [weak self] screen in
            self?.switcherPanel?.show(on: screen)
        }
        controller.onHideOverlay = { [weak self] in
            self?.switcherPanel?.hideOverlay()
        }
        controller.onSessionEnded = { [weak self] in
            self?.hotkeyManager?.clearActiveSession()
        }
    }

    private func setupHotkeyManager() {
        hotkeyManager = HotkeyManager(
            preferences: preferences,
            isSwitcherOpen: { [weak self] in self?.controller.state.isVisible ?? false },
            isStickyMode: { [weak self] in self?.controller.state.isStickyMode ?? false },
            onAction: { [weak self] action in
                self?.controller.handle(action)
            }
        )
    }

    private func setupStatusBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = AppIconGenerator.menuBarIcon()
            button.toolTip = "GnomeTab — GNOME-style Application Switcher"
        }

        let menu = NSMenu()

        let titleItem = NSMenuItem(title: "GnomeTab", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)

        let shortcutItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        shortcutItem.isEnabled = false
        self.shortcutStatusMenuItem = shortcutItem
        menu.addItem(shortcutItem)

        let permItem = NSMenuItem(title: "", action: #selector(openSettingsFromMenu), keyEquivalent: "")
        permItem.target = self
        self.permissionStatusMenuItem = permItem
        menu.addItem(permItem)

        menu.addItem(.separator())

        let showSwitcherItem = NSMenuItem(title: "Show Switcher", action: #selector(showSwitcherFromMenu), keyEquivalent: "")
        showSwitcherItem.target = self
        menu.addItem(showSwitcherItem)

        // Quick Trigger Modifier submenu for instant switching between Option+Tab and Command+Tab.
        let triggerSubmenuItem = NSMenuItem(title: "Shortcut Key", action: nil, keyEquivalent: "")
        let triggerMenu = NSMenu()
        for mod in TriggerModifier.allCases {
            let modItem = NSMenuItem(title: "\(mod.displayName) + Tab", action: #selector(selectTriggerModifier(_:)), keyEquivalent: "")
            modItem.target = self
            modItem.representedObject = mod.rawValue
            triggerMenu.addItem(modItem)
        }
        triggerSubmenuItem.submenu = triggerMenu
        menu.addItem(triggerSubmenuItem)

        let tilingToggle = NSMenuItem(title: "Window Tiling Shortcuts", action: #selector(toggleWindowTiling), keyEquivalent: "")
        tilingToggle.target = self
        self.tilingToggleMenuItem = tilingToggle
        menu.addItem(tilingToggle)

        let scrollToggle = NSMenuItem(title: "Scroll Reverser (Mouse ≠ Trackpad)", action: #selector(toggleScrollReverser), keyEquivalent: "")
        scrollToggle.target = self
        self.scrollReverserToggleMenuItem = scrollToggle
        menu.addItem(scrollToggle)

        let altGrItem = NSMenuItem(title: "Keyboard: AltGr WEur v1.6", action: #selector(activateAltGrWEurFromMenu), keyEquivalent: "")
        altGrItem.target = self
        self.altGrLayoutMenuItem = altGrItem
        menu.addItem(altGrItem)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit GnomeTab", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
        updateStatusMenu()
    }

    private func updateStatusMenu() {
        let primary = "\(preferences.triggerModifier.symbol)+Tab"
        let secondary = preferences.alsoInterceptCommandTab && preferences.triggerModifier != .command ? " & ⌘+Tab" : ""
        shortcutStatusMenuItem?.title = "Shortcut: \(primary)\(secondary)  (\(preferences.triggerModifier.symbol)+` for windows)"

        if !permissions.hasAccessibility {
            permissionStatusMenuItem?.title = "⚠ Accessibility Permission Required…"
            permissionStatusMenuItem?.isHidden = false
        } else if !permissions.hasScreenRecording {
            permissionStatusMenuItem?.title = "Enable Screen Recording for Live Previews…"
            permissionStatusMenuItem?.isHidden = false
        } else {
            permissionStatusMenuItem?.isHidden = true
        }

        if let triggerMenu = statusItem?.menu?.item(withTitle: "Shortcut Key")?.submenu {
            for item in triggerMenu.items {
                let raw = item.representedObject as? String
                item.state = (raw == preferences.triggerModifier.rawValue) ? .on : .off
            }
        }

        tilingToggleMenuItem?.state = preferences.windowTilingEnabled ? .on : .off
        scrollReverserToggleMenuItem?.state = preferences.scrollReverserEnabled ? .on : .off
        altGrLayoutMenuItem?.state = keyboardLayout.status.isActiveAndDefault ? .on : .off
        altGrLayoutMenuItem?.title = keyboardLayout.status.isActiveAndDefault
            ? "Keyboard: AltGr WEur v1.6 (Default)"
            : (keyboardLayout.status.isInstalled
                ? "Set AltGr WEur v1.6 as Default"
                : "Install & Set AltGr WEur v1.6 Default")
    }

    @objc private func toggleWindowTiling() {
        preferences.windowTilingEnabled.toggle()
        updateStatusMenu()
    }

    @objc private func toggleScrollReverser() {
        preferences.scrollReverserEnabled.toggle()
        scrollReverser.syncWithPreferences()
        updateStatusMenu()
    }

    @objc private func activateAltGrWEurFromMenu() {
        keyboardLayout.installAndActivate()
        updateStatusMenu()
    }

    @objc private func showSwitcherFromMenu() {
        controller.openInteractivePreview()
    }

    @objc private func selectTriggerModifier(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let mod = TriggerModifier(rawValue: raw) {
            preferences.triggerModifier = mod
            updateStatusMenu()
        }
    }

    @objc private func openSettingsFromMenu() {
        openSettingsWindow()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    public func openSettingsWindow() {
        permissions.refresh()

        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let settingsView = SettingsView(
            preferences: preferences,
            permissions: permissions,
            keyboardLayout: keyboardLayout,
            modifierRemapper: modifierRemapper,
            onShowPreview: { [weak self] in
                self?.controller.openInteractivePreview()
            }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 630, height: 490),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "GnomeTab Settings"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: settingsView)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        self.settingsWindow = window
    }
}

public enum GnomeTabMain {
    public static func run() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
