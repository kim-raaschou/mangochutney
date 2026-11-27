import CoreGraphics
import Mango

/// Port extension: chutney_monocle_tab_drag. A tab of the monocle's tab bar dragged off its place is
/// mango's move grab, as a group bar's tab is (pointer_process_motion's group_bar_drag_pending): let go on
/// another monitor, the window goes there (pointer_end_grab_client).
@MainActor
final class MonocleTabDrag {
    private unowned let server: MangoServer
    /// The tab pressed and where, till the pointer has moved 5 points or the button is up.
    private var pending: (client: ClientID, from: CGPoint)?

    init(_ server: MangoServer) { self.server = server }

    func pressed(_ bar: BarButton, at p: CGPoint) {
        pending = nil
        guard server.config.chutneyMonocleTabDrag, bar.isTab, !bar.onClose,
              let c = server.clientByWindowID(bar.client), !c.isfullscreen, !c.ismaximizescreen else { return }
        pending = (c.windowID, p)
    }

    func dragged(to p: CGPoint) {
        guard let (id, from) = pending else { return }
        // the button is up: the press is over
        guard server.system.mouseButtons & 1 != 0 else { pending = nil; return }
        let dx = p.x - from.x, dy = p.y - from.y
        guard dx * dx + dy * dy >= 25 else { return }
        pending = nil
        guard let c = server.clientByWindowID(id), !c.iskilling, server.grabClient == nil else { return }
        server.clientFocus(c, true)
        _ = server.pointerBeginMoveResize(c, CurMove, p.x, p.y, [])
    }
}
