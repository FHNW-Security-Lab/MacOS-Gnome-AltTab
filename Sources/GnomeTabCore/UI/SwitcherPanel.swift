import AppKit
import SwiftUI

/// Borderless, floating, non-activating overlay NSPanel that displays GnomeTab above all windows and Spaces.
public final class SwitcherPanel: NSPanel {
    public init<Content: View>(rootView: Content) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .screenSaver
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.ignoresMouseEvents = true
        self.acceptsMouseMovedEvents = false
        self.isMovable = false
        self.animationBehavior = .none

        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hosting

        // Pre-warm initial frame and SwiftUI hosting layout off-screen so the very first Alt+Tab opens instantaneously.
        if let initialScreen = NSScreen.main ?? NSScreen.screens.first {
            self.setFrame(initialScreen.frame, display: false)
            hosting.layoutSubtreeIfNeeded()
        }
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    /// Enables or disables mouse event reception on the floating overlay panel.
    public func setMouseInteractionEnabled(_ enabled: Bool) {
        self.ignoresMouseEvents = !enabled
        self.acceptsMouseMovedEvents = enabled
    }

    /// Displays the overlay instantaneously in a single compositor frame with zero implicit animation delay.
    public func show(on screen: NSScreen) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if self.frame != screen.frame {
            setFrame(screen.frame, display: false)
        }
        contentView?.layoutSubtreeIfNeeded()
        orderFrontRegardless()
        CATransaction.commit()
    }

    public func hideOverlay() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        orderOut(nil)
        CATransaction.commit()
    }
}
