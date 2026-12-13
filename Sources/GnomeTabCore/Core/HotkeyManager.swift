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

        // 2. Suppress stray keyUp events for keys consumed while switcher is open.
        if type == .keyUp {
            if isOpen && isConsumedNavigationKey(keyCode) {
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        let hasShift = flags.contains(.maskShift)

        // 3. When switcher is CLOSED, listen for trigger modifier + Tab or key-above-Tab.
        if !isOpen {
            if let matchedModifier = matchingTriggerModifier(for: flags) {
                if keyCode == KeyCode.tab {
                    activeSessionModifier = matchedModifier
                    onAction(.openApps(reverse: hasShift, modifier: matchedModifier))
                    return nil
                }
                if keyCode == KeyCode.ansiGrave || keyCode == KeyCode.isoSection {
                    activeSessionModifier = matchedModifier
                    onAction(.openCurrentAppWindows(reverse: hasShift, modifier: matchedModifier))
                    return nil
                }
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
