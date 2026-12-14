import AppKit
import Carbon
import Combine
import Foundation

/// Live installation & activation state for the bundled AltGr WEur v1.5 keyboard layout.
public struct KeyboardLayoutStatus: Equatable, Sendable {
    public let isInstalledInSystem: Bool
    public let isInstalledInUser: Bool
    public let isRegistered: Bool
    public let isEnabled: Bool
    public let isSelected: Bool
    public let currentLayoutName: String

    public var isInstalled: Bool {
        isInstalledInSystem || isInstalledInUser || isRegistered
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
        currentLayoutName: String = ""
    ) {
        self.isInstalledInSystem = isInstalledInSystem
        self.isInstalledInUser = isInstalledInUser
        self.isRegistered = isRegistered
        self.isEnabled = isEnabled
        self.isSelected = isSelected
        self.currentLayoutName = currentLayoutName
    }
}

/// Manages installing, registering, enabling, and activating the bundled AltGr WEur v1.5 keyboard layout via macOS Text Input Sources.
public final class KeyboardLayoutManager: ObservableObject {
    public static let shared = KeyboardLayoutManager()

    public static let layoutFileName = "altgr-weur.keylayout"
    public static let iconFileName = "altgr-weur.icns"
    public static let layoutLocalizedName = "AltGr WEur v1.5"
    public static let layoutInputSourceID = "org.unknown.keylayout.AltGrWEurv15"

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

    /// Locates the bundled `altgr-weur.keylayout` inside the `.app` bundle (or source tree during development).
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

    /// Refreshes installation, registration, enabled, and selected status from disk + Carbon TIS.
    public func refresh() {
        let systemFile = systemLayoutsDir.appendingPathComponent(Self.layoutFileName)
        let userFile = userLayoutsDir.appendingPathComponent(Self.layoutFileName)

        let inSystem = fileManager.fileExists(atPath: systemFile.path)
        let inUser = fileManager.fileExists(atPath: userFile.path)

        var isRegistered = false
        var isEnabled = false
        var isSelected = false

        if let source = findAltGrWEurInputSource() {
            isRegistered = true
            isEnabled = boolProperty(source, key: kTISPropertyInputSourceIsEnabled)
            isSelected = boolProperty(source, key: kTISPropertyInputSourceIsSelected)
        }

        let currentName: String
        if let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() {
            currentName = stringProperty(current, key: kTISPropertyLocalizedName) ?? "Unknown"
        } else {
            currentName = "Unknown"
        }

        status = KeyboardLayoutStatus(
            isInstalledInSystem: inSystem,
            isInstalledInUser: inUser,
            isRegistered: isRegistered,
            isEnabled: isEnabled,
            isSelected: isSelected,
            currentLayoutName: currentName
        )
    }

    /// Copies the bundled layout into `~/Library/Keyboard Layouts` if not already installed, registers it with macOS,
    /// enables it in Input Sources, and switches the active keyboard layout to AltGr WEur v1.5.
    @discardableResult
    public func installAndActivate(
        sourceLayoutURL: URL? = nil,
        sourceIconURL: URL? = nil,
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

        if let url = installedURL {
            _ = TISRegisterInputSource(url as CFURL)
        }

        let activated = activateRegisteredLayout()
        refresh()

        if activated {
            lastFeedbackMessage = "AltGr WEur v1.5 is now active."
            return true
        }

        // macOS occasionally needs a brief moment to index a brand-new ~/Library/Keyboard Layouts file.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            if self.activateRegisteredLayout() {
                self.lastFeedbackMessage = "AltGr WEur v1.5 is now active."
            } else {
                self.lastFeedbackMessage = "Installed to ~/Library/Keyboard Layouts. If macOS doesn't activate it immediately, open Keyboard Settings → Input Sources or log out and back in."
            }
            self.refresh()
        }
        return false
    }

    /// Enables and selects an already-registered AltGr WEur v1.5 input source.
    @discardableResult
    public func activateRegisteredLayout() -> Bool {
        guard let source = findAltGrWEurInputSource() else { return false }
        let enableStatus = TISEnableInputSource(source)
        let selectStatus = TISSelectInputSource(source)
        return (enableStatus == noErr || boolProperty(source, key: kTISPropertyInputSourceIsEnabled)) && selectStatus == noErr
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

        if !status.isInstalledInSystem, let source = findAltGrWEurInputSource() {
            if boolProperty(source, key: kTISPropertyInputSourceIsSelected) {
                selectFallbackLayout()
            }
            _ = TISDisableInputSource(source)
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

    private func findAltGrWEurInputSource() -> TISInputSource? {
        guard let rawList = TISCreateInputSourceList(nil, true)?.takeRetainedValue() as? [TISInputSource] else {
            return nil
        }
        return rawList.first { source in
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
