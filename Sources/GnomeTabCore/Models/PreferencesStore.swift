import Combine
import Foundation
import ServiceManagement

/// Persistent user preferences for GnomeTab.
public final class PreferencesStore: ObservableObject {
    public static let shared = PreferencesStore()

    private let defaults: UserDefaults

    private enum Keys {
        static let triggerModifier = "gnometab.triggerModifier"
        static let alsoInterceptCommandTab = "gnometab.alsoInterceptCommandTab"
        static let previewTrayBehavior = "gnometab.previewTrayBehavior"
        static let showTrayForSingleWindow = "gnometab.showTrayForSingleWindow"
        static let showAppsWithoutWindows = "gnometab.showAppsWithoutWindows"
        static let includeMinimizedWindows = "gnometab.includeMinimizedWindows"
        static let includeOtherSpacesWindows = "gnometab.includeOtherSpacesWindows"
        static let screenMode = "gnometab.screenMode"
        static let appearance = "gnometab.appearance"
        static let appIconSize = "gnometab.appIconSize"
        static let thumbnailMaxWidth = "gnometab.thumbnailMaxWidth"
        static let showWindowCountBadge = "gnometab.showWindowCountBadge"
        static let hoverSelectsItem = "gnometab.hoverSelectsItem"
    }

    @Published public var triggerModifier: TriggerModifier {
        didSet { defaults.set(triggerModifier.rawValue, forKey: Keys.triggerModifier) }
    }

    @Published public var alsoInterceptCommandTab: Bool {
        didSet { defaults.set(alsoInterceptCommandTab, forKey: Keys.alsoInterceptCommandTab) }
    }

    @Published public var previewTrayBehavior: PreviewTrayBehavior {
        didSet { defaults.set(previewTrayBehavior.rawValue, forKey: Keys.previewTrayBehavior) }
    }

    @Published public var showTrayForSingleWindow: Bool {
        didSet { defaults.set(showTrayForSingleWindow, forKey: Keys.showTrayForSingleWindow) }
    }

    @Published public var showAppsWithoutWindows: Bool {
        didSet { defaults.set(showAppsWithoutWindows, forKey: Keys.showAppsWithoutWindows) }
    }

    @Published public var includeMinimizedWindows: Bool {
        didSet { defaults.set(includeMinimizedWindows, forKey: Keys.includeMinimizedWindows) }
    }

    @Published public var includeOtherSpacesWindows: Bool {
        didSet { defaults.set(includeOtherSpacesWindows, forKey: Keys.includeOtherSpacesWindows) }
    }

    @Published public var screenMode: SwitcherScreenMode {
        didSet { defaults.set(screenMode.rawValue, forKey: Keys.screenMode) }
    }

    @Published public var appearance: SwitcherAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    @Published public var appIconSize: Double {
        didSet { defaults.set(appIconSize, forKey: Keys.appIconSize) }
    }

    @Published public var thumbnailMaxWidth: Double {
        didSet { defaults.set(thumbnailMaxWidth, forKey: Keys.thumbnailMaxWidth) }
    }

    @Published public var showWindowCountBadge: Bool {
        didSet { defaults.set(showWindowCountBadge, forKey: Keys.showWindowCountBadge) }
    }

    @Published public var hoverSelectsItem: Bool {
        didSet { defaults.set(hoverSelectsItem, forKey: Keys.hoverSelectsItem) }
    }

    @Published public var launchAtLogin: Bool = false

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        self.triggerModifier = defaults.string(forKey: Keys.triggerModifier)
            .flatMap(TriggerModifier.init(rawValue:)) ?? .option
        self.alsoInterceptCommandTab = defaults.object(forKey: Keys.alsoInterceptCommandTab) as? Bool ?? false
        self.previewTrayBehavior = defaults.string(forKey: Keys.previewTrayBehavior)
            .flatMap(PreviewTrayBehavior.init(rawValue:)) ?? .immediate
        self.showTrayForSingleWindow = defaults.object(forKey: Keys.showTrayForSingleWindow) as? Bool ?? true
        self.showAppsWithoutWindows = defaults.object(forKey: Keys.showAppsWithoutWindows) as? Bool ?? false
        self.includeMinimizedWindows = defaults.object(forKey: Keys.includeMinimizedWindows) as? Bool ?? true
        self.includeOtherSpacesWindows = defaults.object(forKey: Keys.includeOtherSpacesWindows) as? Bool ?? true
        self.screenMode = defaults.string(forKey: Keys.screenMode)
            .flatMap(SwitcherScreenMode.init(rawValue:)) ?? .activeScreen
        self.appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(SwitcherAppearance.init(rawValue:)) ?? .classicGnome
        self.appIconSize = defaults.object(forKey: Keys.appIconSize) as? Double ?? 76
        self.thumbnailMaxWidth = defaults.object(forKey: Keys.thumbnailMaxWidth) as? Double ?? 270
        self.showWindowCountBadge = defaults.object(forKey: Keys.showWindowCountBadge) as? Bool ?? false
        self.hoverSelectsItem = defaults.object(forKey: Keys.hoverSelectsItem) as? Bool ?? true

        if Bundle.main.bundleURL.pathExtension == "app" {
            self.launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            launchAtLogin = false
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    public func resetDefaults() {
        triggerModifier = .option
        alsoInterceptCommandTab = false
        previewTrayBehavior = .immediate
        showTrayForSingleWindow = true
        showAppsWithoutWindows = false
        includeMinimizedWindows = true
        includeOtherSpacesWindows = true
        screenMode = .activeScreen
        appearance = .classicGnome
        appIconSize = 76
        thumbnailMaxWidth = 270
        showWindowCountBadge = false
        hoverSelectsItem = true
    }
}
