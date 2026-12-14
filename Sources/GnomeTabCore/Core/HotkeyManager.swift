import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Actions emitted by the global keyboard event tap.
public enum HotkeyAction: Equatable {
    case openApps(reverse: Bool, modifier: TriggerModifier)
    case openCurrentAppWindows(reverse: Bool, modifier: TriggerModifier)
    case stepApp(reverse: Bool)
    case stepWindow(reverse: Bool)
    case navigateLeft
    case navigateRight
    case enterWindowTray
    case exitWindowTray
    case commitAndClose
    case cancel
    case quitSelectedApp
    case closeSelectedWindow
    case toggleHideSelectedApp
    case toggleMinimizeSelectedWindow
    case tileFocusedWindow(WindowTileAction)
}

/// Global CGEventTap interceptor handling Option/Command/Control + Tab / ` and switcher navigation keys.
public final class HotkeyManager {
    private let preferences: PreferencesStore
    private let isSwitcherOpen: () -> Bool
    private let isStickyMode: () -> Bool
    private let onAction: (HotkeyAction) -> Void

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var activeSessionModifier: TriggerModifier?
    private var consumedTilingKeyCodes = Set<Int64>()

    public private(set) var isRunning: Bool = false

    // Virtual key codes (Carbon HIToolbox)
    private enum KeyCode {
        static let tab: Int64 = Int64(kVK_Tab)                 // 48
        static let ansiGrave: Int64 = Int64(kVK_ANSI_Grave)    // 50 (` / ~)
        static let isoSection: Int64 = Int64(kVK_ISO_Section)  // 10 (key above Tab on ISO/EU keyboards)
        static let escape: Int64 = Int64(kVK_Escape)           // 53
        static let returnKey: Int64 = Int64(kVK_Return)        // 36
        static let keypadEnter: Int64 = Int64(kVK_ANSI_KeypadEnter) // 76
        static let space: Int64 = Int64(kVK_Space)             // 49
        static let leftArrow: Int64 = Int64(kVK_LeftArrow)     // 123
        static let rightArrow: Int64 = Int64(kVK_RightArrow)   // 124
        static let downArrow: Int64 = Int64(kVK_DownArrow)     // 125
        static let upArrow: Int64 = Int64(kVK_UpArrow)         // 126
        static let key1: Int64 = Int64(kVK_ANSI_1)             // 18
        static let key2: Int64 = Int64(kVK_ANSI_2)             // 19
        static let key3: Int64 = Int64(kVK_ANSI_3)             // 20
        static let keypad1: Int64 = Int64(kVK_ANSI_Keypad1)    // 83
        static let keypad2: Int64 = Int64(kVK_ANSI_Keypad2)    // 84
        static let keypad3: Int64 = Int64(kVK_ANSI_Keypad3)    // 85
        static let keyQ: Int64 = Int64(kVK_ANSI_Q)             // 12
        static let keyW: Int64 = Int64(kVK_ANSI_W)             // 13
        static let keyH: Int64 = Int64(kVK_ANSI_H)             // 4
        static let keyM: Int64 = Int64(kVK_ANSI_M)             // 46
    }

    public init(
        preferences: PreferencesStore,
        isSwitcherOpen: @escaping () -> Bool,
        isStickyMode: @escaping () -> Bool,
        onAction: @escaping (HotkeyAction) -> Void
    ) {
        self.preferences = preferences
        self.isSwitcherOpen = isSwitcherOpen
        self.isStickyMode = isStickyMode
        self.onAction = onAction
    }

    deinit {
        stop()
    }

    /// Attempts to install and enable the global CGEventTap. Returns true if active.
    @discardableResult
    public func start() -> Bool {
        if isRunning, let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
            return true
        }
        stop()

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(refcon).takeUnretainedValue()
                return manager.handleEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: refcon
        ) else {
            isRunning = false
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.isRunning = true
        return true
    }

    public func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        activeSessionModifier = nil
        consumedTilingKeyCodes.removeAll()
        isRunning = false
    }

    public func clearActiveSession() {
        activeSessionModifier = nil
    }

    private func handleEvent(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        // Automatically recover if macOS temporarily disables the event tap due to sleep or timeout.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let flags = event.flags
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let isOpen = isSwitcherOpen()

        // 1. Handle modifier release while the switcher is open (non-sticky mode).
        if type == .flagsChanged {
            if isOpen && !isStickyMode() {
                let heldModifier = activeSessionModifier ?? preferences.triggerModifier
                if !flags.contains(heldModifier.cgEventFlag) {
                    activeSessionModifier = nil
                    onAction(.commitAndClose)
                }
            } else if !isOpen {
                activeSessionModifier = nil
            }
            return Unmanaged.passUnretained(event)
        }

        // 2. Suppress stray keyUp events for keys consumed while switcher is open or by window tiling.
        if type == .keyUp {
            if consumedTilingKeyCodes.remove(keyCode) != nil {
                return nil
            }
            if isOpen && isConsumedNavigationKey(keyCode) {
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        let hasShift = flags.contains(.maskShift)

        // 3. When switcher is CLOSED, listen for trigger modifier + Tab / key-above-Tab and window tiling hotkeys.
        if !isOpen {
            let isRightOptionOnly = Self.isRightOptionOnly(flags: flags)

            if let matchedModifier = matchingTriggerModifier(for: flags) {
                if keyCode == KeyCode.tab {
                    activeSessionModifier = matchedModifier
                    onAction(.openApps(reverse: hasShift, modifier: matchedModifier))
                    return nil
                }
                if keyCode == KeyCode.ansiGrave || keyCode == KeyCode.isoSection {
                    // When Right Option is reserved for AltGr WEur, let Right Option + ` / § type symbols (| / `).
                    if !(preferences.reserveRightOptionForAltGr && matchedModifier == .option && isRightOptionOnly) {
                        activeSessionModifier = matchedModifier
                        onAction(.openCurrentAppWindows(reverse: hasShift, modifier: matchedModifier))
                        return nil
                    }
                }
            }

            if preferences.windowTilingEnabled, let tileAction = matchingTileAction(keyCode: keyCode, flags: flags) {
                consumedTilingKeyCodes.insert(keyCode)
                let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                if !isRepeat {
                    onAction(.tileFocusedWindow(tileAction))
                }
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        // 4. When switcher is OPEN, intercept navigation and window action keys.
        switch keyCode {
        case KeyCode.tab:
            onAction(.stepApp(reverse: hasShift))
            return nil
        case KeyCode.ansiGrave, KeyCode.isoSection:
            onAction(.stepWindow(reverse: hasShift))
            return nil
        case KeyCode.rightArrow:
            onAction(.navigateRight)
            return nil
        case KeyCode.leftArrow:
            onAction(.navigateLeft)
            return nil
        case KeyCode.downArrow:
            onAction(.enterWindowTray)
            return nil
        case KeyCode.upArrow:
            onAction(.exitWindowTray)
            return nil
        case KeyCode.escape:
            activeSessionModifier = nil
            onAction(.cancel)
            return nil
        case KeyCode.returnKey, KeyCode.keypadEnter, KeyCode.space:
            activeSessionModifier = nil
            onAction(.commitAndClose)
            return nil
        case KeyCode.keyQ:
            onAction(.quitSelectedApp)
            return nil
        case KeyCode.keyW:
            onAction(.closeSelectedWindow)
            return nil
        case KeyCode.keyH:
            onAction(.toggleHideSelectedApp)
            return nil
        case KeyCode.keyM:
            onAction(.toggleMinimizeSelectedWindow)
            return nil
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// Checks whether the currently held modifiers match a configured trigger modifier (ignoring Shift, Caps Lock, Fn).
    private func matchingTriggerModifier(for flags: CGEventFlags) -> TriggerModifier? {
        let relevantMask: CGEventFlags = [.maskAlternate, .maskCommand, .maskControl]
        let activeRelevant = flags.intersection(relevantMask)

        let primary = preferences.triggerModifier
        if activeRelevant == primary.cgEventFlag {
            return primary
        }

        if preferences.alsoInterceptCommandTab && primary != .command && activeRelevant == .maskCommand {
            return .command
        }

        return nil
    }

    /// Returns true when Right Option (AltGr) is held and Left Option is not held (device-dependent IOKit flag bits).
    public static func isRightOptionOnly(flags: CGEventFlags) -> Bool {
        let leftOptionBit: UInt64 = 0x00000020   // NX_DEVICELALTKEYMASK
        let rightOptionBit: UInt64 = 0x00000040  // NX_DEVICERALTKEYMASK
        let raw = flags.rawValue
        return (raw & rightOptionBit) != 0 && (raw & leftOptionBit) == 0
    }

    /// Matches global GNOME window tiling shortcuts (Super+Arrows for halves/maximize/restore, Alt+1/2/3 for thirds).
    /// Requires exact modifier match including Shift absence so text-selection shortcuts like Cmd+Shift+Left pass through.
    private func matchingTileAction(keyCode: Int64, flags: CGEventFlags) -> WindowTileAction? {
        let exactModifierMask: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        let activeModifiers = flags.intersection(exactModifierMask)
        let reserveRightOpt = preferences.reserveRightOptionForAltGr && Self.isRightOptionOnly(flags: flags)

        if activeModifiers == preferences.superTilingModifier.cgEventFlags {
            if !(reserveRightOpt && preferences.superTilingModifier == .option) {
                switch keyCode {
                case KeyCode.leftArrow: return .leftHalf
                case KeyCode.rightArrow: return .rightHalf
                case KeyCode.upArrow: return .maximize
                case KeyCode.downArrow: return .restore
                default: break
                }
            }
        }

        if activeModifiers == preferences.thirdsTilingModifier.cgEventFlags {
            if !(reserveRightOpt && preferences.thirdsTilingModifier == .option) {
                switch keyCode {
                case KeyCode.key1, KeyCode.keypad1: return .leftThird
                case KeyCode.key2, KeyCode.keypad2: return .middleThird
                case KeyCode.key3, KeyCode.keypad3: return .rightThird
                default: break
                }
            }
        }

        return nil
    }

    private func isConsumedNavigationKey(_ keyCode: Int64) -> Bool {
        switch keyCode {
        case KeyCode.tab, KeyCode.ansiGrave, KeyCode.isoSection,
             KeyCode.leftArrow, KeyCode.rightArrow, KeyCode.upArrow, KeyCode.downArrow,
             KeyCode.escape, KeyCode.returnKey, KeyCode.keypadEnter, KeyCode.space,
             KeyCode.keyQ, KeyCode.keyW, KeyCode.keyH, KeyCode.keyM:
            return true
        default:
            return false
        }
    }
}
