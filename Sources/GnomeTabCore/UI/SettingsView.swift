import AppKit
import SwiftUI

/// Native macOS Settings window for GnomeTab (Shortcuts, Behavior, Appearance, Permissions).
public struct SettingsView: View {
    @ObservedObject public var preferences: PreferencesStore
    @ObservedObject public var permissions: PermissionsManager
    @ObservedObject public var keyboardLayout: KeyboardLayoutManager
    @ObservedObject public var modifierRemapper: ModifierRemapper
    public var onShowPreview: () -> Void

    public init(
        preferences: PreferencesStore,
        permissions: PermissionsManager,
        keyboardLayout: KeyboardLayoutManager = .shared,
        modifierRemapper: ModifierRemapper = .shared,
        onShowPreview: @escaping () -> Void
    ) {
        self.preferences = preferences
        self.permissions = permissions
        self.keyboardLayout = keyboardLayout
        self.modifierRemapper = modifierRemapper
        self.onShowPreview = onShowPreview
    }

    public var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("Shortcuts", systemImage: "command")
                }

            tilingTab
                .tabItem {
                    Label("Tiling", systemImage: "rectangle.split.3x1")
                }

            scrollingTab
                .tabItem {
                    Label("Scrolling", systemImage: "computermouse")
                }

            keyRemapTab
                .tabItem {
                    Label("Key Remap", systemImage: "keyboard.macwindow")
                }

            keyboardTab
                .tabItem {
                    Label("Layout", systemImage: "globe")
                }

            appearanceTab
                .tabItem {
                    Label("Appearance", systemImage: "paintbrush")
                }

            permissionsTab
                .tabItem {
                    Label("Permissions", systemImage: "lock.shield")
                }
        }
        .frame(width: 630, height: 490)
    }

    private var generalTab: some View {
        Form {
            Section("Activation Shortcut") {
                Picker("Primary Switcher Key", selection: $preferences.triggerModifier) {
                    ForEach(TriggerModifier.allCases) { mod in
                        Text("\(mod.displayName) + Tab").tag(mod)
                    }
                }

                if preferences.triggerModifier != .command {
                    Toggle("Also replace macOS Command (⌘) + Tab", isOn: $preferences.alsoInterceptCommandTab)
                }

                Picker("Initial cursor position", selection: $preferences.initialAppSelection) {
                    ForEach(InitialAppSelection.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Navigation Cheat Sheet")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    Text("\(preferences.triggerModifier.symbol)+Tab: Switch apps  •  \(preferences.triggerModifier.symbol)+~ / ` (or ↓): Cycle app windows  •  ←/→: Navigate  •  Q: Quit app  •  W: Close window  •  Esc: Cancel")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.top, 2)
            }

            Section("Window Preview Tray") {
                Picker("Window previews on open", selection: $preferences.previewTrayBehavior) {
                    ForEach(PreviewTrayBehavior.allCases) { behavior in
                        Text(behavior.displayName).tag(behavior)
                    }
                }

                Text("When hidden by default, pressing ↓ expands previews for the selected app and \(preferences.triggerModifier.symbol)+~ cycles only the current app's windows.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Toggle("Show preview tray for single-window apps", isOn: $preferences.showTrayForSingleWindow)
                Toggle("Include minimized windows", isOn: $preferences.includeMinimizedWindows)
                Toggle("Include windows from other Spaces", isOn: $preferences.includeOtherSpacesWindows)
                Toggle("Show running apps with no open windows", isOn: $preferences.showAppsWithoutWindows)
                Toggle("Allow mouse interaction (hover & click)", isOn: $preferences.mouseInteractionEnabled)
            }

            Section("Startup") {
                Toggle("Launch GnomeTab at login", isOn: Binding(
                    get: { preferences.launchAtLogin },
                    set: { preferences.setLaunchAtLogin($0) }
                ))
            }
        }
        .formStyle(.grouped)
        .padding(.bottom, 8)
    }

    private var tilingTab: some View {
        Form {
            Section("GNOME Window Tiling") {
                Toggle("Enable global window tiling shortcuts", isOn: $preferences.windowTilingEnabled)

                Picker("Halves / Maximize / Restore Modifier", selection: $preferences.superTilingModifier) {
                    ForEach(TilingModifier.allCases) { mod in
                        Text(mod.displayName).tag(mod)
                    }
                }
                .disabled(!preferences.windowTilingEnabled)

                Picker("Thirds Modifier (1 / 2 / 3)", selection: $preferences.thirdsTilingModifier) {
                    ForEach(TilingModifier.allCases) { mod in
                        Text(mod.displayName).tag(mod)
                    }
                }
                .disabled(!preferences.windowTilingEnabled)

                HStack {
                    Text("Window Gap")
                    Slider(value: $preferences.tilingGap, in: 0...16, step: 2)
                        .disabled(!preferences.windowTilingEnabled)
                    Text("\(Int(preferences.tilingGap)) pt")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }

            Section("Active Shortcuts") {
                shortcutRow("Left Half", "\(preferences.superTilingModifier.symbol) + ←")
                shortcutRow("Right Half", "\(preferences.superTilingModifier.symbol) + →")
                shortcutRow("Maximize (Fill Screen)", "\(preferences.superTilingModifier.symbol) + ↑")
                shortcutRow("Restore Original Size", "\(preferences.superTilingModifier.symbol) + ↓")
                shortcutRow("Left Third", "\(preferences.thirdsTilingModifier.symbol) + 1")
                shortcutRow("Middle Third", "\(preferences.thirdsTilingModifier.symbol) + 2")
                shortcutRow("Right Third", "\(preferences.thirdsTilingModifier.symbol) + 3")
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func shortcutRow(_ label: String, _ keys: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(keys)
                .font(.system(.callout, design: .monospaced))
                .foregroundColor(.secondary)
        }
    }

    private var scrollingTab: some View {
        let systemNatural = ScrollReverser.isSystemNaturalScrollingEnabled()
        let trackpadNatural = preferences.scrollReverserEnabled && preferences.reverseTrackpadScroll ? !systemNatural : systemNatural
        let mouseNatural = preferences.scrollReverserEnabled && preferences.reverseMouseScroll ? !systemNatural : systemNatural

        return Form {
            Section("Independent Mouse & Touchpad Scrolling") {
                Toggle("Enable Scroll Reverser", isOn: $preferences.scrollReverserEnabled)

                Text("Lets your trackpad (touchpad) and external mouse scroll in opposite directions — overcoming macOS's single shared Natural Scrolling toggle.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Devices to Reverse") {
                Toggle("Reverse Mouse scroll wheel", isOn: $preferences.reverseMouseScroll)
                    .disabled(!preferences.scrollReverserEnabled)

                Toggle("Reverse Trackpad (Touchpad)", isOn: $preferences.reverseTrackpadScroll)
                    .disabled(!preferences.scrollReverserEnabled)
            }

            Section("Axes") {
                Toggle("Reverse Vertical scrolling", isOn: $preferences.reverseVerticalScroll)
                    .disabled(!preferences.scrollReverserEnabled)

                Toggle("Reverse Horizontal scrolling", isOn: $preferences.reverseHorizontalScroll)
                    .disabled(!preferences.scrollReverserEnabled)
            }

            Section("Effective Direction") {
                HStack {
                    Text("macOS System Setting")
                    Spacer()
                    Text(systemNatural ? "Natural Scrolling ON" : "Natural Scrolling OFF")
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("Trackpad (Touchpad)")
                    Spacer()
                    Text(trackpadNatural ? "Natural" : "Traditional")
                        .fontWeight(.medium)
                }
                HStack {
                    Text("External Mouse")
                    Spacer()
                    Text(mouseNatural ? "Natural" : "Traditional")
                        .fontWeight(.medium)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var keyRemapTab: some View {
        Form {
            Section("External Keyboards (All Current & Future USB / Bluetooth)") {
                Toggle("Linux-style modifiers on all external keyboards", isOn: $preferences.externalKeyboardLinuxModifiers)

                shortcutRow("Left Ctrl  →  ⌘ Command", "Ctrl+C / V / X / A / Z")
                shortcutRow("Super (Win)  →  ⌃ Control", "Terminal ^C / ^D / ^R")
                shortcutRow("Left Alt  →  ⌥ Option (Alt)", "Alt+Tab / Tiling / AltGr")

                Text("Automatically detects and applies to every new USB or Bluetooth external keyboard connected in the future and after wake.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Built-in MacBook Keyboard") {
                Toggle("Linux-style modifiers on MacBook keyboard", isOn: $preferences.macBookKeyboardLinuxModifiers)

                Picker("Copy / Paste Key (⌘)", selection: $preferences.macBookCopyPasteKey) {
                    ForEach(MacBookCopyPasteKey.allCases) { key in
                        Text(key.displayName).tag(key)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!preferences.macBookKeyboardLinuxModifiers)

                if preferences.macBookCopyPasteKey == .fn {
                    shortcutRow("Fn (corner)  →  ⌘ Command", "Copy / Paste / Cut")
                    shortcutRow("Control (⌃)  →  🌐 Fn", "Fn / Globe key")
                } else {
                    shortcutRow("Fn (corner)  →  🌐 Fn", "Native Fn / Globe key")
                    shortcutRow("Control (⌃)  →  ⌘ Command", "Copy / Paste / Cut")
                }
                shortcutRow("Option (⌥)  →  ⌃ Control", "Terminal ^C (like Super)")
                shortcutRow("Command (by Space)  →  ⌥ Alt", "Alt+Tab / Tiling / AltGr")

                if preferences.macBookKeyboardLinuxModifiers && preferences.macBookCopyPasteKey == .fn && modifierRemapper.systemFnUsageType != 0 {
                    Text("Tip: Set System Settings → Keyboard → \"Press 🌐 key to\" → Do Nothing so tapping Fn doesn't open Emoji/Input popups.")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }

            if !modifierRemapper.connectedKeyboards.isEmpty {
                Section("Detected Keyboards") {
                    ForEach(modifierRemapper.connectedKeyboards) { kb in
                        HStack {
                            Image(systemName: kb.builtIn ? "laptopcomputer" : "keyboard")
                                .foregroundColor(.secondary)
                            Text(kb.productName)
                            Spacer()
                            Text(kb.builtIn ? "Built-in" : "External")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            if modifierRemapper.hasSystemModifierConflicts {
                Section("macOS System Modifier Keys Detected") {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundColor(.blue)
                        Text("Existing macOS System Settings modifier swaps were detected and are automatically compensated per keyboard so keys never double-swap.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("Re-sync") {
                            modifierRemapper.applyCurrentPreferences(clearDisabled: true)
                        }
                    }
                }
            }

            Section {
                HStack {
                    if let msg = modifierRemapper.lastStatusMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text("Independent of the AltGr WEur layout tab. Mappings clear immediately if disabled.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Reset All Key Remaps") {
                        modifierRemapper.resetAllRemappings()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            modifierRemapper.refreshDiagnostics()
        }
    }

    private var keyboardTab: some View {
        let status = keyboardLayout.status

        return Form {
            Section("AltGr WEur v1.6 Keyboard Layout") {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: status.isActiveAndDefault ? "checkmark.circle.fill" : (status.isSelected ? "exclamationmark.circle.fill" : (status.isInstalled ? "keyboard.fill" : "keyboard.badge.ellipsis")))
                        .font(.title2)
                        .foregroundColor(status.isActiveAndDefault ? .green : (status.isSelected ? .orange : (status.isInstalled ? .blue : .secondary)))

                    VStack(alignment: .leading, spacing: 3) {
                        Text("AltGr WEur v1.6")
                            .font(.headline)
                        Text(
                            status.isActiveAndDefault
                                ? "Active & macOS default layout (\(status.installLocationDescription))"
                                : (status.isSelected
                                    ? "Active now, but not macOS default • Click to promote as #1 default"
                                    : (status.isInstalled
                                        ? "Installed in \(status.installLocationDescription) • Current layout: \(status.currentLayoutName)"
                                        : "Bundled inside GnomeTab • Current layout: \(status.currentLayoutName)"))
                        )
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }

                    Spacer()

                    if status.isActiveAndDefault {
                        Text("Default")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.green)
                    } else {
                        Button(status.isSelected ? "Set as Default" : (status.isInstalled ? "Set as Default" : "Install & Set Default")) {
                            keyboardLayout.installAndActivate(disableOtherLayouts: false)
                        }
                    }
                }
                .padding(.vertical, 4)

                if let msg = keyboardLayout.lastFeedbackMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                HStack {
                    Button("Make Sole Default Layout") {
                        keyboardLayout.installAndActivate(disableOtherLayouts: true)
                    }
                    .help("Sets AltGr WEur v1.6 as default and disables other macOS keyboard layouts so apps never switch away.")

                    Button("Keyboard Settings") {
                        keyboardLayout.openKeyboardSettings()
                    }
                    Spacer()
                    if status.isInstalledInUser && !status.isInstalledInSystem {
                        Button("Remove", role: .destructive) {
                            keyboardLayout.uninstallUserLayout()
                        }
                    }
                    Button("Refresh") {
                        keyboardLayout.refresh()
                    }
                }
            }

            Section("Behavior") {
                Toggle("Activate & set AltGr WEur v1.6 as default at launch", isOn: $preferences.autoActivateAltGrWEur)
                Toggle("Keep AltGr WEur v1.6 active across all app switches", isOn: $preferences.enforceAltGrWEurAcrossApps)
                Toggle("Reserve Right Option (AltGr) for typing symbols (¡ ² ³ |)", isOn: $preferences.reserveRightOptionForAltGr)
                Text("Keeping it active across app switches prevents macOS's per-app input memory from reverting individual apps back to U.S. or other layouts.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Quick Reference (AltGr / Option Layer)") {
                shortcutRow("Umlauts (ä / ö / ü / ë / ï)", "⌥ + A / O / U / E / I")
                shortcutRow("German Eszett (ß / ẞ) & Euro (€)", "⌥ + S (or 8)   •   ⌥ + 5")
                shortcutRow("Accents (é / è / ç / ñ)", "⌥ + D / R / C / N")
                shortcutRow("Guillemets (« / ») & Powers (² / ³)", "⌥ + [ / ]   •   ⌥ + 2 / 3")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            keyboardLayout.refresh()
        }
    }

    private var appearanceTab: some View {
        Form {
            Section("Style") {
                Picker("Theme", selection: $preferences.appearance) {
                    ForEach(SwitcherAppearance.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }

                Picker("Display Position", selection: $preferences.screenMode) {
                    ForEach(SwitcherScreenMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Toggle("Show window count badge on app icons", isOn: $preferences.showWindowCountBadge)
            }

            Section("Sizing") {
                HStack {
                    Text("App Icon Size")
                    Slider(value: $preferences.appIconSize, in: 56...96, step: 4)
                    Text("\(Int(preferences.appIconSize)) pt")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }

                HStack {
                    Text("Thumbnail Width")
                    Slider(value: $preferences.thumbnailMaxWidth, in: 200...400, step: 10)
                    Text("\(Int(preferences.thumbnailMaxWidth)) pt")
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            }

            Section {
                HStack {
                    Button("Preview Switcher Now", action: onShowPreview)
                    Spacer()
                    Button("Reset Defaults") {
                        preferences.resetDefaults()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var permissionsTab: some View {
        Form {
            Section("Required for Global Alt+Tab & Window Control") {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: permissions.hasAccessibility ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundColor(permissions.hasAccessibility ? .green : .orange)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Accessibility")
                            .font(.headline)
                        Text("Allows intercepting \(preferences.triggerModifier.symbol)+Tab, discovering app windows, and raising individual windows.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    if permissions.hasAccessibility {
                        Text("Granted")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.green)
                    } else {
                        Button("Grant") {
                            permissions.requestAccessibility()
                            permissions.openAccessibilitySettings()
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Recommended for Live Window Thumbnails") {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: permissions.hasScreenRecording ? "checkmark.circle.fill" : "camera.viewfinder")
                        .font(.title2)
                        .foregroundColor(permissions.hasScreenRecording ? .green : .blue)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Screen Recording")
                            .font(.headline)
                        Text("Used exclusively via macOS ScreenCaptureKit to render live window preview thumbnails inside the bottom tray.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    if permissions.hasScreenRecording {
                        Text("Granted")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.green)
                    } else {
                        Button("Enable") {
                            permissions.requestScreenRecording()
                            permissions.openScreenRecordingSettings()
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Update Persistence (Code Signing)") {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: permissions.codeSigningStatus.isPersistentCertificate ? "checkmark.seal.fill" : "exclamationmark.shield.fill")
                        .font(.title2)
                        .foregroundColor(permissions.codeSigningStatus.isPersistentCertificate ? .green : .orange)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(
                            permissions.codeSigningStatus.isPersistentCertificate
                                ? "Signed with \(permissions.codeSigningStatus.authorityName ?? "Certificate")"
                                : "Ad-Hoc Signed (Permissions Reset on Update)"
                        )
                        .font(.headline)
                        Text(
                            permissions.codeSigningStatus.isPersistentCertificate
                                ? "macOS preserves Accessibility & Screen Recording permissions automatically across updates signed with this certificate."
                                : "Ad-hoc builds change binary hash on every update, causing macOS TCC to revoke permissions. Run ./Scripts/setup-signing-cert.sh once and rebuild with ./Scripts/build-app.sh release --install."
                        )
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                HStack {
                    Text("macOS may require restarting GnomeTab after enabling Screen Recording.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Refresh Status") {
                        permissions.refresh()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
