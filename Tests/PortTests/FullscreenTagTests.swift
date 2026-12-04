import XCTest
@testable import Mango
@testable import Port

/// Port extension chutney_fullscreen_tag: a window in macOS fullscreen stays mango's, on its own tags, in
/// its own Space.
@MainActor
final class FullscreenTagTests: MangoTestCase {
    func rig(on: Bool = true) -> EngineRig {
        let r = EngineRig()
        r.server.config.chutneyFullscreenTag = on
        for id: CGWindowID in 1...3 { r.window(id) }
        r.arrange()
        r.settle(1)
        return r
    }

    func fake(_ r: EngineRig) -> FakeWindowSystem { r.server.system as! FakeWindowSystem }
    func viewed(_ r: EngineRig) -> UInt32 { r.monitor.tagset[r.monitor.seltags] }
    func tiled(_ r: EngineRig) -> [ClientID] { r.server.tiledClients(r.monitor).map(\.windowID) }
    func native(_ r: EngineRig, _ id: ClientID) -> Bool { r.server.clientByWindowID(id).map { r.server.mac.nativeFullscreen($0) } ?? false }
    func toggle(_ r: EngineRig, _ id: ClientID) {
        _ = r.server.dispatch(Dispatch(name: "togglefullscreen"), target: r.server.clientByWindowID(id))
    }

    func fullscreen(_ r: EngineRig, _ id: ClientID, _ on: Bool) {
        let c = r.server.clientByWindowID(id)!
        r.server.mac.windowGeometryChanged(id: id, frame: c.frame, resized: true, isfullscreen: on)
        r.settle(1)
        if on { r.server.mac.spaceChanged() }   // the Space change that shows it
    }

    func discover(_ r: EngineRig, _ id: CGWindowID, fullscreen: Bool = false, hidden: Bool = false) {
        r.server.mac.windowDiscovered(DiscoveredWindow(
            id: id, pid: getpid(), element: r.app.element(for: id), bundleId: "test", appName: "Test", title: "t\(id)",
            subrole: "AXStandardWindow", isDialog: false, frame: CGRect(x: 100, y: 100, width: 800, height: 600),
            isminimized: false, isfullscreen: fullscreen, isAppHidden: hidden))
    }

    // MARK: in and out

    func testInFullscreenItStaysOnItsTag() {
        let r = rig()
        let c = r.server.clientByWindowID(2)!
        let frames = r.app.frames
        fullscreen(r, 2, true)
        XCTAssertTrue(r.server.clientByWindowID(2) === c, "still mango's")
        XCTAssertEqual(c.tags, 1, "its own tag")
        XCTAssertEqual(viewed(r), 1)
        XCTAssertTrue(c.isfullscreen, "mango's fullscreen")
        XCTAssertTrue(native(r, 2))
        XCTAssertEqual(tiled(r), [1, 3], "the tiles close up")
        XCTAssertEqual(r.app.frames[2], frames[2], "nothing written: macOS places it")
        XCTAssertTrue(r.server.focused === c)
    }

    func testOutOfFullscreenItIsBackInItsPlace() {
        let r = rig()
        let c = r.server.clientByWindowID(2)!
        let tile = c.geom
        fullscreen(r, 2, true)
        fullscreen(r, 2, false)
        XCTAssertFalse(c.isfullscreen)
        XCTAssertFalse(native(r, 2))
        XCTAssertEqual(tiled(r), [1, 2, 3], "its place")
        XCTAssertTrue(r.server.focused === c)
        r.server.mac.spaceChanged()
        r.settle(1)
        XCTAssertEqual(r.app.frames[2], tile, "on its tile once macOS is done")
    }

    /// macOS drops what it is told while it moves a window between Spaces: told to go out as it went in,
    /// the window stays in macOS fullscreen. The key tells it again.
    func testToldToGoOutWhileMacOSTookItInIsToldAgainByTheKey() {
        let r = rig()
        let c = r.server.clientByWindowID(2)!
        r.server.clientFocus(c, true)
        toggle(r, 2)
        macOSFullscreen(r, 2, true)
        toggle(r, 2)   // macOS is on its way in: it drops this
        XCTAssertEqual(fake(r).fullscreenWrites.map(\.1), [true, false])
        r.server.mac.spaceChanged()
        r.server.mac.windowFullscreen(id: 2, fullscreen: true)
        r.settle(1)
        XCTAssertTrue(native(r, 2), "macOS has it in fullscreen")
        toggle(r, 2)
        XCTAssertEqual(fake(r).fullscreenWrites.map(\.1), [true, false, false], "the key tells it to go out again")
        macOSFullscreen(r, 2, false)
        XCTAssertFalse(c.isfullscreen)
        XCTAssertFalse(native(r, 2))
        XCTAssertFalse(r.server.mac.fullscreenPending(c))
    }

    // MARK: the Space and mango's focus

    func testMangoFollowsTheSpace() {
        let r = rig()
        fullscreen(r, 2, true)
        fake(r).focused = []
        fake(r).onScreen = { _ in false }
        r.server.mac.spaceChanged()
        XCTAssertNil(r.server.focused, "out of its Space: mango's focus leaves it")
        XCTAssertTrue(fake(r).focused.isEmpty, "with no native focus that could take macOS to another Space")
        XCTAssertEqual(viewed(r), 1, "its tag stays viewed")
        XCTAssertEqual(fake(r).anchored, 0, "macOS chose the Space: mango's own window is not taken")
        _ = r.server.dispatch(Dispatch(name: "view", args: ["4"]))
        fake(r).onScreen = { $0 == 2 }
        r.server.mac.spaceChanged()
        XCTAssertEqual(viewed(r), 1, "into its Space again: its tag is viewed")
        XCTAssertEqual(r.server.focused?.windowID, 2)
    }

    func testTwoInFullscreenOnOneTag() {
        let r = rig()
        fullscreen(r, 2, true)
        fullscreen(r, 3, true)
        XCTAssertEqual([2, 3].map { r.server.clientByWindowID($0)?.tags }, [1, 1])
        XCTAssertEqual(r.server.focused?.windowID, 3)
        fake(r).onScreen = { $0 == 2 }
        r.server.mac.spaceChanged()
        XCTAssertEqual(r.server.focused?.windowID, 2, "the one macOS shows")
        r.server.mac.spaceChanged()
        XCTAssertEqual(r.server.focused?.windowID, 2, "settled")
    }

    func testAnEmptyTagFromFullscreenTakesMacOSBackToTheDesktop() {
        let r = rig()
        fullscreen(r, 2, true)
        _ = r.server.dispatch(Dispatch(name: "view", args: ["5"]))
        XCTAssertEqual(viewed(r), 1 << 4)
        XCTAssertEqual(fake(r).anchored, 1, "mango's own window on the desktop is focused")
    }

    // MARK: mango's own, on its tags

    /// With the port's pictures it has a card in mango's overview, under which it stays in fullscreen; left
    /// with it chosen, it is in fullscreen still.
    func testInOverviewItHasACardAndStaysInFullscreen() throws {
        let r = rig()
        fake(r).fakeCanCapture = true
        fullscreen(r, 2, true)
        let c = try XCTUnwrap(r.server.clientByWindowID(2))
        let frames = r.app.frames
        _ = r.server.dispatch(Dispatch(name: "toggleoverview"))
        XCTAssertTrue(r.monitor.isoverview)
        XCTAssertTrue(r.server.focused === c, "it keeps the focus")
        XCTAssertNotNil(r.monitor.ovCards[c.id], "its card")
        XCTAssertTrue(fake(r).overviewCards?.contains { $0.id == 2 } == true)
        XCTAssertEqual(r.app.frames[2], frames[2], "nothing written to it")
        _ = r.server.dispatch(Dispatch(name: "toggleoverview"))
        XCTAssertTrue(native(r, 2))
        XCTAssertTrue(c.isfullscreen)
        XCTAssertEqual(fake(r).fullscreenWrites.count, 0)
        XCTAssertEqual(r.app.frames[2], frames[2])
    }

    /// Chosen in jump mode, it is focused.
    func testChosenByItsJumpLabelItIsFocused() throws {
        let r = rig()
        fake(r).fakeCanCapture = true
        fullscreen(r, 2, true)
        let c = try XCTUnwrap(r.server.clientByWindowID(2))
        r.server.clientFocus(r.server.clientByWindowID(1)!, true)
        _ = r.server.dispatch(Dispatch(name: "togglejump"))
        let key = try XCTUnwrap(c.jumpKeycodes.keycode1, "a jump label")
        r.server.handleKeyboardKey([.overviewKey(.jump(key))])
        XCTAssertFalse(r.server.anyOverview)
        XCTAssertTrue(r.server.focused === c)
        XCTAssertTrue(native(r, 2))
    }

    // MARK: found

    func testFoundInFullscreenAtTheStart() {
        let r = rig()
        fake(r).onScreen = { _ in false }
        discover(r, 9, fullscreen: true)
        XCTAssertTrue(native(r, 9))
        XCTAssertEqual(r.server.clientByWindowID(9)?.isfullscreen, true)
        XCTAssertNil(r.server.mac.away[9])
    }

    /// As macOS does it: the window fills the screen in fullscreen and comes out where macOS puts it.
    func macOSFullscreen(_ r: EngineRig, _ id: ClientID, _ on: Bool, outAt: CGRect = CGRect(x: 300, y: 200, width: 700, height: 500)) {
        let f = on ? r.monitor.screen.frame : outAt
        r.app.frames[id] = f
        r.server.mac.windowGeometryChanged(id: id, frame: f, resized: true, isfullscreen: on)
        r.settle(1)
    }

    func testOutOfMacOSFullscreenOnATagNotViewedItIsParked() {
        let r = rig()
        macOSFullscreen(r, 2, true)
        r.server.mac.spaceChanged()
        r.settle(1)
        r.server.clientViewOnMonitor(Arg(ui: 1 << 3), true, r.monitor, true)
        r.settle(1)
        macOSFullscreen(r, 2, false)
        r.server.mac.spaceChanged()
        r.settle(1)
        XCTAssertTrue(Hider.isParked(r.app.frames[2]!, in: r.screen.frame), "hidden on a tag not viewed: \(r.app.frames[2]!)")
    }

    func testOffItIsOutOfTheLayout() {
        let r = rig(on: false)
        fullscreen(r, 2, true)
        XCTAssertNil(r.server.clientByWindowID(2))
        XCTAssertEqual(viewed(r), 1)
    }

    // MARK: the focused window of a tag (chutney_toggle_fullscreen_tag)

    func toggleTag(_ r: EngineRig) -> String? { r.server.dispatch(Dispatch(name: "chutney_toggle_fullscreen_tag")) }
    func layout(_ r: EngineRig) -> LayoutKind { r.monitor.pertag.ltidxs[Int(getMonCurtag(r.monitor))] }
    func told(_ r: EngineRig) -> [String] { fake(r).fullscreenWrites.map { "\($0.0)\($0.1 ? "+" : "-")" } }

    /// macOS takes `id` into fullscreen and its Space change is done.
    func taken(_ r: EngineRig, _ id: ClientID) {
        macOSFullscreen(r, id, true)
        r.server.mac.spaceChanged()
        r.settle(1)
    }

    func focus(_ r: EngineRig, _ id: ClientID) {
        r.server.clientFocus(r.server.clientByWindowID(id), true)
        r.settle(1)
    }

    func testOnlyTheFocusedWindowGoesInAndTheOthersAsTheFocusComesToThem() {
        let r = rig()
        focus(r, 2)
        XCTAssertNil(toggleTag(r))
        XCTAssertEqual(layout(r), .monocle)
        XCTAssertEqual(told(r), ["2+"], "the focused one alone")
        taken(r, 2)
        XCTAssertEqual(told(r), ["2+"], "the others wait for the focus")
        XCTAssertEqual(r.server.focused?.windowID, 2)
        focus(r, 3)
        XCTAssertEqual(told(r), ["2+", "3+"])
        taken(r, 3)
        XCTAssertEqual([1, 2, 3].map { native(r, $0) }, [false, true, true])
        XCTAssertEqual([2, 3].map { r.server.clientByWindowID($0)?.isfullscreen }, [true, true], "monocle keeps them both")
        XCTAssertEqual(r.server.focused?.windowID, 3)
        focus(r, 2)
        XCTAssertEqual(told(r), ["2+", "3+"], "already in: nothing is told")
    }

    func testAgainTheyGoOutTheFocusedOneLastAndTheLayoutIsAsItWas() {
        let r = rig()
        let before = layout(r)
        focus(r, 2)
        _ = toggleTag(r)
        taken(r, 2)
        focus(r, 3)
        taken(r, 3)
        XCTAssertNil(toggleTag(r))
        XCTAssertEqual(told(r).last, "2-", "the focused one waits for the others")
        XCTAssertEqual(layout(r), .monocle, "and the layout for it")
        fake(r).onScreen = { $0 == 2 }
        r.server.mac.spaceChanged()   // macOS shows the one on its way out
        XCTAssertEqual(r.server.focused?.windowID, 3, "which takes no focus")
        macOSFullscreen(r, 2, false)
        XCTAssertEqual(told(r).last, "3-", "the others out: the focused one is told")
        macOSFullscreen(r, 3, false)
        XCTAssertEqual(r.server.focused?.windowID, 3, "the focus is where it was")
        XCTAssertEqual([1, 2, 3].map { r.server.clientByWindowID($0)?.isfullscreen }, [false, false, false])
        XCTAssertEqual(layout(r), before)
        XCTAssertEqual(tiled(r).sorted(), [1, 2, 3])
        focus(r, 1)
        XCTAssertFalse(told(r).contains("1+"), "off: the focus takes none in")
    }

    func testTakenOutWhileFocusedItStaysOut() {
        let r = rig()
        focus(r, 2)
        _ = toggleTag(r)
        taken(r, 2)
        macOSFullscreen(r, 2, false)   // the green button
        r.server.mac.spaceChanged()
        r.settle(1)
        XCTAssertEqual(told(r), ["2+"], "not taken in again while the focus stays on it")
        XCTAssertEqual(r.server.clientByWindowID(2)?.isfullscreen, false)
    }

    /// As a window goes in, macOS may still show the Space it left when the Space change comes.
    func testTheSpaceChangeOfAWindowGoingInMovesNoFocus() {
        let r = rig()
        fullscreen(r, 2, true)
        focus(r, 3)
        macOSFullscreen(r, 3, true)
        fake(r).onScreen = { $0 == 2 }
        r.server.mac.spaceChanged()
        XCTAssertEqual(r.server.focused?.windowID, 3, "its own Space change: the focus stays on it")
        r.server.mac.spaceChanged()
        XCTAssertEqual(r.server.focused?.windowID, 2, "the next one is macOS's")
    }

    func testAnotherLayoutEndsIt() {
        let r = rig()
        focus(r, 2)
        _ = toggleTag(r)
        taken(r, 2)
        _ = r.server.dispatch(Dispatch(name: "setlayout", args: ["tile"]))
        focus(r, 3)
        XCTAssertFalse(told(r).contains("3+"), "the tag is no longer in monocle")
    }

}
