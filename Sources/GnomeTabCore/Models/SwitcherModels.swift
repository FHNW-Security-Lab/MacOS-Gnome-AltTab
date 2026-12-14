import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Trigger modifier key used to invoke and hold the application switcher.
public enum TriggerModifier: String, CaseIterable, Codable, Identifiable, Sendable {
    case option = "option"
    case command = "command"
    case control = "control"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .option: return "Option (⌥ Alt)"
        case .command: return "Command (⌘)"
        case .control: return "Control (⌃)"
        }
    }

    public var symbol: String {
        switch self {
        case .option: return "⌥"
        case .command: return "⌘"
        case .control: return "⌃"
        }
    }

    public var cgEventFlag: CGEventFlags {
        switch self {
        case .option: return .maskAlternate
        case .command: return .maskCommand
        case .control: return .maskControl
        }
    }
}

/// Controls when the window thumbnail tray appears below the selected app icon.
public enum PreviewTrayBehavior: String, CaseIterable, Codable, Identifiable, Sendable {
    case manual = "manual"
    case immediate = "immediate"
    case shortDelay = "shortDelay"
    case gnomeDelay = "gnomeDelay"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .manual: return "Hidden by default (open on ↓ or ~ / `)"
        case .immediate: return "Show immediately"
        case .shortDelay: return "Show after 150 ms"
        case .gnomeDelay: return "Show after 450 ms (Classic GNOME)"
        }
    }

    public var delaySeconds: TimeInterval? {
        switch self {
        case .manual: return nil
        case .immediate: return 0
        case .shortDelay: return 0.15
        case .gnomeDelay: return 0.45
        }
    }
}

/// Controls which application tile is initially highlighted when opening the app switcher.
public enum InitialAppSelection: String, CaseIterable, Codable, Identifiable, Sendable {
    case firstApp = "firstApp"
    case secondApp = "secondApp"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .firstApp: return "First (current) app"
        case .secondApp: return "Second (previous) app"
        }
    }
}

/// Controls which display shows the switcher overlay.
public enum SwitcherScreenMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case activeScreen = "activeScreen"
    case mouseScreen = "mouseScreen"
    case mainScreen = "mainScreen"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .activeScreen: return "Screen with active window"
        case .mouseScreen: return "Screen with mouse pointer"
        case .mainScreen: return "Primary display"
        }
    }
}

/// Visual theme for the floating GNOME switcher panels.
public enum SwitcherAppearance: String, CaseIterable, Codable, Identifiable, Sendable {
    case classicGnome = "classicGnome"
    case frostedDark = "frostedDark"
    case midnightGlass = "midnightGlass"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classicGnome: return "Classic GNOME Dark"
        case .frostedDark: return "Frosted Charcoal"
        case .midnightGlass: return "Midnight Glass"
        }
    }
}

/// Modifier key combination used for GNOME-style window tiling shortcuts.
public enum TilingModifier: String, CaseIterable, Codable, Identifiable, Sendable {
    case command = "command"
    case option = "option"
    case controlOption = "controlOption"
    case controlCommand = "controlCommand"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .command: return "Super / Command (⌘)"
        case .option: return "Alt / Option (⌥)"
        case .controlOption: return "Control + Option (⌃⌥)"
        case .controlCommand: return "Control + Command (⌃⌘)"
        }
    }

    public var symbol: String {
        switch self {
        case .command: return "⌘"
        case .option: return "⌥"
        case .controlOption: return "⌃⌥"
        case .controlCommand: return "⌃⌘"
        }
    }

    public var cgEventFlags: CGEventFlags {
        switch self {
        case .command: return .maskCommand
        case .option: return .maskAlternate
        case .controlOption: return [.maskControl, .maskAlternate]
        case .controlCommand: return [.maskControl, .maskCommand]
        }
    }
}

/// Window tiling and sizing actions triggered via global shortcuts.
public enum WindowTileAction: String, CaseIterable, Equatable, Sendable {
    case leftHalf
    case rightHalf
    case maximize
    case restore
    case leftThird
    case middleThird
    case rightThird
}

/// Which physical key on the built-in MacBook keyboard acts as Copy/Paste (⌘ Command) when Linux remapping is enabled.
public enum MacBookCopyPasteKey: String, CaseIterable, Codable, Identifiable, Sendable {
    case fn = "fn"
    case control = "control"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fn: return "Fn (bottom-left corner)"
        case .control: return "Control (⌃)"
        }
    }
}

/// Represents a single macOS window belonging to an application.
public struct WindowItem: Identifiable, Equatable {
    public let id: String
    public let windowID: CGWindowID
    public let pid: pid_t
    public var title: String
    public var bounds: CGRect
    public var isMinimized: Bool
    public var isOnOtherSpace: Bool
    public var isFullscreen: Bool
    public var axElement: AXUIElement?
    public var thumbnail: NSImage?
    public var lastFocusedAt: Date

    public init(
        windowID: CGWindowID,
        pid: pid_t,
        title: String,
        bounds: CGRect,
        isMinimized: Bool = false,
        isOnOtherSpace: Bool = false,
        isFullscreen: Bool = false,
        axElement: AXUIElement? = nil,
        thumbnail: NSImage? = nil,
        lastFocusedAt: Date = .distantPast
    ) {
        self.id = windowID != 0 ? "win-\(windowID)" : "ax-\(pid)-\(UUID().uuidString)"
        self.windowID = windowID
        self.pid = pid
        self.title = title
        self.bounds = bounds
        self.isMinimized = isMinimized
        self.isOnOtherSpace = isOnOtherSpace
        self.isFullscreen = isFullscreen
        self.axElement = axElement
        self.thumbnail = thumbnail
        self.lastFocusedAt = lastFocusedAt
    }

    public static func == (lhs: WindowItem, rhs: WindowItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.windowID == rhs.windowID &&
        lhs.pid == rhs.pid &&
        lhs.title == rhs.title &&
        lhs.bounds == rhs.bounds &&
        lhs.isMinimized == rhs.isMinimized &&
        lhs.isOnOtherSpace == rhs.isOnOtherSpace &&
        lhs.isFullscreen == rhs.isFullscreen &&
        lhs.thumbnail === rhs.thumbnail
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled Window" : trimmed
    }

    public var aspectRatio: CGFloat {
        guard bounds.height > 1, bounds.width > 1 else { return 16.0 / 10.0 }
        let ratio = bounds.width / bounds.height
        return min(max(ratio, 0.55), 2.4)
    }
}

/// Represents a grouped application with its open windows sorted by MRU.
public struct AppGroup: Identifiable, Equatable {
    public let id: pid_t
    public let pid: pid_t
    public let bundleIdentifier: String?
    public let name: String
    public let icon: NSImage
    public let isHidden: Bool
    public let isActive: Bool
    public var windows: [WindowItem]
    public var lastActiveAt: Date

    public init(
        pid: pid_t,
        bundleIdentifier: String?,
        name: String,
        icon: NSImage,
        isHidden: Bool = false,
        isActive: Bool = false,
        windows: [WindowItem],
        lastActiveAt: Date = .distantPast
    ) {
        self.id = pid
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.icon = icon
        self.isHidden = isHidden
        self.isActive = isActive
        self.windows = windows
        self.lastActiveAt = lastActiveAt
    }

    public static func == (lhs: AppGroup, rhs: AppGroup) -> Bool {
        lhs.pid == rhs.pid &&
        lhs.name == rhs.name &&
        lhs.isHidden == rhs.isHidden &&
        lhs.isActive == rhs.isActive &&
        lhs.windows == rhs.windows
    }
}

/// Which level of the GNOME switcher currently owns keyboard navigation.
public enum SwitcherFocusLevel: Equatable, Sendable {
    case apps
    case windows
}

/// Complete observable UI snapshot for the switcher overlay.
public final class SwitcherState: ObservableObject {
    @Published public var isVisible: Bool = false
    @Published public var apps: [AppGroup] = []
    @Published public var selectedAppIndex: Int = 0
    @Published public var selectedWindowIndex: Int = 0
    @Published public var focusLevel: SwitcherFocusLevel = .apps
    @Published public var isTrayVisible: Bool = false
    @Published public var isStickyMode: Bool = false
    @Published public var hasScreenRecordingPermission: Bool = true
    @Published public var hasAccessibilityPermission: Bool = true

    public init() {}

    public var selectedApp: AppGroup? {
        guard apps.indices.contains(selectedAppIndex) else { return nil }
        return apps[selectedAppIndex]
    }

    public var selectedWindow: WindowItem? {
        guard let app = selectedApp, app.windows.indices.contains(selectedWindowIndex) else {
            return selectedApp?.windows.first
        }
        return app.windows[selectedWindowIndex]
    }

    /// Updates a thumbnail image in-place for a given window ID.
    public func updateThumbnail(for windowID: CGWindowID, image: NSImage) {
        for appIdx in apps.indices {
            if let winIdx = apps[appIdx].windows.firstIndex(where: { $0.windowID == windowID }) {
                apps[appIdx].windows[winIdx].thumbnail = image
                return
            }
        }
    }
}
