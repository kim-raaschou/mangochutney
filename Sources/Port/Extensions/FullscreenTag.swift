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
///
/// The dispatcher chutney_toggle_fullscreen_tag: on the viewed tag the focused window is in fullscreen, each
/// as mango's focus comes to it, in mango's monocle, which keeps several (monocle_tab_mode); again, all out
/// and the tag's layout as it was.
@MainActor
enum FullscreenTag {
    /// What the extension keeps: each window's macOS fullscreen, the displays mango's focus was on a window
    /// in fullscreen when it last said what it shows, and mango's own window on each display's desktop.
    struct State {
        var windows: [ClientID: Window] = [:]
        var shown: Set<CGDirectDisplayID> = []
        var anchors: [CGDirectDisplayID: SpaceAnchorWindow] = [:]
        /// chutney_toggle_fullscreen_tag: the tags whose focused window is in fullscreen, each with the
        /// layout it had; the window mango's focus was last seen on; and whether that focus is to be read
        /// once this turn of the main queue is done (a flag, no timer).
        var tags: [TagKey: LayoutKind] = [:]
        var lastFocused: ClientID?
        var followQueued = false
        /// The dispatcher's way out, till the last window is told (Leaving).
        var leaving: Leaving?

        @MainActor subscript(c: Client) -> Window {
            get { windows[c.windowID] ?? Window() }
            set { windows[c.windowID] = newValue == Window() ? nil : newValue }
        }
    }

    /// chutney_toggle_fullscreen_tag off: the windows told to go out and not yet out; the focused one,
    /// told once they are, so that it is the last macOS takes out and the one it leaves the keys with;
    /// and the tag with the layout it had.
    struct Leaving {
        var waiting: Set<ClientID>
        var target: ClientID?
        var key: TagKey
        var layout: LayoutKind
    }

    struct TagKey: Hashable {
        var display: CGDirectDisplayID
        var tag: UInt32
    }

    /// A window's macOS fullscreen. `native`: in macOS fullscreen, in its own Space: macOS places it, the
    /// port writes nothing to it. `scheduled`: the fullscreen the port last told the app (wlroots'
    /// scheduled.fullscreen); `pending`: macOS has yet to answer it, and till then moves the window, and
    /// the port writes nothing to it.
    struct Window: Equatable {
        var native = false
        var scheduled = false
        var pending = false
        /// Gone into fullscreen, and the Space change that shows it has yet to come.
        var arriving = false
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
        mac.fullscreenTag[c].arriving = !discovered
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
        defer { left(server, c) }
        if server.selectedMonitor?.isoverview == true { _ = server.dispatch(Dispatch(name: "toggleoverview")) }
        let mac = server.mac
        mac.fullscreenTag[c].scheduled = false
        mac.fullscreenTag[c].pending = false
        // Out of mango's fullscreen too, while macOS still places it (as in enter).
        if c.isfullscreen { _ = server.dispatch(Dispatch(name: "togglefullscreen"), target: c, rescan: false) }
        guard mac.fullscreenTag[c].native else { return }
        mac.fullscreenTag[c].native = false
        mac.fullscreenTag[c].arriving = false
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
        left(server, c)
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
            left(server, c)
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
        // chutney_toggle_fullscreen_tag is taking the tag's windows out: the Spaces macOS shows are its own doing
        guard mac.fullscreenTag.leaving == nil else { return }
        for m in server.monitors {
            // The Space change of the window that just went in: macOS may still show the Space it left.
            if let c = server.focused, c.mon === m, mac.fullscreenTag[c].arriving {
                mac.fullscreenTag[c].arriving = false
                continue
            }
            // one told to go out is on its way: macOS showing it is not macOS choosing it
            let onScreen = server.clientsAll.filter {
                $0.mon === m && mac.fullscreenTag[$0].native && mac.fullscreenTag[$0].scheduled && mac.windowOnScreen($0.windowID)
            }
            if let c = onScreen.first(where: { $0 === server.focused }) ?? onScreen.first {
                guard server.focused !== c else { continue }
                wlrLog(.debug, "chutney_fullscreen_tag: the Space changed with \(c.appName) window \(c.windowID) in fullscreen on screen: it is focused")
                show(server, c)
            } else if let c = server.focused, c.mon === m, mac.fullscreenTag[c].native, mac.fullscreenTag[c].scheduled {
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
        followFocusLater(server)
    }

    // MARK: the focused window of a tag (chutney_toggle_fullscreen_tag)

    private static func key(_ server: MangoServer, _ c: Client) -> TagKey? {
        c.mon.map { TagKey(display: $0.screen.displayID, tag: server.getClientTagIdx(c)) }
    }

    /// The dispatcher: the selected monitor's viewed tag. On: its layout is monocle and the focused window
    /// goes into fullscreen; the others follow as mango's focus comes to them (followFocus). Off: those in
    /// fullscreen are told to go out, at once, and the layout the tag had is set again.
    static func toggleTag(_ server: MangoServer) -> String? {
        guard isOn(server) else { return "chutney_fullscreen_tag is off" }
        guard let m = server.selectedMonitor, !m.isoverview else { return nil }
        let mac = server.mac
        let tag = getMonCurtag(m)
        let key = TagKey(display: m.screen.displayID, tag: tag)
        if let before = mac.fullscreenTag.tags.removeValue(forKey: key) {
            let inside = server.clients.filter { $0.mon === m && VISIBLEON($0, m) && !$0.isfloating && $0.isfullscreen }
            let target = inside.first { $0 === server.focused }
            let others = inside.filter { $0 !== target }
            mac.fullscreenTag.leaving = Leaving(waiting: Set(others.filter { mac.fullscreenTag[$0].native }.map(\.windowID)),
                                                target: target?.windowID, key: key, layout: before)
            for c in others { _ = server.dispatch(Dispatch(name: "togglefullscreen"), target: c, rescan: false) }
            finishLeaving(server)
            return nil
        }
        mac.fullscreenTag.leaving = nil
        guard server.config.monocleTabMode else { return "monocle_tab_mode is off: mango keeps one window of a tag in fullscreen" }
        mac.fullscreenTag.tags[key] = m.pertag.ltidxs[Int(tag)]
        if m.pertag.ltidxs[Int(tag)] != .monocle { _ = server.dispatch(Dispatch(name: "setlayout", args: [LayoutKind.monocle.name])) }
        mac.fullscreenTag.lastFocused = nil
        followFocus(server)
        return nil
    }

    /// A window the dispatcher told to go out is out (or gone, or cannot).
    private static func left(_ server: MangoServer, _ c: Client) {
        guard server.mac.fullscreenTag.leaving?.waiting.remove(c.windowID) != nil else { return }
        finishLeaving(server)
    }

    /// The others out, the focused window is told, and the tag has the layout it had.
    private static func finishLeaving(_ server: MangoServer) {
        let mac = server.mac
        guard let l = mac.fullscreenTag.leaving, l.waiting.isEmpty else { return }
        mac.fullscreenTag.leaving = nil
        if let id = l.target, let c = server.clientByWindowID(id), c.isfullscreen {
            _ = server.dispatch(Dispatch(name: "togglefullscreen"), target: c, rescan: false)
        }
        guard let m = server.monitors.first(where: { $0.screen.displayID == l.key.display }),
              m.pertag.ltidxs[Int(l.key.tag)] != l.layout else { return }
        if server.selectedMonitor === m, getMonCurtag(m) == l.key.tag {
            _ = server.dispatch(Dispatch(name: "setlayout", args: [l.layout.name]))
        } else {
            m.pertag.ltidxs[Int(l.key.tag)] = l.layout
            server.arrange(m, false, false)
        }
    }

    /// mango's focus is read once this turn of the main queue is done: its status is said in the middle
    /// of its own steps.
    private static func followFocusLater(_ server: MangoServer) {
        let mac = server.mac
        guard !mac.fullscreenTag.tags.isEmpty, !mac.fullscreenTag.followQueued else { return }
        mac.fullscreenTag.followQueued = true
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                mac.fullscreenTag.followQueued = false
                followFocus(server)
            }
        }
    }

    /// mango's focus come to another window, on a tag the dispatcher set: the window goes into fullscreen.
    /// Only as the focus comes to it: a window taken out while focused stays out. A tag no longer in
    /// monocle is no longer the dispatcher's.
    private static func followFocus(_ server: MangoServer) {
        let mac = server.mac
        guard isOn(server), server.focused?.windowID != mac.fullscreenTag.lastFocused else { return }
        mac.fullscreenTag.lastFocused = server.focused?.windowID
        guard let c = server.focused, let m = c.mon, !m.isoverview, let key = key(server, c),
              mac.fullscreenTag.tags[key] != nil else { return }
        guard m.pertag.ltidxs[Int(key.tag)] == .monocle, server.config.monocleTabMode else {
            mac.fullscreenTag.tags[key] = nil
            return
        }
        guard !c.isfloating, !c.isfullscreen, !mac.fullscreenTag[c].pending, VISIBLEON(c, m) else { return }
        _ = server.dispatch(Dispatch(name: "togglefullscreen"), target: c, rescan: false)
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
