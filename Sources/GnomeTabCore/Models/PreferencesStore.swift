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
        static let initialAppSelection = "gnometab.initialAppSelection"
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
        static let mouseInteractionEnabled = "gnometab.mouseInteractionEnabled"
        static let windowTilingEnabled = "gnometab.windowTilingEnabled"
        static let superTilingModifier = "gnometab.superTilingModifier"
        static let thirdsTilingModifier = "gnometab.thirdsTilingModifier"
        static let tilingGap = "gnometab.tilingGap"
        static let scrollReverserEnabled = "gnometab.scrollReverserEnabled"
        static let reverseMouseScroll = "gnometab.reverseMouseScroll"
        static let reverseTrackpadScroll = "gnometab.reverseTrackpadScroll"
        static let reverseVerticalScroll = "gnometab.reverseVerticalScroll"
        static let reverseHorizontalScroll = "gnometab.reverseHorizontalScroll"
        static let autoActivateAltGrWEur = "gnometab.autoActivateAltGrWEur"
        static let enforceAltGrWEurAcrossApps = "gnometab.enforceAltGrWEurAcrossApps"
        static let reserveRightOptionForAltGr = "gnometab.reserveRightOptionForAltGr"
        static let externalKeyboardLinuxModifiers = "gnometab.externalKeyboardLinuxModifiers"
        static let macBookKeyboardLinuxModifiers = "gnometab.macBookKeyboardLinuxModifiers"
        static let macBookCopyPasteKey = "gnometab.macBookCopyPasteKey"
        static let didInitializeLaunchAtLogin = "gnometab.didInitializeLaunchAtLogin"
    }

    @Published public var triggerModifier: TriggerModifier {
        didSet { defaults.set(triggerModifier.rawValue, forKey: Keys.triggerModifier) }
    }

    @Published public var alsoInterceptCommandTab: Bool {
        didSet { defaults.set(alsoInterceptCommandTab, forKey: Keys.alsoInterceptCommandTab) }
    }

    @Published public var initialAppSelection: InitialAppSelection {
        didSet { defaults.set(initialAppSelection.rawValue, forKey: Keys.initialAppSelection) }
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

    @Published public var mouseInteractionEnabled: Bool {
        didSet { defaults.set(mouseInteractionEnabled, forKey: Keys.mouseInteractionEnabled) }
    }

    @Published public var windowTilingEnabled: Bool {
        didSet { defaults.set(windowTilingEnabled, forKey: Keys.windowTilingEnabled) }
    }

    @Published public var superTilingModifier: TilingModifier {
        didSet { defaults.set(superTilingModifier.rawValue, forKey: Keys.superTilingModifier) }
    }

    @Published public var thirdsTilingModifier: TilingModifier {
        didSet { defaults.set(thirdsTilingModifier.rawValue, forKey: Keys.thirdsTilingModifier) }
    }

    @Published public var tilingGap: Double {
        didSet { defaults.set(tilingGap, forKey: Keys.tilingGap) }
    }

    @Published public var scrollReverserEnabled: Bool {
        didSet { defaults.set(scrollReverserEnabled, forKey: Keys.scrollReverserEnabled) }
    }

    @Published public var reverseMouseScroll: Bool {
        didSet { defaults.set(reverseMouseScroll, forKey: Keys.reverseMouseScroll) }
    }

    @Published public var reverseTrackpadScroll: Bool {
        didSet { defaults.set(reverseTrackpadScroll, forKey: Keys.reverseTrackpadScroll) }
    }

    @Published public var reverseVerticalScroll: Bool {
        didSet { defaults.set(reverseVerticalScroll, forKey: Keys.reverseVerticalScroll) }
    }

    @Published public var reverseHorizontalScroll: Bool {
        didSet { defaults.set(reverseHorizontalScroll, forKey: Keys.reverseHorizontalScroll) }
    }

    @Published public var autoActivateAltGrWEur: Bool {
        didSet { defaults.set(autoActivateAltGrWEur, forKey: Keys.autoActivateAltGrWEur) }
    }

    @Published public var enforceAltGrWEurAcrossApps: Bool {
        didSet { defaults.set(enforceAltGrWEurAcrossApps, forKey: Keys.enforceAltGrWEurAcrossApps) }
    }

    @Published public var reserveRightOptionForAltGr: Bool {
        didSet { defaults.set(reserveRightOptionForAltGr, forKey: Keys.reserveRightOptionForAltGr) }
    }

    @Published public var externalKeyboardLinuxModifiers: Bool {
        didSet { defaults.set(externalKeyboardLinuxModifiers, forKey: Keys.externalKeyboardLinuxModifiers) }
    }

    @Published public var macBookKeyboardLinuxModifiers: Bool {
        didSet { defaults.set(macBookKeyboardLinuxModifiers, forKey: Keys.macBookKeyboardLinuxModifiers) }
    }

    @Published public var macBookCopyPasteKey: MacBookCopyPasteKey {
        didSet { defaults.set(macBookCopyPasteKey.rawValue, forKey: Keys.macBookCopyPasteKey) }
    }

    @Published public var launchAtLogin: Bool = false

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        self.triggerModifier = defaults.string(forKey: Keys.triggerModifier)
            .flatMap(TriggerModifier.init(rawValue:)) ?? .option
        self.alsoInterceptCommandTab = defaults.object(forKey: Keys.alsoInterceptCommandTab) as? Bool ?? true
        self.initialAppSelection = defaults.string(forKey: Keys.initialAppSelection)
            .flatMap(InitialAppSelection.init(rawValue:)) ?? .firstApp
        self.previewTrayBehavior = defaults.string(forKey: Keys.previewTrayBehavior)
            .flatMap(PreviewTrayBehavior.init(rawValue:)) ?? .manual
        self.showTrayForSingleWindow = defaults.object(forKey: Keys.showTrayForSingleWindow) as? Bool ?? true
        self.showAppsWithoutWindows = defaults.object(forKey: Keys.showAppsWithoutWindows) as? Bool ?? false
        self.includeMinimizedWindows = defaults.object(forKey: Keys.includeMinimizedWindows) as? Bool ?? true
        self.includeOtherSpacesWindows = defaults.object(forKey: Keys.includeOtherSpacesWindows) as? Bool ?? false
        self.screenMode = defaults.string(forKey: Keys.screenMode)
            .flatMap(SwitcherScreenMode.init(rawValue:)) ?? .activeScreen
        self.appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(SwitcherAppearance.init(rawValue:)) ?? .classicGnome
        self.appIconSize = defaults.object(forKey: Keys.appIconSize) as? Double ?? 76
        self.thumbnailMaxWidth = defaults.object(forKey: Keys.thumbnailMaxWidth) as? Double ?? 400
        self.showWindowCountBadge = defaults.object(forKey: Keys.showWindowCountBadge) as? Bool ?? true
        self.mouseInteractionEnabled = defaults.object(forKey: Keys.mouseInteractionEnabled) as? Bool ?? false
        self.windowTilingEnabled = defaults.object(forKey: Keys.windowTilingEnabled) as? Bool ?? true
        self.superTilingModifier = defaults.string(forKey: Keys.superTilingModifier)
            .flatMap(TilingModifier.init(rawValue:)) ?? .option
        self.thirdsTilingModifier = defaults.string(forKey: Keys.thirdsTilingModifier)
            .flatMap(TilingModifier.init(rawValue:)) ?? .option
        self.tilingGap = defaults.object(forKey: Keys.tilingGap) as? Double ?? 0
        self.scrollReverserEnabled = defaults.object(forKey: Keys.scrollReverserEnabled) as? Bool ?? true
        self.reverseMouseScroll = defaults.object(forKey: Keys.reverseMouseScroll) as? Bool ?? true
        self.reverseTrackpadScroll = defaults.object(forKey: Keys.reverseTrackpadScroll) as? Bool ?? false
        self.reverseVerticalScroll = defaults.object(forKey: Keys.reverseVerticalScroll) as? Bool ?? true
        self.reverseHorizontalScroll = defaults.object(forKey: Keys.reverseHorizontalScroll) as? Bool ?? false
        self.autoActivateAltGrWEur = defaults.object(forKey: Keys.autoActivateAltGrWEur) as? Bool ?? false
        self.enforceAltGrWEurAcrossApps = defaults.object(forKey: Keys.enforceAltGrWEurAcrossApps) as? Bool ?? false
        self.reserveRightOptionForAltGr = defaults.object(forKey: Keys.reserveRightOptionForAltGr) as? Bool ?? false
        self.externalKeyboardLinuxModifiers = defaults.object(forKey: Keys.externalKeyboardLinuxModifiers) as? Bool ?? false
        self.macBookKeyboardLinuxModifiers = defaults.object(forKey: Keys.macBookKeyboardLinuxModifiers) as? Bool ?? false
        self.macBookCopyPasteKey = defaults.string(forKey: Keys.macBookCopyPasteKey)
            .flatMap(MacBookCopyPasteKey.init(rawValue:)) ?? .control

        if Bundle.main.bundleURL.pathExtension == "app" {
            if defaults.object(forKey: Keys.didInitializeLaunchAtLogin) == nil {
                defaults.set(true, forKey: Keys.didInitializeLaunchAtLogin)
                setLaunchAtLogin(true)
            } else {
                self.launchAtLogin = SMAppService.mainApp.status == .enabled
            }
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
        alsoInterceptCommandTab = true
        initialAppSelection = .firstApp
        previewTrayBehavior = .manual
        showTrayForSingleWindow = true
        showAppsWithoutWindows = false
        includeMinimizedWindows = true
        includeOtherSpacesWindows = false
        screenMode = .activeScreen
        appearance = .classicGnome
        appIconSize = 76
        thumbnailMaxWidth = 400
        showWindowCountBadge = true
        mouseInteractionEnabled = false
        windowTilingEnabled = true
        superTilingModifier = .option
        thirdsTilingModifier = .option
        tilingGap = 0
        scrollReverserEnabled = true
        reverseMouseScroll = true
        reverseTrackpadScroll = false
        reverseVerticalScroll = true
        reverseHorizontalScroll = false
        autoActivateAltGrWEur = false
        enforceAltGrWEurAcrossApps = false
        reserveRightOptionForAltGr = false
        externalKeyboardLinuxModifiers = false
        macBookKeyboardLinuxModifiers = false
        macBookCopyPasteKey = .control
        setLaunchAtLogin(true)
    }
}
