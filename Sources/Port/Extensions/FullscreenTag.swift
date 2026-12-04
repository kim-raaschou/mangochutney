import AppKit
import CoreGraphics
import Mango

/// Port extension: not in mango. chutney_fullscreen_tag: a window mango manages that goes into macOS
/// fullscreen stays mango's, on its own tags, as a client in fullscreen does in mango; without the key it
/// is out of the layout till it is back. macOS gives it its own Space and places it there: the port writes
/// nothing to it. mango's fullscreen is macOS's: togglefullscreen tells the app, and macOS's own (the green
/// button) is mango's. The Space follows mango's focus: the window focused, macOS goes to its Space;
/// another focused, back to the desktop, by mango's own window there where a view has none to focus. mango
/// follows the Space: macOS gone into it, the window's tags are viewed and it is focused; gone out of it,
/// mango's focus leaves the window.
@MainActor
enum FullscreenTag {
    /// What the extension keeps: each window's macOS fullscreen, the displays mango's focus was on a window
    /// in fullscreen when it last said what it shows, and mango's own window on each display's desktop.
    struct State {
        var windows: [ClientID: Window] = [:]
        var shown: Set<CGDirectDisplayID> = []
        var anchors: [CGDirectDisplayID: SpaceAnchorWindow] = [:]

        @MainActor subscript(c: Client) -> Window {
            get { windows[c.windowID] ?? Window() }
            set { windows[c.windowID] = newValue == Window() ? nil : newValue }
        }
    }

    /// A window's macOS fullscreen. `native`: in macOS fullscreen, in its own Space: macOS places it, the
    /// port writes nothing to it. `scheduled`: the fullscreen the port last told the app (wlroots'
    /// scheduled.fullscreen); `pending`: macOS has yet to answer it, and till then moves the window, and
    /// the port writes nothing to it.
    struct Window: Equatable {
        var native = false
        var scheduled = false
        var pending = false
    }

    static func isOn(_ server: MangoServer) -> Bool { server.config.chutneyFullscreenTag }

    // MARK: in and out

    /// A window mapped (`map`) while macOS has it in fullscreen (`taken`): nothing is written to it, and
    /// once mapped it is in mango's fullscreen on its tags.
    static func mapInFullscreen(_ server: MangoServer, _ c: Client, _ taken: Bool, map: () -> Void) {
        if taken { server.mac.fullscreenTag[c].native = true }
        map()
        guard taken, server.clientByWindowID(c.windowID) === c else { return }
        server.mac.fullscreenTag[c].native = false
        if !enter(server, c, discovered: true) { server.mac.goAway(c, .fullscreen) }
    }

    static func enter(_ server: MangoServer, _ c: Client, discovered: Bool = false) -> Bool {
        guard isOn(server), let m = c.mon else { return false }
        if server.selectedMonitor?.isoverview == true { _ = server.dispatch(Dispatch(name: "toggleoverview")) }
        let mac = server.mac
        mac.fullscreenTag[c].native = true
        mac.fullscreenTag[c].scheduled = true
        mac.fullscreenTag[c].pending = false
        mac.forgetPlacement(c)
        wlrLog(.info, "chutney_fullscreen_tag: \(c.appName) window \(c.windowID) is in macOS fullscreen")
        if discovered && !mac.windowOnScreen(c.windowID) {
            server.arrange(m, false, false)
            server.printstatus(.arrangge)
        } else {
            show(server, c)
        }
        // mango's fullscreen, as a Wayland app's request (handle_client_request_fullscreen) gives it; by mango's
        // togglefullscreen, which also takes it out of a scratchpad.
        if !c.isfullscreen { _ = server.dispatch(Dispatch(name: "togglefullscreen"), target: c, rescan: false) }
        return true
    }

    static func leave(_ server: MangoServer, _ c: Client) {
        if server.selectedMonitor?.isoverview == true { _ = server.dispatch(Dispatch(name: "toggleoverview")) }
        let mac = server.mac
        mac.fullscreenTag[c].scheduled = false
        mac.fullscreenTag[c].pending = false
        // Out of mango's fullscreen too, while macOS still places it (as in enter).
        if c.isfullscreen { _ = server.dispatch(Dispatch(name: "togglefullscreen"), target: c, rescan: false) }
        guard mac.fullscreenTag[c].native else { return }
        mac.fullscreenTag[c].native = false
        mac.forgetPlacement(c)
        wlrLog(.info, "chutney_fullscreen_tag: \(c.appName) window \(c.windowID) is out of macOS fullscreen")
        guard let m = c.mon else { return }
        if server.focused === c { server.clientFocus(c, true) }
        server.arrange(m, false, false)
        server.printstatus(.arrangge)
    }

    /// The window leaves mango while in fullscreen (closed, hidden, its app quit): not remembered in it.
    static func unmapped(_ server: MangoServer, _ c: Client) {
        if server.mac.fullscreenTag[c].native || server.mac.fullscreenTag[c].scheduled { c.isfullscreen = false }
        server.mac.fullscreenTag[c] = Window()
    }

    /// mango tells the app it is fullscreen or not (client_notify_fullscreen): macOS's own fullscreen. Not
    /// what the app was last told, nor a window out of view; where the app cannot, it stays in mango's
    /// fullscreen. Told to go in while macOS still has it in (macOS drops what it is told while it moves a
    /// window between Spaces, so it never went out): it is told to go out again, and mango's fullscreen
    /// goes with macOS's.
    static func notify(_ server: MangoServer, _ c: Client, _ fullscreen: Bool) {
        guard isOn(server), server.mac.fullscreenTag[c].scheduled != fullscreen, c.mon != nil else { return }
        if fullscreen, c.parked { return }
        let tell = fullscreen && !server.mac.fullscreenTag[c].native
        server.mac.fullscreenTag[c].scheduled = tell
        server.mac.fullscreenTag[c].pending = true
        server.mac.forgetPlacement(c)
        wlrLog(.debug, "chutney_fullscreen_tag: \(c.appName) window \(c.windowID) is told to go \(tell ? "into" : "out of") macOS fullscreen")
        server.mac.setNativeFullscreen(c, tell) { took in
            guard !took, server.mac.fullscreenTag[c].scheduled == tell, server.clientByWindowID(c.windowID) === c else { return }
            wlrLog(.info, "chutney_fullscreen_tag: \(c.appName) window \(c.windowID) cannot go \(tell ? "into" : "out of") macOS fullscreen")
            server.mac.fullscreenTag[c].scheduled = server.mac.fullscreenTag[c].native
            server.mac.fullscreenTag[c].pending = false
            if let m = c.mon { server.arrange(m, false, false) }
        }
    }

    /// After a Space change macOS has the window out of fullscreen, though it was told to go in: it never
    /// went (macOS drops what it is told while it moves a window between Spaces), or was taken out on the
    /// way. Out of mango's fullscreen too, back in its place. A window told to go out is not judged here:
    /// macOS may still be on its way out after the Space change.
    static func notTaken(_ server: MangoServer, _ c: Client) {
        wlrLog(.info, "chutney_fullscreen_tag: \(c.appName) window \(c.windowID) was not taken into macOS fullscreen")
        server.mac.fullscreenTag[c].scheduled = false
        server.mac.fullscreenTag[c].pending = false
        if c.isfullscreen {
            _ = server.dispatch(Dispatch(name: "togglefullscreen"), target: c, rescan: false)
        } else if let m = c.mon {
            server.arrange(m, false, false)
        }
    }

    // MARK: the Space and mango's focus

    /// macOS shows `c`'s Space: its tags are viewed where they are not, and it is focused.
    static func show(_ server: MangoServer, _ c: Client) {
        guard let m = c.mon else { return }
        if !VISIBLEON(c, m) { server.clientViewOnMonitor(Arg(ui: c.tags), true, m, false) }
        server.clientFocus(c, true)
        server.printstatus(.arrangge)
    }

    /// The active Space changed. On each monitor: with a window in fullscreen on screen (the focused one
    /// of two side by side), mango shows it; with none, and mango's focus on one, macOS went to the
    /// desktop: mango's focus leaves it, with no native focus that could take macOS to another Space.
    static func followSpace(_ server: MangoServer) {
        guard !server.monitors.contains(where: \.isoverview) else { return }
        let mac = server.mac
        for m in server.monitors {
            let onScreen = server.clientsAll.filter { $0.mon === m && mac.fullscreenTag[$0].native && mac.windowOnScreen($0.windowID) }
            if let c = onScreen.first(where: { $0 === server.focused }) ?? onScreen.first {
                guard server.focused !== c else { continue }
                wlrLog(.debug, "chutney_fullscreen_tag: the Space changed with \(c.appName) window \(c.windowID) in fullscreen on screen: it is focused")
                show(server, c)
            } else if let c = server.focused, c.mon === m, mac.fullscreenTag[c].native {
                wlrLog(.debug, "chutney_fullscreen_tag: the Space changed with no window in fullscreen on screen: mango's focus leaves \(c.windowID)")
                mac.fullscreenTag.shown.remove(m.screen.displayID)
                c.isfocusing = false
                m.sel = nil
                server.clientFocus(nil, false)
            }
        }
    }

    /// mango said what it shows. Its focus gone from a window in fullscreen to no window of the monitor
    /// (a view with none) takes macOS back to the desktop by mango's own window there.
    static func statusChanged(_ server: MangoServer) {
        let mac = server.mac
        guard isOn(server) || !mac.fullscreenTag.shown.isEmpty else { return }
        for m in server.monitors where !m.isoverview {
            let display = m.screen.displayID
            let sel = server.selectedMonitor === m ? server.focused : m.sel
            let now = sel.map { $0.mon === m && mac.fullscreenTag[$0].native && VISIBLEON($0, m) } ?? false
            let was = mac.fullscreenTag.shown.contains(display)
            if now { mac.fullscreenTag.shown.insert(display) } else { mac.fullscreenTag.shown.remove(display) }
            if was && !now && server.selectedMonitor === m && server.focused?.mon !== m { mac.focusSpaceAnchor(m) }
        }
    }

    /// mango's own window on `m`'s desktop focused, so macOS leaves a fullscreen Space for the desktop.
    static func focusSpaceAnchor(_ server: MangoServer, _ m: Monitor) {
        let mac = server.mac
        let id = m.screen.displayID
        let w = mac.fullscreenTag.anchors[id] ?? SpaceAnchorWindow(on: m.screen.frame)
        mac.fullscreenTag.anchors[id] = w
        w.setFrameOrigin(SpaceAnchorWindow.origin(m.screen.frame))
        wlrLog(.debug, "chutney_fullscreen_tag: no window to focus on \(m.screen.name): mango's own, for the desktop")
        NativeFocus.focusOwn(windowID: CGWindowID(w.windowNumber))
    }
}

/// Port extension: chutney_fullscreen_tag. The extension as the macOS layer asks it about a window in macOS
/// fullscreen (MacFullscreenHooks).
@MainActor
final class FullscreenTagHooks: MacFullscreenHooks {
    private unowned let server: MangoServer

    init(_ server: MangoServer) { self.server = server }

    var takesWindows: Bool { FullscreenTag.isOn(server) }
    func mapInFullscreen(_ c: Client, _ taken: Bool, map: () -> Void) { FullscreenTag.mapInFullscreen(server, c, taken, map: map) }
    func enter(_ c: Client, discovered: Bool) -> Bool { FullscreenTag.enter(server, c, discovered: discovered) }
    func leave(_ c: Client) { FullscreenTag.leave(server, c) }
    func notTaken(_ c: Client) { FullscreenTag.notTaken(server, c) }
    func focusedByMacOS(_ c: Client) { FullscreenTag.show(server, c) }
    func followSpace() { FullscreenTag.followSpace(server) }
    func statusChanged() { FullscreenTag.statusChanged(server) }
    func notify(_ c: Client, _ fullscreen: Bool) { FullscreenTag.notify(server, c, fullscreen) }
    func focusSpaceAnchor(_ m: Monitor) { FullscreenTag.focusSpaceAnchor(server, m) }
    func native(_ c: Client) -> Bool { server.mac.fullscreenTag[c].native }
    func pending(_ c: Client) -> Bool { server.mac.fullscreenTag[c].pending }
}

/// Port extension: chutney_fullscreen_tag. mango's own window on a monitor's desktop Space, nearly
/// transparent and out of the pointer's way: focused when a view has no window of its own to focus, so
/// macOS leaves a fullscreen Space for the desktop.
final class SpaceAnchorWindow: NSWindow {
    override var canBecomeKey: Bool { true }

    /// Its place at `screen`'s bottom left corner, in AppKit's points.
    static func origin(_ screen: CGRect) -> NSPoint {
        let primary = NSScreen.screens.first?.frame.height ?? screen.maxY
        return NSPoint(x: screen.minX, y: primary - screen.maxY)
    }

    convenience init(on screen: CGRect) {
        self.init(contentRect: NSRect(origin: Self.origin(screen), size: NSSize(width: 1, height: 1)),
                  styleMask: .borderless, backing: .buffered, defer: false)
        // On every desktop Space, never in a fullscreen one: macOS goes to the desktop it last showed.
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenNone, .stationary]
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        alphaValue = 0.01
        ignoresMouseEvents = true
        hasShadow = false
        orderFront(nil)
    }
}
