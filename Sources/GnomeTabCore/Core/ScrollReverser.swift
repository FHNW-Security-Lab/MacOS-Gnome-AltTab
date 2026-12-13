import CoreGraphics
import Foundation

/// Input device classification for macOS scroll wheel events.
public enum ScrollDeviceKind: Equatable, Sendable {
    case trackpad
    case mouse
}

/// Pure, testable decision logic for independent mouse vs. trackpad scroll reversal.
public struct ScrollReverserConfig: Equatable, Sendable {
    public let enabled: Bool
    public let reverseMouse: Bool
    public let reverseTrackpad: Bool
    public let reverseVertical: Bool
    public let reverseHorizontal: Bool

    public init(
        enabled: Bool,
        reverseMouse: Bool,
        reverseTrackpad: Bool,
        reverseVertical: Bool,
        reverseHorizontal: Bool
    ) {
        self.enabled = enabled
        self.reverseMouse = reverseMouse
        self.reverseTrackpad = reverseTrackpad
        self.reverseVertical = reverseVertical
        self.reverseHorizontal = reverseHorizontal
    }

    public init(preferences: PreferencesStore) {
        self.enabled = preferences.scrollReverserEnabled
        self.reverseMouse = preferences.reverseMouseScroll
        self.reverseTrackpad = preferences.reverseTrackpadScroll
        self.reverseVertical = preferences.reverseVerticalScroll
        self.reverseHorizontal = preferences.reverseHorizontalScroll
    }

    /// Distinguishes Trackpad gestures (continuous with active scroll/momentum phases) from Mouse scroll wheels
    /// (discrete non-continuous wheels or smooth-scroll mouse drivers without trackpad phases).
    public static func classify(
        isContinuous: Bool,
        scrollPhase: Int64,
        momentumPhase: Int64
    ) -> ScrollDeviceKind {
        if isContinuous && (scrollPhase != 0 || momentumPhase != 0) {
            return .trackpad
        }
        return .mouse
    }

    public func shouldReverse(device: ScrollDeviceKind) -> Bool {
        guard enabled && (reverseVertical || reverseHorizontal) else { return false }
        switch device {
        case .mouse: return reverseMouse
        case .trackpad: return reverseTrackpad
        }
    }
}

/// Independent Mouse vs. Trackpad (Touchpad) scroll direction reverser backed by a dedicated CGEventTap.
/// Only installs its event tap while enabled so there is zero overhead when turned off.
public final class ScrollReverser {
    private let preferences: PreferencesStore
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    public private(set) var isRunning: Bool = false

    public init(preferences: PreferencesStore) {
        self.preferences = preferences
    }

    deinit {
        stop()
    }

    /// Reads macOS's global "Natural scrolling" setting (`com.apple.swipescrolldirection`).
    public static func isSystemNaturalScrollingEnabled() -> Bool {
        if let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain),
           let value = global["com.apple.swipescrolldirection"] as? Bool {
            return value
        }
        return true
    }

    /// Synchronizes tap lifecycle with current preferences and Accessibility permission.
    public func syncWithPreferences() {
        if preferences.scrollReverserEnabled {
            start()
        } else {
            stop()
        }
    }

    /// Installs and enables the dedicated `.scrollWheel` CGEventTap.
    @discardableResult
    public func start() -> Bool {
        guard preferences.scrollReverserEnabled else {
            stop()
            return false
        }

        if isRunning, let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
            return true
        }
        stop()

        let mask: CGEventMask = (1 << CGEventType.scrollWheel.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let reverser = Unmanaged<ScrollReverser>.fromOpaque(refcon).takeUnretainedValue()
                return reverser.handleEvent(type: type, event: event)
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
        isRunning = false
    }

    /// Negates scroll deltas in-place in the exact order CoreGraphics requires:
    /// read all values first, then write integer delta -> fixed-point delta -> pixel point delta
    /// so smooth trackpad/mouse precision is never clobbered by legacy integer delta scaling.
    public static func reverseDeltas(
        in event: CGEvent,
        reverseVertical: Bool,
        reverseHorizontal: Bool
    ) {
        if reverseVertical {
            let delta1 = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            let fixedPt1 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
            let point1 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)

            event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -delta1)
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fixedPt1)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -point1)
        }

        if reverseHorizontal {
            let delta2 = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
            let fixedPt2 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
            let point2 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)

            event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -delta2)
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -fixedPt2)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -point2)
        }
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .scrollWheel else {
            return Unmanaged.passUnretained(event)
        }

        let config = ScrollReverserConfig(preferences: preferences)
        guard config.enabled else {
            return Unmanaged.passUnretained(event)
        }

        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let scrollPhase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let momentumPhase = event.getIntegerValueField(.scrollWheelEventMomentumPhase)

        let device = ScrollReverserConfig.classify(
            isContinuous: isContinuous,
            scrollPhase: scrollPhase,
            momentumPhase: momentumPhase
        )

        if config.shouldReverse(device: device) {
            Self.reverseDeltas(
                in: event,
                reverseVertical: config.reverseVertical,
                reverseHorizontal: config.reverseHorizontal
            )
        }

        return Unmanaged.passUnretained(event)
    }
}
