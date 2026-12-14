import AppKit
import Carbon
import Combine
import Foundation

/// Live installation, default, and activation state for the bundled AltGr WEur v1.5 keyboard layout.
public struct KeyboardLayoutStatus: Equatable, Sendable {
    public let isInstalledInSystem: Bool
    public let isInstalledInUser: Bool
    public let isRegistered: Bool
    public let isEnabled: Bool
    public let isSelected: Bool
    public let isDefaultInSystem: Bool
    public let currentLayoutName: String

    public var isInstalled: Bool {
        isInstalledInSystem || isInstalledInUser || isRegistered
    }

    public var isActiveAndDefault: Bool {
        isSelected && isDefaultInSystem
    }

    public var installLocationDescription: String {
        if isInstalledInSystem {
            return "/Library/Keyboard Layouts"
        } else if isInstalledInUser {
            return "~/Library/Keyboard Layouts"
        } else if isRegistered {
            return "macOS Input Sources"
        } else {
            return "Not installed"
        }
    }

    public init(
        isInstalledInSystem: Bool = false,
        isInstalledInUser: Bool = false,
        isRegistered: Bool = false,
        isEnabled: Bool = false,
        isSelected: Bool = false,
        isDefaultInSystem: Bool = false,
        currentLayoutName: String = ""
    ) {
        self.isInstalledInSystem = isInstalledInSystem
        self.isInstalledInUser = isInstalledInUser
        self.isRegistered = isRegistered
        self.isEnabled = isEnabled
        self.isSelected = isSelected
        self.isDefaultInSystem = isDefaultInSystem
        self.currentLayoutName = currentLayoutName
    }
}

/// Pure, unit-tested helpers for promoting AltGr WEur v1.5 to index 0 (default keyboard layout)
/// inside macOS's `com.apple.HIToolbox` input source arrays without losing non-keyboard input methods.
public enum HIToolboxLayoutUpdater {
    public static let domain = "com.apple.HIToolbox" as CFString
    public static let layoutNumericID: Int = -19905
    public static let layoutName: String = "AltGr WEur v1.5"
    public static let layoutSourceID: String = "org.unknown.keylayout.AltGrWEurv15"

    public static var altGrEntry: [String: Any] {
        [
            "InputSourceKind": "Keyboard Layout",
            "KeyboardLayout ID": layoutNumericID,
            "KeyboardLayout Name": layoutName
        ]
    }

    public static func isAltGrEntry(_ entry: [String: Any]) -> Bool {
        if let name = entry["KeyboardLayout Name"] as? String,
           name.localizedCaseInsensitiveContains("altgr weur") {
            return true
        }
        if let id = entry["KeyboardLayout ID"] as? Int, id == layoutNumericID {
            return true
        }
        return false
    }

    public static func isKeyboardLayoutEntry(_ entry: [String: Any]) -> Bool {
        (entry["InputSourceKind"] as? String) == "Keyboard Layout"
    }

    /// Checks whether the first Keyboard Layout entry in `AppleEnabledInputSources` is AltGr WEur v1.5.
    public static func isDefaultLayout(in enabledSources: [[String: Any]]) -> Bool {
        guard let firstKeyboard = enabledSources.first(where: isKeyboardLayoutEntry) else {
            return false
        }
        return isAltGrEntry(firstKeyboard)
    }

    /// Promotes AltGr WEur v1.5 to the #1 (default) position in `AppleEnabledInputSources`,
    /// deduplicating any existing AltGr WEur entry and preserving non-keyboard input methods.
    /// When `disableOtherLayouts` is true, other Keyboard Layout entries are removed so AltGr WEur is the sole layout.
    public static func updatedEnabledSources(
        from existing: [[String: Any]],
        disableOtherLayouts: Bool = false
    ) -> [[String: Any]] {
        var result: [[String: Any]] = [altGrEntry]
        for item in existing {
            if isAltGrEntry(item) { continue }
            if disableOtherLayouts && isKeyboardLayoutEntry(item) { continue }
            result.append(item)
        }
        return result
    }

    /// Updates `AppleSelectedInputSources` to select AltGr WEur v1.5 while preserving non-keyboard input methods (e.g. PressAndHold).
    public static func updatedSelectedSources(from existing: [[String: Any]]) -> [[String: Any]] {
        var result = existing.filter { !isKeyboardLayoutEntry($0) }
        result.append(altGrEntry)
        return result
    }

    /// Moves AltGr WEur v1.5 to the front of `AppleInputSourceHistory`.
    public static func updatedHistory(from existing: [[String: Any]]) -> [[String: Any]] {
        var result: [[String: Any]] = [altGrEntry]
        for item in existing where !isAltGrEntry(item) {
            result.append(item)
        }
        return result
    }
}

/// Manages installing, registering, setting as macOS default, and activating the bundled AltGr WEur v1.5 keyboard layout.
public final class KeyboardLayoutManager: ObservableObject {
    public static let shared = KeyboardLayoutManager()

    public static let layoutFileName = "altgr-weur.keylayout"
    public static let iconFileName = "altgr-weur.icns"
    public static let layoutLocalizedName = HIToolboxLayoutUpdater.layoutName
    public static let layoutInputSourceID = HIToolboxLayoutUpdater.layoutSourceID

    @Published public private(set) var status = KeyboardLayoutStatus()
    @Published public var lastFeedbackMessage: String?

    private let fileManager: FileManager
    private let userLayoutsDir: URL
    private let systemLayoutsDir: URL
    private var distributedObservers: [NSObjectProtocol] = []

    public init(
        fileManager: FileManager = .default,
        userLayoutsDir: URL? = nil,
        systemLayoutsDir: URL = URL(fileURLWithPath: "/Library/Keyboard Layouts", isDirectory: true)
    ) {
        self.fileManager = fileManager
        self.userLayoutsDir = userLayoutsDir ?? fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Keyboard Layouts", isDirectory: true)
        self.systemLayoutsDir = systemLayoutsDir

        refresh()
        startObservingSystemChanges()
    }

    deinit {
        let dnc = DistributedNotificationCenter.default()
        for obs in distributedObservers {
            dnc.removeObserver(obs)
        }
    }

    /// Locates the bundled `altgr-weur.keylayout` inside the `.app` bundle.
    public func bundledLayoutURL() -> URL? {
        if let resURL = Bundle.main.resourceURL {
            let candidate = resURL.appendingPathComponent("KeyboardLayouts/\(Self.layoutFileName)")
            if fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Locates the bundled EU-flag `altgr-weur.icns` inside the `.app` bundle.
    public func bundledIconURL() -> URL? {
        if let resURL = Bundle.main.resourceURL {
            let candidate = resURL.appendingPathComponent("KeyboardLayouts/\(Self.iconFileName)")
            if fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Pure matching helper checking whether a TIS input source corresponds to AltGr WEur v1.5.
    public static func matchesAltGrWEur(id: String, localizedName: String) -> Bool {
        if id == layoutInputSourceID { return true }
        if localizedName.caseInsensitiveCompare(layoutLocalizedName) == .orderedSame { return true }
        let lowerID = id.lowercased()
        let lowerName = localizedName.lowercased()
        return lowerID.contains("altgrweur") || lowerID.contains("altgr-weur") || lowerName.contains("altgr weur")
    }

    /// Refreshes installation, macOS default, enabled, and selected status from disk + HIToolbox + Carbon TIS.
    public func refresh() {
        let systemFile = systemLayoutsDir.appendingPathComponent(Self.layoutFileName)
        let userFile = userLayoutsDir.appendingPathComponent(Self.layoutFileName)

        let inSystem = fileManager.fileExists(atPath: systemFile.path)
        let inUser = fileManager.fileExists(atPath: userFile.path)

        let matches = findAltGrWEurInputSources()
        let isRegistered = !matches.isEmpty
        let isEnabled = matches.contains { boolProperty($0, key: kTISPropertyInputSourceIsEnabled) }
        var isSelected = matches.contains { boolProperty($0, key: kTISPropertyInputSourceIsSelected) }

        let currentName: String
        if let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() {
            let curID = stringProperty(current, key: kTISPropertyInputSourceID) ?? ""
            currentName = stringProperty(current, key: kTISPropertyLocalizedName) ?? "Unknown"
            if Self.matchesAltGrWEur(id: curID, localizedName: currentName) {
                isSelected = true
            }
        } else {
            currentName = "Unknown"
        }

        let enabledPlist = readHIToolboxArray(key: "AppleEnabledInputSources")
        let isDefaultInSystem = HIToolboxLayoutUpdater.isDefaultLayout(in: enabledPlist)

        status = KeyboardLayoutStatus(
            isInstalledInSystem: inSystem,
            isInstalledInUser: inUser,
            isRegistered: isRegistered,
            isEnabled: isEnabled || isDefaultInSystem,
            isSelected: isSelected,
            isDefaultInSystem: isDefaultInSystem,
            currentLayoutName: currentName
        )
    }

    /// Copies the bundled layout into `~/Library/Keyboard Layouts` if not already installed, registers it only if needed,
    /// sets it as macOS's #1 default keyboard layout in `com.apple.HIToolbox`, enables it, and activates it immediately.
    @discardableResult
    public func installAndActivate(
        sourceLayoutURL: URL? = nil,
        sourceIconURL: URL? = nil,
        disableOtherLayouts: Bool = false,
        registerWithSystem: Bool = true
    ) -> Bool {
        lastFeedbackMessage = nil

        let systemFile = systemLayoutsDir.appendingPathComponent(Self.layoutFileName)
        let userFile = userLayoutsDir.appendingPathComponent(Self.layoutFileName)
        let userIcon = userLayoutsDir.appendingPathComponent(Self.iconFileName)

        var installedURL: URL?

        if fileManager.fileExists(atPath: systemFile.path) {
            installedURL = systemFile
        } else if fileManager.fileExists(atPath: userFile.path) {
            installedURL = userFile
        } else {
            guard let srcLayout = sourceLayoutURL ?? bundledLayoutURL() else {
                lastFeedbackMessage = "Bundled AltGr WEur layout file was not found in the app bundle."
                refresh()
                return false
            }

            do {
                try fileManager.createDirectory(at: userLayoutsDir, withIntermediateDirectories: true)
                try fileManager.copyItem(at: srcLayout, to: userFile)
                if let srcIcon = sourceIconURL ?? bundledIconURL(),
                   !fileManager.fileExists(atPath: userIcon.path) {
                    try? fileManager.copyItem(at: srcIcon, to: userIcon)
                }
                installedURL = userFile
            } catch {
                lastFeedbackMessage = "Could not copy layout to ~/Library/Keyboard Layouts: \(error.localizedDescription)"
                refresh()
                return false
            }
        }

        guard registerWithSystem else {
            refresh()
            return true
        }

        // Only register with TIS if not already known — re-registering an existing layout creates duplicate disabled TIS entries.
        if findAltGrWEurInputSources().isEmpty, let url = installedURL {
            _ = TISRegisterInputSource(url as CFURL)
        }

        // 1. Persist AltGr WEur v1.5 as the #1 default keyboard layout in macOS's com.apple.HIToolbox preferences.
        writeDefaultLayoutToHIToolbox(disableOtherLayouts: disableOtherLayouts)

        // 2. Enable via Carbon TIS and optionally disable other layouts if requested.
        if disableOtherLayouts {
            disableOtherKeyboardLayoutsViaTIS()
        }

        // 3. Activate via Carbon TIS (re-fetching fresh handles after enable, with retry if macOS needs a beat).
        let activated = activateRegisteredLayout()
        refresh()

        if activated {
            lastFeedbackMessage = disableOtherLayouts
                ? "AltGr WEur v1.5 is now active as your sole macOS default layout."
                : "AltGr WEur v1.5 is now active and set as macOS default layout."
            return true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            if self.activateRegisteredLayout() {
                self.lastFeedbackMessage = "AltGr WEur v1.5 is now active and set as macOS default layout."
            } else {
                self.lastFeedbackMessage = "Installed and set as default in ~/Library/Keyboard Layouts. If macOS hasn't switched yet, log out and back in or select it in Keyboard Settings."
            }
            self.refresh()
        }
        return false
    }

    /// Enables and selects an already-registered AltGr WEur v1.5 input source, preferring already-enabled handles.
    @discardableResult
    public func activateRegisteredLayout() -> Bool {
        var candidates = findAltGrWEurInputSources()
        guard !candidates.isEmpty else { return false }

        // Enable all candidates first, then prefer the enabled handle so we never hit paramErr (-50) on a duplicate stub.
        for src in candidates {
            if !boolProperty(src, key: kTISPropertyInputSourceIsEnabled) {
                _ = TISEnableInputSource(src)
            }
        }

        // Re-fetch fresh handles after enabling and prioritize enabled entries.
        candidates = findAltGrWEurInputSources().sorted { lhs, rhs in
            let lEnabled = boolProperty(lhs, key: kTISPropertyInputSourceIsEnabled)
            let rEnabled = boolProperty(rhs, key: kTISPropertyInputSourceIsEnabled)
            return lEnabled && !rEnabled
        }

        for src in candidates {
            if TISSelectInputSource(src) == noErr {
                return true
            }
        }
        return false
    }

    /// Quickly re-applies AltGr WEur v1.5 if macOS switched another app back to a different layout.
    public func ensureActiveIfNeeded() {
        if let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() {
            let curID = stringProperty(current, key: kTISPropertyInputSourceID) ?? ""
            let curName = stringProperty(current, key: kTISPropertyLocalizedName) ?? ""
            if Self.matchesAltGrWEur(id: curID, localizedName: curName) {
                return
            }
        }
        _ = activateRegisteredLayout()
    }

    /// Removes the user-installed copy from `~/Library/Keyboard Layouts` (never touches system `/Library/Keyboard Layouts`).
    @discardableResult
    public func uninstallUserLayout() -> Bool {
        let userFile = userLayoutsDir.appendingPathComponent(Self.layoutFileName)
        let userIcon = userLayoutsDir.appendingPathComponent(Self.iconFileName)

        guard fileManager.fileExists(atPath: userFile.path) else {
            refresh()
            return false
        }

        if !status.isInstalledInSystem {
            for source in findAltGrWEurInputSources() {
                if boolProperty(source, key: kTISPropertyInputSourceIsSelected) {
                    selectFallbackLayout()
                }
                _ = TISDisableInputSource(source)
            }
        }

        do {
            try fileManager.removeItem(at: userFile)
            if fileManager.fileExists(atPath: userIcon.path) {
                try? fileManager.removeItem(at: userIcon)
            }
            lastFeedbackMessage = "Removed AltGr WEur v1.5 from ~/Library/Keyboard Layouts."
            refresh()
            return true
        } catch {
            lastFeedbackMessage = "Could not remove layout: \(error.localizedDescription)"
            refresh()
            return false
        }
    }

    public func openKeyboardSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func writeDefaultLayoutToHIToolbox(disableOtherLayouts: Bool) {
        let domain = HIToolboxLayoutUpdater.domain

        let existingEnabled = readHIToolboxArray(key: "AppleEnabledInputSources")
        let updatedEnabled = HIToolboxLayoutUpdater.updatedEnabledSources(
            from: existingEnabled,
            disableOtherLayouts: disableOtherLayouts
        )
        CFPreferencesSetValue(
            "AppleEnabledInputSources" as CFString,
            updatedEnabled as CFArray,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )

        let existingSelected = readHIToolboxArray(key: "AppleSelectedInputSources")
        let updatedSelected = HIToolboxLayoutUpdater.updatedSelectedSources(from: existingSelected)
        CFPreferencesSetValue(
            "AppleSelectedInputSources" as CFString,
            updatedSelected as CFArray,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )

        let existingHistory = readHIToolboxArray(key: "AppleInputSourceHistory")
        let updatedHistory = HIToolboxLayoutUpdater.updatedHistory(from: existingHistory)
        CFPreferencesSetValue(
            "AppleInputSourceHistory" as CFString,
            updatedHistory as CFArray,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )

        CFPreferencesSetValue(
            "AppleCurrentKeyboardLayoutInputSourceID" as CFString,
            HIToolboxLayoutUpdater.layoutSourceID as CFString,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )

        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)

        // Notify macOS TextInputMenuAgent / SystemUIServer to reload enabled & selected input sources.
        let dnc = DistributedNotificationCenter.default()
        dnc.post(name: Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String), object: nil)
        dnc.post(name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil)
    }

    private func readHIToolboxArray(key: String) -> [[String: Any]] {
        let domain = HIToolboxLayoutUpdater.domain
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let raw = CFPreferencesCopyValue(
            key as CFString,
            domain,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        ) else {
            return []
        }
        return (raw as? [[String: Any]]) ?? []
    }

    private func disableOtherKeyboardLayoutsViaTIS() {
        let filter: CFDictionary = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource!,
            kTISPropertyInputSourceIsEnabled: kCFBooleanTrue!
        ] as CFDictionary

        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else {
            return
        }

        // Only disable other layouts once AltGr WEur is registered and enabled so macOS always has >= 1 valid layout.
        guard activateRegisteredLayout() else { return }

        for source in list {
            let id = stringProperty(source, key: kTISPropertyInputSourceID) ?? ""
            let name = stringProperty(source, key: kTISPropertyLocalizedName) ?? ""
            if !Self.matchesAltGrWEur(id: id, localizedName: name) {
                _ = TISDisableInputSource(source)
            }
        }
    }

    private func startObservingSystemChanges() {
        let dnc = DistributedNotificationCenter.default()
        let names: [Notification.Name] = [
            Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String)
        ]
        for name in names {
            distributedObservers.append(
                dnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.refresh()
                }
            )
        }
    }

    private func findAltGrWEurInputSources() -> [TISInputSource] {
        guard let rawList = TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource] else {
            return []
        }
        return rawList.filter { source in
            let id = stringProperty(source, key: kTISPropertyInputSourceID) ?? ""
            let name = stringProperty(source, key: kTISPropertyLocalizedName) ?? ""
            return Self.matchesAltGrWEur(id: id, localizedName: name)
        }
    }

    private func selectFallbackLayout() {
        let filter: CFDictionary = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource!,
            kTISPropertyInputSourceIsEnabled: kCFBooleanTrue!
        ] as CFDictionary

        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else {
            return
        }
        for source in list {
            let id = stringProperty(source, key: kTISPropertyInputSourceID) ?? ""
            let name = stringProperty(source, key: kTISPropertyLocalizedName) ?? ""
            if !Self.matchesAltGrWEur(id: id, localizedName: name) {
                _ = TISSelectInputSource(source)
                return
            }
        }
    }

    private func stringProperty(_ source: TISInputSource, key: CFString) -> String? {
        guard let ptr = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }

    private func boolProperty(_ source: TISInputSource, key: CFString) -> Bool {
        guard let ptr = TISGetInputSourceProperty(source, key) else { return false }
        return Unmanaged<CFBoolean>.fromOpaque(ptr).takeUnretainedValue() == kCFBooleanTrue
    }
}
