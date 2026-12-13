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
        self.ignoresMouseEvents = false
        self.acceptsMouseMovedEvents = true
        self.isMovable = false
        self.animationBehavior = .none

        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hosting
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    /// Displays the overlay cleanly across the specified screen without stealing activation from the current app.
    public func show(on screen: NSScreen) {
        setFrame(screen.frame, display: true)
        orderFrontRegardless()
    }

    public func hideOverlay() {
        orderOut(nil)
    }
}
