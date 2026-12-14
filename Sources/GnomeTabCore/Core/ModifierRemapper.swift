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

/// Snapshot of a connected macOS HID keyboard service discovered via IORegistry.
public struct ConnectedHIDKeyboard: Equatable, Identifiable, Sendable {
    public var id: UInt64 { registryID }
    public let registryID: UInt64
    public let builtIn: Bool
    public let vendorID: Int?
    public let productID: Int?
    public let locationID: Int?
    public let productName: String
    public let systemModifierPairs: [HIDKeyMappingPair]
    public let currentUserKeyMapping: [HIDKeyMappingPair]

    public init(
        registryID: UInt64,
        builtIn: Bool,
        vendorID: Int?,
        productID: Int?,
        locationID: Int?,
        productName: String,
        systemModifierPairs: [HIDKeyMappingPair],
        currentUserKeyMapping: [HIDKeyMappingPair] = []
    ) {
        self.registryID = registryID
        self.builtIn = builtIn
        self.vendorID = vendorID
        self.productID = productID
        self.locationID = locationID
        self.productName = productName
        self.systemModifierPairs = systemModifierPairs
        self.currentUserKeyMapping = currentUserKeyMapping
    }

    public var hidutilMatchJSON: String {
        var parts: [String] = [
            "\"Built-In\":\(builtIn ? "true" : "false")",
            "\"DeviceUsagePage\":1",
            "\"DeviceUsage\":6"
        ]
        if let vendorID, vendorID > 0 { parts.append("\"VendorID\":\(vendorID)") }
        if let productID, productID > 0 { parts.append("\"ProductID\":\(productID)") }
        if let locationID, locationID != 0 { parts.append("\"LocationID\":\(locationID)") }
        return "{\(parts.joined(separator: ","))}"
    }
}

/// Manages per-keyboard macOS HID modifier remapping separately for External USB/Bluetooth keyboards
/// and the Built-in MacBook keyboard via Apple's official `hidutil` / IOKit HID `UserKeyMapping`.
/// Automatically reads each keyboard's active macOS System Settings `HIDKeyboardModifierMappingPairs`
/// and computes `UserKeyMapping = desired ∘ system⁻¹` so System Settings swaps never double-swap or invert keys.
/// Watches both `IOHIDEventService` IORegistry arrival notifications and `IOHIDManager` hot-plug events
/// so any new USB or Bluetooth external keyboard connected in the future is remapped automatically.
public final class ModifierRemapper: ObservableObject {
    public static let shared = ModifierRemapper()

    @Published public private(set) var hasSystemModifierConflicts: Bool = false
    @Published public private(set) var systemFnUsageType: Int = 0
    @Published public private(set) var connectedKeyboards: [ConnectedHIDKeyboard] = []
    @Published public private(set) var lastStatusMessage: String?

    /// Fallback matching dictionaries (used when clearing all devices).
    public static let externalKeyboardMatchJSON = #"{"Built-In":false,"DeviceUsagePage":1,"DeviceUsage":6}"#
    public static let macBookKeyboardMatchJSON = #"{"Built-In":true,"DeviceUsagePage":1,"DeviceUsage":6}"#

    /// Linux-style External Keyboard mapping (physical key -> desired macOS modifier):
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

    /// Default built-in MacBook keyboard mapping with Fn as Copy/Paste (kept for compatibility).
    public static let macBookKeyboardMappings: [HIDKeyMappingPair] = macBookKeyboardMappings(copyPasteKey: .fn)

    /// Linux-style Built-in MacBook Keyboard mapping supporting either `Fn` or `Control` as the Copy/Paste (`⌘ Command`) key:
    /// - `.fn`:
    ///   - Physical Fn (corner)        -> Left Command (⌘) Copy/Paste/Cut
    ///   - Physical Control (2nd)      -> Fn / Globe (🌐)
    ///   - Physical Option (3rd)       -> Left Control (⌃) Terminal ^C
    ///   - Physical Command (by Space) -> Left Option / Alt (⌥) Alt+Tab & Tiling
    /// - `.control`:
    ///   - Physical Fn (corner)        -> untouched native Fn / Globe (🌐)
    ///   - Physical Control (2nd)      -> Left Command (⌘) Copy/Paste/Cut
    ///   - Physical Option (3rd)       -> Left Control (⌃) Terminal ^C
    ///   - Physical Command (by Space) -> Left Option / Alt (⌥) Alt+Tab & Tiling
    public static func macBookKeyboardMappings(copyPasteKey: MacBookCopyPasteKey) -> [HIDKeyMappingPair] {
        switch copyPasteKey {
        case .fn:
            return [
                HIDKeyMappingPair(src: HIDModifierUsage.appleFn, dst: HIDModifierUsage.leftCommand),
                HIDKeyMappingPair(src: HIDModifierUsage.leftControl, dst: HIDModifierUsage.appleFn),
                HIDKeyMappingPair(src: HIDModifierUsage.leftOption, dst: HIDModifierUsage.leftControl),
                HIDKeyMappingPair(src: HIDModifierUsage.leftCommand, dst: HIDModifierUsage.leftOption)
            ]
        case .control:
            return [
                HIDKeyMappingPair(src: HIDModifierUsage.leftControl, dst: HIDModifierUsage.leftCommand),
                HIDKeyMappingPair(src: HIDModifierUsage.leftOption, dst: HIDModifierUsage.leftControl),
                HIDKeyMappingPair(src: HIDModifierUsage.leftCommand, dst: HIDModifierUsage.leftOption)
            ]
        }
    }

    private let preferences: PreferencesStore
    private let workQueue = DispatchQueue(label: "com.gnometab.modifier-remapper", qos: .userInitiated)
    private var hidManager: IOHIDManager?
    private var notifyPort: IONotificationPortRef?
    private var serviceAddedIterator: io_iterator_t = 0
    private var serviceRemovedIterator: io_iterator_t = 0
    private var workspaceObservers: [NSObjectProtocol] = []
    private var pendingReapplyTasks: [DispatchWorkItem] = []
    private var driftCheckTimer: Timer?

    public init(preferences: PreferencesStore = .shared) {
        self.preferences = preferences
        refreshDiagnostics()
    }

    deinit {
        stopMonitoring()
    }

    /// Composes `UserKeyMapping` against macOS System Settings's active `HIDKeyboardModifierMappingPairs` (`S`).
    /// Because macOS applies `HIDKeyboardModifierMappingPairs` (`S`) first and `UserKeyMapping` (`U`) second,
    /// achieving `U(S(physical)) = desired(physical)` requires setting `U[S(physical)] = desired(physical)`
    /// and omitting trivial identity pairs (`S(physical) == desired(physical)`).
    public static func composeUserKeyMapping(
        desired: [HIDKeyMappingPair],
        systemPairs: [HIDKeyMappingPair]
    ) -> [HIDKeyMappingPair] {
        var sysMap: [UInt64: UInt64] = [:]
        for pair in systemPairs {
            sysMap[pair.src] = pair.dst
        }

        var result: [HIDKeyMappingPair] = []
        result.reserveCapacity(desired.count)

        for pair in desired {
            let afterSystem = sysMap[pair.src] ?? pair.src
            if afterSystem != pair.dst {
                result.append(HIDKeyMappingPair(src: afterSystem, dst: pair.dst))
            }
        }
        return result
    }

    /// Returns the effective macOS System Settings modifier swaps for a keyboard:
    /// prefers live IORegistry `HIDKeyboardModifierMappingPairs` when populated, and falls back to
    /// persisted `CFPreferences` (`com.apple.keyboard.modifiermapping.<VendorID>-<ProductID>-0`)
    /// so freshly hot-plugged or woken keyboards are NEVER double-swapped before macOS finishes restoring pairs.
    public static func effectiveSystemModifierPairs(
        livePairs: [HIDKeyMappingPair],
        persistedPairs: [HIDKeyMappingPair]
    ) -> [HIDKeyMappingPair] {
        livePairs.isEmpty ? persistedPairs : livePairs
    }

    /// Order-independent comparison of two `UserKeyMapping` lists.
    public static func mappingsMatch(_ lhs: [HIDKeyMappingPair], _ rhs: [HIDKeyMappingPair]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var lhsMap: [UInt64: UInt64] = [:]
        for pair in lhs { lhsMap[pair.src] = pair.dst }
        var rhsMap: [UInt64: UInt64] = [:]
        for pair in rhs { rhsMap[pair.src] = pair.dst }
        return lhsMap == rhsMap
    }

    /// Reads persisted macOS System Settings modifier pairs (`com.apple.keyboard.modifiermapping.<V>-<P>-0`)
    /// for a specific keyboard from CurrentHost global preferences.
    public static func readPersistedSystemModifierPairs(
        vendorID: Int?,
        productID: Int?,
        builtIn: Bool
    ) -> [HIDKeyMappingPair] {
        CFPreferencesSynchronize(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        )

        let v = builtIn ? 0 : (vendorID ?? 0)
        let p = builtIn ? 0 : (productID ?? 0)
        let exactKey = "com.apple.keyboard.modifiermapping.\(v)-\(p)-0"

        if let rawPairs = CFPreferencesCopyValue(
            exactKey as CFString,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) as? [[String: Any]] {
            return parseModifierPairs(rawPairs)
        }

        // Fallback for non-zero trailing index (e.g., multi-interface keyboards).
        let prefix = "com.apple.keyboard.modifiermapping.\(v)-\(p)-"
        if let keys = CFPreferencesCopyKeyList(
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost
        ) as? [String] {
            for key in keys where key.hasPrefix(prefix) {
                if let rawPairs = CFPreferencesCopyValue(
                    key as CFString,
                    kCFPreferencesAnyApplication,
                    kCFPreferencesCurrentUser,
                    kCFPreferencesCurrentHost
                ) as? [[String: Any]], !rawPairs.isEmpty {
                    return parseModifierPairs(rawPairs)
                }
            }
        }
        return []
    }

    private static func parseModifierPairs(_ rawPairs: [[String: Any]]) -> [HIDKeyMappingPair] {
        var pairs: [HIDKeyMappingPair] = []
        pairs.reserveCapacity(rawPairs.count)
        for entry in rawPairs {
            if let srcNum = entry["HIDKeyboardModifierMappingSrc"] as? NSNumber,
               let dstNum = entry["HIDKeyboardModifierMappingDst"] as? NSNumber {
                pairs.append(HIDKeyMappingPair(src: srcNum.uint64Value, dst: dstNum.uint64Value))
            }
        }
        return pairs
    }

    /// Builds the exact JSON payload passed to `hidutil property --set`.
    public static func hidutilJSONPayload(for mappings: [HIDKeyMappingPair]) -> String {
        let items = mappings.map { pair in
            "{\"HIDKeyboardModifierMappingSrc\":\(pair.src),\"HIDKeyboardModifierMappingDst\":\(pair.dst)}"
        }
        return "{\"UserKeyMapping\":[\(items.joined(separator: ","))]}"
    }

    /// Discovers every connected HID keyboard service along with its effective System Settings swaps
    /// and live `UserKeyMapping` directly from IORegistry + `CFPreferences`.
    public static func discoverConnectedKeyboards() -> [ConnectedHIDKeyboard] {
        var iter: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDEventService"), &iter)
        guard kr == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iter) }

        var keyboards: [ConnectedHIDKeyboard] = []
        while case let svc = IOIteratorNext(iter), svc != 0 {
            defer { IOObjectRelease(svc) }

            let page = IORegistryEntryCreateCFProperty(svc, "PrimaryUsagePage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
            let usage = IORegistryEntryCreateCFProperty(svc, "PrimaryUsage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
            guard page == 1 && usage == 6 else { continue }

            var regID: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(svc, &regID)

            let builtIn = (IORegistryEntryCreateCFProperty(svc, "Built-In" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool) ?? false
            let vendorID = IORegistryEntryCreateCFProperty(svc, "VendorID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
            let productID = IORegistryEntryCreateCFProperty(svc, "ProductID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
            let locationID = IORegistryEntryCreateCFProperty(svc, "LocationID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
            let productName = IORegistryEntryCreateCFProperty(svc, "Product" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
                ?? (builtIn ? "Apple Internal Keyboard" : "External Keyboard")

            var liveSysPairs: [HIDKeyMappingPair] = []
            var currentUserMap: [HIDKeyMappingPair] = []
            if let props = IORegistryEntryCreateCFProperty(svc, "HIDEventServiceProperties" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                if let rawPairs = props["HIDKeyboardModifierMappingPairs"] as? [[String: Any]] {
                    liveSysPairs = parseModifierPairs(rawPairs)
                }
                if let rawUserMap = props["UserKeyMapping"] as? [[String: Any]] {
                    currentUserMap = parseModifierPairs(rawUserMap)
                }
            }

            let persistedSysPairs = readPersistedSystemModifierPairs(
                vendorID: vendorID,
                productID: productID,
                builtIn: builtIn
            )
            let effectiveSysPairs = effectiveSystemModifierPairs(
                livePairs: liveSysPairs,
                persistedPairs: persistedSysPairs
            )

            keyboards.append(ConnectedHIDKeyboard(
                registryID: regID,
                builtIn: builtIn,
                vendorID: vendorID,
                productID: productID,
                locationID: locationID,
                productName: productName,
                systemModifierPairs: effectiveSysPairs,
                currentUserKeyMapping: currentUserMap
            ))
        }

        return keyboards
    }

    /// Starts IORegistry `IOHIDEventService` + `IOHIDManager` hot-plug & wake monitoring and applies current preferences.
    public func startMonitoring() {
        stopMonitoring()
        refreshDiagnostics()
        applyCurrentPreferences(clearDisabled: false)

        let notificationNames: [NSNotification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ]
        workspaceObservers = notificationNames.map { name in
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleHotplugReapply()
            }
        }

        // Lightweight periodic drift check (0 hidutil subprocesses when in sync) that self-heals
        // if macOS loads or modifies System Settings modifier pairs asynchronously.
        driftCheckTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            guard let self,
                  self.preferences.externalKeyboardLinuxModifiers || self.preferences.macBookKeyboardLinuxModifiers else {
                return
            }
            self.applyCurrentPreferences(clearDisabled: false, onlyIfDrifted: true)
        }

        let refcon = Unmanaged.passUnretained(self).toOpaque()

        // 1. IORegistry notification firing the exact moment any new USB/Bluetooth IOHIDEventService comes online or disconnects.
        if let port = IONotificationPortCreate(kIOMainPortDefault) {
            notifyPort = port
            let runLoopSource = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
            CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)

            let addedCallback: IOServiceMatchingCallback = { ctx, iterator in
                var sawKeyboard = false
                while case let svc = IOIteratorNext(iterator), svc != 0 {
                    let page = IORegistryEntryCreateCFProperty(svc, "PrimaryUsagePage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
                    let usage = IORegistryEntryCreateCFProperty(svc, "PrimaryUsage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int ?? 0
                    if page == 1 && usage == 6 {
                        sawKeyboard = true
                    }
                    IOObjectRelease(svc)
                }
                if sawKeyboard, let ctx {
                    let remapper = Unmanaged<ModifierRemapper>.fromOpaque(ctx).takeUnretainedValue()
                    remapper.scheduleHotplugReapply()
                }
            }

            let removedCallback: IOServiceMatchingCallback = { ctx, iterator in
                while case let svc = IOIteratorNext(iterator), svc != 0 {
                    IOObjectRelease(svc)
                }
                if let ctx {
                    let remapper = Unmanaged<ModifierRemapper>.fromOpaque(ctx).takeUnretainedValue()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        remapper.refreshDiagnostics()
                    }
                }
            }

            if let matchAdd = IOServiceMatching("IOHIDEventService") {
                IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, matchAdd, addedCallback, refcon, &serviceAddedIterator)
                // Drain initial iterator to arm the notification.
                while case let svc = IOIteratorNext(serviceAddedIterator), svc != 0 {
                    IOObjectRelease(svc)
                }
            }

            if let matchRemove = IOServiceMatching("IOHIDEventService") {
                IOServiceAddMatchingNotification(port, kIOTerminatedNotification, matchRemove, removedCallback, refcon, &serviceRemovedIterator)
                while case let svc = IOIteratorNext(serviceRemovedIterator), svc != 0 {
                    IOObjectRelease(svc)
                }
            }
        }

        // 2. Secondary IOHIDManager watcher covering raw USB/Bluetooth keyboard attach events.
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matchDict: [String: Any] = [
            kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Keyboard
        ]
        IOHIDManagerSetDeviceMatching(manager, matchDict as CFDictionary)

        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, _ in
            guard let ctx else { return }
            let remapper = Unmanaged<ModifierRemapper>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async {
                remapper.scheduleHotplugReapply()
            }
        }, refcon)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        hidManager = manager
    }

    public func stopMonitoring() {
        cancelPendingReapplies()
        driftCheckTimer?.invalidate()
        driftCheckTimer = nil
        for obs in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        workspaceObservers.removeAll()
        if serviceAddedIterator != 0 {
            IOObjectRelease(serviceAddedIterator)
            serviceAddedIterator = 0
        }
        if serviceRemovedIterator != 0 {
            IOObjectRelease(serviceRemovedIterator)
            serviceRemovedIterator = 0
        }
        if let port = notifyPort {
            IONotificationPortDestroy(port)
            notifyPort = nil
        }
        if let manager = hidManager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
        }
    }

    /// Applies per-device compensated mappings (accounting for each keyboard's live & persisted macOS System Settings swaps)
    /// and clears disabled keyboard groups back to empty `UserKeyMapping`.
    /// When `onlyIfDrifted` is true, skips calling `hidutil` for devices whose live `UserKeyMapping` already matches.
    public func applyCurrentPreferences(clearDisabled: Bool = true, onlyIfDrifted: Bool = false) {
        let externalEnabled = preferences.externalKeyboardLinuxModifiers
        let macBookEnabled = preferences.macBookKeyboardLinuxModifiers
        let copyPasteKey = preferences.macBookCopyPasteKey

        workQueue.async { [weak self] in
            guard let self else { return }
            let devices = Self.discoverConnectedKeyboards()
            let macBookDesired = Self.macBookKeyboardMappings(copyPasteKey: copyPasteKey)
            var errors: [String] = []
            var appliedAny = false

            if devices.isEmpty {
                if !onlyIfDrifted {
                    if externalEnabled {
                        if let err = self.runHidutil(matching: Self.externalKeyboardMatchJSON, mappings: Self.externalKeyboardMappings) {
                            errors.append("External: \(err)")
                        }
                        appliedAny = true
                    } else if clearDisabled {
                        _ = self.runHidutil(matching: Self.externalKeyboardMatchJSON, mappings: [])
                        appliedAny = true
                    }

                    if macBookEnabled {
                        if let err = self.runHidutil(matching: Self.macBookKeyboardMatchJSON, mappings: macBookDesired) {
                            errors.append("MacBook: \(err)")
                        }
                        appliedAny = true
                    } else if clearDisabled {
                        _ = self.runHidutil(matching: Self.macBookKeyboardMatchJSON, mappings: [])
                        appliedAny = true
                    }
                }
            } else {
                for device in devices {
                    if device.builtIn {
                        if macBookEnabled {
                            let composed = Self.composeUserKeyMapping(
                                desired: macBookDesired,
                                systemPairs: device.systemModifierPairs
                            )
                            if !onlyIfDrifted || !Self.mappingsMatch(device.currentUserKeyMapping, composed) {
                                if let err = self.runHidutil(matching: device.hidutilMatchJSON, mappings: composed) {
                                    errors.append("\(device.productName): \(err)")
                                }
                                appliedAny = true
                            }
                        } else if clearDisabled {
                            if !onlyIfDrifted || !device.currentUserKeyMapping.isEmpty {
                                _ = self.runHidutil(matching: device.hidutilMatchJSON, mappings: [])
                                appliedAny = true
                            }
                        }
                    } else {
                        if externalEnabled {
                            let composed = Self.composeUserKeyMapping(
                                desired: Self.externalKeyboardMappings,
                                systemPairs: device.systemModifierPairs
                            )
                            if !onlyIfDrifted || !Self.mappingsMatch(device.currentUserKeyMapping, composed) {
                                if let err = self.runHidutil(matching: device.hidutilMatchJSON, mappings: composed) {
                                    errors.append("\(device.productName): \(err)")
                                }
                                appliedAny = true
                            }
                        } else if clearDisabled {
                            if !onlyIfDrifted || !device.currentUserKeyMapping.isEmpty {
                                _ = self.runHidutil(matching: device.hidutilMatchJSON, mappings: [])
                                appliedAny = true
                            }
                        }
                    }
                }
            }

            if onlyIfDrifted && !appliedAny && errors.isEmpty {
                return
            }

            DispatchQueue.main.async {
                self.refreshDiagnostics()
                if !errors.isEmpty {
                    self.lastStatusMessage = errors.joined(separator: " • ")
                } else if externalEnabled || macBookEnabled {
                    let compensatedNote = devices.contains { !$0.systemModifierPairs.isEmpty }
                        ? " (auto-compensated for macOS System Modifier Keys)"
                        : ""
                    self.lastStatusMessage = "Active HID modifier remapping applied\(compensatedNote)."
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

    /// Refreshes connected keyboard list, live System Settings modifier overrides, and Globe/Fn behavior.
    public func refreshDiagnostics() {
        let devices = Self.discoverConnectedKeyboards()
        connectedKeyboards = devices
        hasSystemModifierConflicts = devices.contains { !$0.systemModifierPairs.isEmpty } || Self.detectSystemModifierMappingConflicts()
        if let hi = UserDefaults.standard.persistentDomain(forName: "com.apple.HIToolbox"),
           let fnType = hi["AppleFnUsageType"] as? Int {
            systemFnUsageType = fnType
        } else {
            systemFnUsageType = 0
        }
    }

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

    /// Removes persisted macOS System Settings modifier overrides (`com.apple.keyboard.modifiermapping.*`).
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
        lastStatusMessage = "Cleared saved macOS modifier overrides (active swaps are automatically compensated)."
    }

    /// Staged re-apply (0.4s for USB, 1.8s for Bluetooth, 4.5s for slow USB-C docks / wake)
    /// whenever any keyboard connects, unlocks, or system wakes.
    private func scheduleHotplugReapply() {
        refreshDiagnostics()
        guard preferences.externalKeyboardLinuxModifiers || preferences.macBookKeyboardLinuxModifiers else { return }
        cancelPendingReapplies()

        for delay in [0.4, 1.8, 4.5] {
            let item = DispatchWorkItem { [weak self] in
                self?.applyCurrentPreferences(clearDisabled: false, onlyIfDrifted: false)
            }
            pendingReapplyTasks.append(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    private func cancelPendingReapplies() {
        for task in pendingReapplyTasks {
            task.cancel()
        }
        pendingReapplyTasks.removeAll()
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
