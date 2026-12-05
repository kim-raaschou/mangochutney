import AppKit
import Mango

@MainActor
final class DropAreaView {
    private let window: NSWindow

    init() {
        window = OverlayWindow.make(level: .floating, behavior: OverlayWindow.withWindow)
        let view = NSView()
        view.wantsLayer = true
        window.contentView = view
    }

    func show(_ area: CGRect, color: RGBA) {
        let frame = CGRect(x: area.minX, y: Screens.primaryHeight - area.maxY, width: area.width, height: area.height)
        window.contentView?.layer?.backgroundColor = NSColor(red: color.r, green: color.g, blue: color.b, alpha: color.a).cgColor
        if window.frame != frame { window.setFrame(frame, display: true) }
        if !window.isVisible { window.orderFrontRegardless() }
    }

    func hide() {
        window.orderOut(nil)
    }
}
