import AppKit
import Mango

/// Till when the app's moves of one window are its answers to the port's writes (FrameIntake's).
@MainActor
final class EchoWindow {
    fileprivate var until: TimeInterval = 0
}

/// The frames the port observes of a window as it moves: the app's notification, a poll while the user
/// drags it, a read after the port wrote or parked it. Each goes to the step that takes it (moved,
/// reconcileFrame, keepHidden). Whether a move is the app's answer to the port's write (an echo) is kept
/// here: the echo windows on the port's clock, and the same writes' echoes dropped by the watcher at their
/// source, on its own clock. The frames macOS gives when a window comes back (cameBack, reacquired,
/// placedAgain) go to Placement directly.
extension MacWindowSystem {
    /// What brought an observed frame.
    enum FrameSource {
        /// The app moved or resized the window: its notification, or a poll while the user drags it.
        case moved(resized: Bool)
        /// A read after the port wrote the window; `settled`: no write came after the read was asked.
        case readBack(settled: Bool)
        /// A read after the port parked the window.
        case parkedRead
    }

    /// How long after the port's writes the app's moves are its answers, and how long the watcher drops
    /// them at their source.
    enum EchoTime {
        /// A step of the layout (after an animation's remaining time).
        static let write: TimeInterval = 0.4
        static let writeAtSource: TimeInterval = 0.05
        /// A write of its own: parking, moving a window inward.
        static let single: TimeInterval = 0.5
        /// While a grab moves the window (till grabEnded), and after it.
        static let grab: TimeInterval = 3600
        static let afterGrab: TimeInterval = 0.4
    }

    /// A frame observed of the window (nil: the read gave none).
    func frameSeen(_ c: Client, _ frame: CGRect?, _ source: FrameSource) {
        switch source {
        case .moved(let resized):
            guard let frame else { return }
            moved(c, to: frame, resized: resized)
        case .readBack(let settled):
            reconcileFrame(c, frame, settled: settled)
        case .parkedRead:
            keepHidden(c, seenAt: frame)
        }
    }

    /// Whether a move of the window is the app answering the port's write, not the user moving it.
    func answersPortsWrite(_ c: Client) -> Bool { clock.now < c.mac.echo.until }

    /// When the window's echo window ends, on the port's clock.
    func echoEnds(_ c: Client) -> TimeInterval { c.mac.echo.until }

    /// The app's moves of the window are its answers to the port's write for `seconds`; the watcher drops
    /// them for `atSource`.
    func holdEchoes(_ c: Client, for seconds: TimeInterval, atSource: TimeInterval) {
        c.mac.echo.until = clock.now + seconds
        watcher.suppressGeometry(c.windowID, for: atSource)
    }

    func grabBegan(_ c: Client) { watcher.suppressGeometry(c.windowID, for: EchoTime.grab) }
    func grabEnded(_ c: Client) { watcher.suppressGeometry(c.windowID, for: EchoTime.afterGrab) }

    /// The watcher's notification that the app moved or resized the window.
    func windowGeometryChanged(id: CGWindowID, frame: CGRect, resized: Bool, isfullscreen: Bool?) {
        if let fs = isfullscreen, windowFullscreenRead(id, fs) { return }
        guard let c = server.clientByWindowID(id) else { return }
        frameSeen(c, frame, .moved(resized: resized))
    }

    private func moved(_ c: Client, to actual: CGRect, resized: Bool) {
        guard !missionControl.isActive, !leftToMacOS(c) else { return }   // Port extension: chutney_fullscreen_tag (leftToMacOS)
        if c.animation.running { return }
        if server.grabClient === c && (server.cursorMode == CurMove || server.cursorMode == CurResize) { return }
        if c.parked { keepHidden(c, seenAt: actual); return }
        if answersPortsWrite(c) {
            if actual != c.frame {
                windowStands(c, at: actual)
                server.updateBorders()
            }
            return
        }
        userMoved(c, to: actual, resized: resized, dragging: mouseButtons & 1 != 0)
    }
}
