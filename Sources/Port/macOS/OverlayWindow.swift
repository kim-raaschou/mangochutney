import AppKit
import Mango

/// The window the port's panels over the screen stand in (the overview, the switcher, the scene panel,
/// the title-message bar): borderless and see-through, on every Space and over fullscreen apps, out of
/// the window cycle, without the mouse (the event tap gives mango the pointer) and without animation.
@MainActor
enum OverlayWindow {
    /// A window at `frame` (layout coordinates: top left, y down), not yet shown.
    static func make(frame: CGRect = .zero, level: NSWindow.Level, shadow: Bool = false, mouse: Bool = false,
                     behavior: NSWindow.CollectionBehavior = overAll) -> NSWindow {
        let window = NSWindow(contentRect: cocoa(frame), styleMask: .borderless, backing: .buffered, defer: false)
        prepare(window, level: level, shadow: shadow, mouse: mouse, behavior: behavior)
        return window
    }

    /// A panel that takes the mouse without activating the app.
    static func makePanel(level: NSWindow.Level = .normal, behavior: NSWindow.CollectionBehavior = withWindow) -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        prepare(panel, level: level, shadow: false, mouse: true, behavior: behavior)
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        return panel
    }

    private static func prepare(_ window: NSWindow, level: NSWindow.Level, shadow: Bool, mouse: Bool,
                                behavior: NSWindow.CollectionBehavior) {
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = level
        window.ignoresMouseEvents = !mouse
        window.isReleasedWhenClosed = false
        window.hasShadow = shadow
        window.animationBehavior = .none
        window.collectionBehavior = behavior
    }

    /// Over every space and beside a fullscreen window: the port's panels.
    nonisolated static let overAll: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    /// With the windows of its space: what is drawn on or by a window.
    nonisolated static let withWindow: NSWindow.CollectionBehavior = [.stationary, .ignoresCycle, .fullScreenNone, .transient]

    /// A box in layout coordinates as AppKit has it (bottom left, y up).
    static func cocoa(_ r: CGRect) -> CGRect { Screens.flip(r, primaryHeight: Screens.primaryHeight) }

    /// The side of the app icon shown on a window's picture of `size`.
    static func iconSide(_ size: CGSize) -> CGFloat { min(64, size.width * 0.4, size.height * 0.4) }
}

/// A view with mango's coordinates: y down.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
