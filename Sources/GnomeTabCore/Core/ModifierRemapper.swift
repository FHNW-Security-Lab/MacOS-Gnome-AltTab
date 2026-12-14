import AppKit
import Combine
import Foundation
import IOKit
import IOKit.hid

/// Single HID key-to-key remapping pair compatible with macOS `UserKeyMapping` (`hidutil`).
public struct HIDKeyMappingPair: Equatable, Sendable {
    public let src: UInt64
    public let dst: UInt64

    public init(src: UInt64, dst: UInt64) {
        self.src = src
        self.dst = dst
    }

    public var dictionary: [String: UInt64] {
        [
            "HIDKeyboardModifierMappingSrc": src,
            "HIDKeyboardModifierMappingDst": dst
        ]
    }
}

/// Standard macOS IOKit HID usage codes (page << 32 | usage) for modifier & Fn remapping.
public enum HIDModifierUsage {
    public static let leftControl: UInt64  = 0x7000000E0
    public static let leftOption: UInt64   = 0x7000000E2
    public static let leftCommand: UInt64  = 0x7000000E3
    public static let rightControl: UInt64 = 0x7000000E4
    public static let rightOption: UInt64  = 0x7000000E6
    public static let rightCommand: UInt64 = 0x7000000E7
    public static let appleFn: UInt64      = 0xFF00000003
}

/// Manages per-keyboard macOS HID modifier remapping separately for External USB/Bluetooth keyboards
/// and the Built-in MacBook keyboard via Apple's official `hidutil` / IOKit HID `UserKeyMapping`.
/// Automatically re-applies when external keyboards are hot-plugged or after system wake.
public final class ModifierRemapper: ObservableObject {
    public static let shared = ModifierRemapper()

    @Published public private(set) var hasSystemModifierConflicts: Bool = false
    @Published public private(set) var systemFnUsageType: Int = 0
    @Published public private(set) var lastStatusMessage: String?

    /// Matching dictionary targeting ONLY external keyboards (USB & Bluetooth, excluding Apple internal keyboard).
    public static let externalKeyboardMatchJSON = #"{"Built-In":false,"DeviceUsagePage":1,"DeviceUsage":6}"#

    /// Matching dictionary targeting ONLY the built-in MacBook keyboard.
    public static let macBookKeyboardMatchJSON = #"{"Built-In":true,"DeviceUsagePage":1,"DeviceUsage":6}"#

    /// Linux-style External Keyboard mapping:
    /// - Physical Left Ctrl  -> Left Command (⌘) for standard Copy/Paste/Cut (Ctrl+C/V/X/A/Z)
    /// - Physical Super/Win  -> Left Control (⌃) for Terminal ^C/^D/^R
    /// - Physical Left Alt   -> unchanged Left Option/Alt (⌥) beside Space
    /// - Physical Right Ctrl <-> Right Command for symmetry
    public static let externalKeyboardMappings: [HIDKeyMappingPair] = [
        HIDKeyMappingPair(src: HIDModifierUsage.leftControl, dst: HIDModifierUsage.leftCommand),
        HIDKeyMappingPair(src: HIDModifierUsage.leftCommand, dst: HIDModifierUsage.leftControl),
        HIDKeyMappingPair(src: HIDModifierUsage.rightControl, dst: HIDModifierUsage.rightCommand),
        HIDKeyMappingPair(src: HIDModifierUsage.rightCommand, dst: HIDModifierUsage.rightControl)
    ]

    /// Linux-style Built-in MacBook Keyboard mapping (matching external PC layout left-to-right):
    /// - Physical Fn (corner)        -> Left Command (⌘) for Copy/Paste/Cut (same corner as PC Left Ctrl)
    /// - Physical Control (2nd)      -> Fn / Globe (🌐)
    /// - Physical Option (3rd)       -> Left Control (⌃) for Terminal ^C (matching PC Super)
    /// - Physical Command (by Space) -> Left Option / Alt (⌥) for Alt+Tab, Tiling & AltGr (matching PC Left Alt)
    public static let macBookKeyboardMappings: [HIDKeyMappingPair] = [
        HIDKeyMappingPair(src: HIDModifierUsage.appleFn, dst: HIDModifierUsage.leftCommand),
        HIDKeyMappingPair(src: HIDModifierUsage.leftControl, dst: HIDModifierUsage.appleFn),
        HIDKeyMappingPair(src: HIDModifierUsage.leftOption, dst: HIDModifierUsage.leftControl),
        HIDKeyMappingPair(src: HIDModifierUsage.leftCommand, dst: HIDModifierUsage.leftOption)
    ]

    private let preferences: PreferencesStore
    private let workQueue = DispatchQueue(label: "com.gnometab.modifier-remapper", qos: .userInitiated)
    private var hidManager: IOHIDManager?
    private var wakeObserver: NSObjectProtocol?
    private var hotplugDebounce: DispatchWorkItem?

    public init(preferences: PreferencesStore = .shared) {
        self.preferences = preferences
        refreshDiagnostics()
    }

    deinit {
        stopMonitoring()
    }

    /// Builds the exact JSON payload passed to `hidutil property --set`.
    public static func hidutilJSONPayload(for mappings: [HIDKeyMappingPair]) -> String {
        let items = mappings.map { pair in
            "{\"HIDKeyboardModifierMappingSrc\":\(pair.src),\"HIDKeyboardModifierMappingDst\":\(pair.dst)}"
        }
        return "{\"UserKeyMapping\":[\(items.joined(separator: ","))]}"
    }

    /// Starts hot-plug & wake monitoring and applies current modifier preferences if enabled.
    public func startMonitoring() {
        stopMonitoring()
        refreshDiagnostics()
        applyCurrentPreferences(clearDisabled: false)

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleReapply()
        }

        // Watch USB/Bluetooth keyboard attach events so newly plugged-in external keyboards get remapped automatically.
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matchDict: [String: Any] = [
            kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Keyboard
        ]
        IOHIDManagerSetDeviceMatching(manager, matchDict as CFDictionary)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, _ in
            guard let ctx else { return }
            let remapper = Unmanaged<ModifierRemapper>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                remapper.scheduleReapply()
            }
        }, refcon)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        hidManager = manager
    }

    public func stopMonitoring() {
        hotplugDebounce?.cancel()
        hotplugDebounce = nil
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            wakeObserver = nil
        }
        if let manager = hidManager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
        }
    }

    /// Applies enabled remappings and (when `clearDisabled` is true) resets disabled groups back to stock macOS keys.
    public func applyCurrentPreferences(clearDisabled: Bool = true) {
        let externalEnabled = preferences.externalKeyboardLinuxModifiers
        let macBookEnabled = preferences.macBookKeyboardLinuxModifiers

        workQueue.async { [weak self] in
            guard let self else { return }
            var errors: [String] = []

            if externalEnabled {
                if let err = self.runHidutil(
                    matching: Self.externalKeyboardMatchJSON,
                    mappings: Self.externalKeyboardMappings
                ) {
                    errors.append("External: \(err)")
                }
            } else if clearDisabled {
                _ = self.runHidutil(matching: Self.externalKeyboardMatchJSON, mappings: [])
            }

            if macBookEnabled {
                if let err = self.runHidutil(
                    matching: Self.macBookKeyboardMatchJSON,
                    mappings: Self.macBookKeyboardMappings
                ) {
                    errors.append("MacBook: \(err)")
                }
            } else if clearDisabled {
                _ = self.runHidutil(matching: Self.macBookKeyboardMatchJSON, mappings: [])
            }

            DispatchQueue.main.async {
                self.refreshDiagnostics()
                if !errors.isEmpty {
                    self.lastStatusMessage = errors.joined(separator: " • ")
                } else if externalEnabled || macBookEnabled {
                    self.lastStatusMessage = "Active HID modifier remapping applied."
                } else {
                    self.lastStatusMessage = nil
                }
            }
        }
    }

    /// Immediately clears all GnomeTab `UserKeyMapping` overrides on both built-in and external keyboards.
    public func resetAllRemappings() {
        preferences.externalKeyboardLinuxModifiers = false
        preferences.macBookKeyboardLinuxModifiers = false

        workQueue.async { [weak self] in
            guard let self else { return }
            _ = self.runHidutil(matching: Self.externalKeyboardMatchJSON, mappings: [])
            _ = self.runHidutil(matching: Self.macBookKeyboardMatchJSON, mappings: [])
            DispatchQueue.main.async {
                self.refreshDiagnostics()
                self.lastStatusMessage = "Cleared all GnomeTab keyboard modifier remappings."
            }
        }
    }

    /// Checks for conflicting macOS System Settings → Modifier Keys overrides (`com.apple.keyboard.modifiermapping.*`)
    /// and reads `AppleFnUsageType` so the UI can warn about double-swapping or Globe key popups.
    public func refreshDiagnostics() {
        hasSystemModifierConflicts = Self.detectSystemModifierMappingConflicts()
        if let hi = UserDefaults.standard.persistentDomain(forName: "com.apple.HIToolbox"),
           let fnType = hi["AppleFnUsageType"] as? Int {
            systemFnUsageType = fnType
        } else {
            systemFnUsageType = 0
        }
    }

    /// Detects whether macOS System Settings currently has non-empty `com.apple.keyboard.modifiermapping.*` entries
    /// that could double-swap modifiers if combined with GnomeTab's HID remapper.
    public static func detectSystemModifierMappingConflicts() -> Bool {
        let hostDomain = CFPreferencesCopyKeyList(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) as? [String] ?? []

        for key in hostDomain where key.hasPrefix("com.apple.keyboard.modifiermapping.") {
            if let value = CFPreferencesCopyValue(
                key as CFString,
                kCFPreferencesAnyApplication,
                kCFPreferencesCurrentUser,
                kCFPreferencesCurrentHost
            ) as? [[String: Any]], !value.isEmpty {
                return true
            }
        }
        return false
    }

    /// Removes conflicting macOS System Settings modifier overrides (`com.apple.keyboard.modifiermapping.*`)
    /// so GnomeTab's per-keyboard HID remapping is the single source of truth without double-swapping.
    public func clearSystemModifierOverrides() {
        let hostDomain = CFPreferencesCopyKeyList(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) as? [String] ?? []

        for key in hostDomain where key.hasPrefix("com.apple.keyboard.modifiermapping.") {
            CFPreferencesSetValue(
                key as CFString,
                nil,
                kCFPreferencesAnyApplication,
                kCFPreferencesCurrentUser,
                kCFPreferencesCurrentHost
            )
        }
        CFPreferencesSynchronize(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        )

        refreshDiagnostics()
        applyCurrentPreferences(clearDisabled: false)
        lastStatusMessage = "Cleared macOS System Settings modifier overrides. Re-plug or toggle if macOS cached old swaps."
    }

    private func scheduleReapply() {
        guard preferences.externalKeyboardLinuxModifiers || preferences.macBookKeyboardLinuxModifiers else { return }
        hotplugDebounce?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.applyCurrentPreferences(clearDisabled: false)
        }
        hotplugDebounce = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    @discardableResult
    private func runHidutil(matching: String, mappings: [HIDKeyMappingPair]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = [
            "property",
            "--matching", matching,
            "--set", Self.hidutilJSONPayload(for: mappings)
        ]

        let stderrPipe = Pipe()
        process.standardOutput = Pipe()
        process.standardError = stderrPipe

        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                return String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "hidutil failed"
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
