import AppKit
import SwiftUI

/// Native macOS Settings window for GnomeTab (Shortcuts, Behavior, Appearance, Permissions).
public struct SettingsView: View {
    @ObservedObject public var preferences: PreferencesStore
    @ObservedObject public var permissions: PermissionsManager
    public var onShowPreview: () -> Void

    public init(
        preferences: PreferencesStore,
        permissions: PermissionsManager,
        onShowPreview: @escaping () -> Void
    ) {
        self.preferences = preferences
        self.permissions = permissions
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

            appearanceTab
                .tabItem {
                    Label("Appearance", systemImage: "paintbrush")
                }

            permissionsTab
                .tabItem {
                    Label("Permissions", systemImage: "lock.shield")
                }
        }
        .frame(width: 540, height: 440)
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

                VStack(alignment: .leading, spacing: 4) {
                    Text("Navigation Cheat Sheet")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    Text("\(preferences.triggerModifier.symbol)+Tab: Switch apps  •  \(preferences.triggerModifier.symbol)+` (or ↓): Cycle app windows  •  ←/→: Navigate  •  Q: Quit app  •  W: Close window  •  Esc: Cancel")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.top, 2)
            }

            Section("Window Preview Tray") {
                Picker("Expand window previews", selection: $preferences.previewTrayBehavior) {
                    ForEach(PreviewTrayBehavior.allCases) { behavior in
                        Text(behavior.displayName).tag(behavior)
                    }
                }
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
