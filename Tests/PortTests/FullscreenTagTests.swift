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
    }

    func discover(_ r: EngineRig, _ id: CGWindowID, fullscreen: Bool = false, hidden: Bool = false) {
        r.server.mac.windowDiscovered(DiscoveredWindow(
            id: id, pid: getpid(), element: r.app.element(for: id), bundleId: "test", appName: "Test", title: "t\(id)",
            subrole: "AXStandardWindow", isDialog: false, frame: CGRect(x: 100, y: 100, width: 800, height: 600),
            isminimized: false, isfullscreen: fullscreen, isAppHidden: hidden))
    }

    /// At start an app may not yet say its window is in macOS fullscreen: the first scan reads it again,
    /// and the window found as a normal one is then in fullscreen, on its tag.
    func testAWindowFoundInFullscreenOnlyOnTheSecondReadIsInFullscreen() {
        let r = rig()
        discover(r, 4)
        r.settle()
        r.server.mac.windowFullscreen(id: 4, fullscreen: true)
        r.settle()
        XCTAssertEqual(r.server.clientByWindowID(4)?.tags, 1)
        XCTAssertTrue(native(r, 4))
        XCTAssertEqual(r.server.clientByWindowID(4)?.isfullscreen, true)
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

    func testIntoFullscreenOnATagNotViewedItsTagIsViewed() {
        let r = rig()
        _ = r.server.dispatch(Dispatch(name: "view", args: ["4"]))
        fullscreen(r, 2, true)
        XCTAssertEqual(viewed(r), 1, "macOS shows it: so does mango")
        XCTAssertEqual(r.server.focused?.windowID, 2)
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

    /// Told to go out, and macOS takes it out after its Space change: out, as macOS has it.
    func testToldToGoOutAndTakenOutAfterTheSpaceChange() {
        let r = rig()
        let c = r.server.clientByWindowID(2)!
        r.server.clientFocus(c, true)
        toggle(r, 2)
        macOSFullscreen(r, 2, true)
        toggle(r, 2)
        r.server.mac.spaceChanged()
        r.server.mac.windowFullscreen(id: 2, fullscreen: true)   // macOS still on its way out
        r.settle(1)
        XCTAssertFalse(c.isfullscreen, "not judged while macOS may still be on its way out")
        macOSFullscreen(r, 2, false)
        r.server.mac.spaceChanged()
        r.settle(1)
        XCTAssertFalse(c.isfullscreen)
        XCTAssertFalse(r.server.mac.fullscreenTag[c].scheduled)
        XCTAssertFalse(native(r, 2))
        XCTAssertEqual(fake(r).fullscreenWrites.map(\.1), [true, false], "macOS is not told again")
    }

    func testOutOfFullscreenWhileAnotherTagIsViewedTheViewStays() {
        let r = rig()
        fullscreen(r, 2, true)
        r.server.clientViewOnMonitor(Arg(ui: 1 << 3), true, r.monitor, r.monitor === r.server.selectedMonitor)
        fullscreen(r, 2, false)
        XCTAssertEqual(viewed(r), 1 << 3)
        XCTAssertEqual(r.server.clientByWindowID(2)?.tags, 1)
    }

    func testANotAnsweringAppChangesNothing() {
        let r = rig()
        fullscreen(r, 2, true)
        r.server.mac.windowGeometryChanged(id: 2, frame: .zero, resized: true, isfullscreen: nil)
        XCTAssertTrue(native(r, 2))
        XCTAssertEqual(viewed(r), 1)
    }

    // MARK: the Space and mango's focus

    func testMangoFollowsTheSpace() {
        let r = rig()
        fullscreen(r, 2, true)
        fake(r).onScreen = { _ in false }
        r.server.mac.spaceChanged()
        XCTAssertNil(r.server.focused, "out of its Space: mango's focus leaves it")
        XCTAssertEqual(viewed(r), 1, "its tag stays viewed")
        XCTAssertEqual(fake(r).anchored, 0, "macOS chose the Space: mango's own window is not taken")
        _ = r.server.dispatch(Dispatch(name: "view", args: ["4"]))
        fake(r).onScreen = { $0 == 2 }
        r.server.mac.spaceChanged()
        XCTAssertEqual(viewed(r), 1, "into its Space again: its tag is viewed")
        XCTAssertEqual(r.server.focused?.windowID, 2)
    }

    func testMacOSFocusingItOnATagNotViewedViewsItsTag() {
        let r = rig()
        fullscreen(r, 2, true)
        _ = r.server.dispatch(Dispatch(name: "view", args: ["4"]))
        r.server.mac.windowFocused(id: 2)
        XCTAssertEqual(viewed(r), 1)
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

    func testSplitViewTheFocusedSideIsFocused() {
        let r = rig()
        fullscreen(r, 2, true)
        fullscreen(r, 3, true)
        fake(r).onScreen = { $0 == 2 || $0 == 3 }
        r.server.mac.windowFocused(id: 2)
        r.server.mac.spaceChanged()
        XCTAssertEqual(r.server.focused?.windowID, 2, "the focused side")
        r.server.mac.windowFocused(id: 3)
        r.server.mac.spaceChanged()
        XCTAssertEqual(r.server.focused?.windowID, 3, "a click on the other side")
    }

    func testAnEmptyTagFromFullscreenTakesMacOSBackToTheDesktop() {
        let r = rig()
        fullscreen(r, 2, true)
        _ = r.server.dispatch(Dispatch(name: "view", args: ["5"]))
        XCTAssertEqual(viewed(r), 1 << 4)
        XCTAssertEqual(fake(r).anchored, 1, "mango's own window on the desktop is focused")
    }

    func testAnotherWindowFocusedTakesNoAnchor() {
        let r = rig()
        fullscreen(r, 2, true)
        r.server.clientFocus(r.server.clientByWindowID(1)!, true)
        r.server.printstatus(.arrangge)
        XCTAssertEqual(fake(r).anchored, 0, "macOS goes to the desktop by the window focused")
    }

    // MARK: mango's own, on its tags

    func testTagMovesItAsAnyWindow() {
        let r = rig()
        fullscreen(r, 2, true)
        _ = r.server.dispatch(Dispatch(name: "tagsilent", args: ["3"]), target: r.server.clientByWindowID(2)!)
        XCTAssertEqual(r.server.clientByWindowID(2)?.tags, 1 << 2)
        XCTAssertTrue(native(r, 2), "in fullscreen still")
        _ = r.server.dispatch(Dispatch(name: "view", args: ["3"]))
        XCTAssertEqual(r.server.focused?.windowID, 2, "viewing its tag focuses it")
    }

    func testClosedInFullscreenItIsRememberedOnItsTag() {
        let r = rig()
        fullscreen(r, 2, true)
        r.server.mac.windowDestroyed(id: 2)
        r.settle(0.5)
        XCTAssertEqual(viewed(r), 1)
        XCTAssertTrue(r.server.mac.fullscreenTag.windows.isEmpty)
        XCTAssertEqual(r.server.mac.memory.departed.entries[2]?.tags, 1)
    }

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

    func testHiddenInFullscreenComesBackInFullscreen() {
        let r = rig()
        fullscreen(r, 2, true)
        let c = r.server.clientByWindowID(2)!
        let written = r.app.frames[2]
        r.server.mac.appHidden(pid: c.pid, hidden: true)
        fake(r).axFullscreen = { $0 == 2 }
        r.server.mac.appHidden(pid: c.pid, hidden: false)
        r.settle(1)
        XCTAssertTrue(native(r, 2))
        XCTAssertEqual(r.server.clientByWindowID(2)?.tags, 1)
        XCTAssertEqual(r.app.frames[2], written, "nothing written to it")
    }

    func testOutOfFullscreenWhileItsElementWasDead() {
        let r = rig()
        fullscreen(r, 2, true)
        r.server.mac.windowReacquired(id: 2, element: r.app.element(for: 2),
                                      state: ReacquiredState(frame: nil, minimized: false, fullscreen: false, appHidden: false))
        XCTAssertFalse(native(r, 2))
        XCTAssertEqual(r.server.clientByWindowID(2)?.isfullscreen, false)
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

    func testFoundHiddenAndInFullscreenComesBackInFullscreen() {
        let r = rig()
        fake(r).onScreen = { _ in false }
        discover(r, 9, fullscreen: true, hidden: true)
        XCTAssertEqual(r.server.mac.away[9]?.reasons, [.hidden], "away for being hidden only")
        fake(r).axFullscreen = { $0 == 9 }
        r.server.mac.appHidden(pid: getpid(), hidden: false)
        XCTAssertTrue(native(r, 9))
    }

    func testAMissedEnterOffScreenDoesNotTakeMacOSThere() {
        let r = rig()
        _ = r.server.dispatch(Dispatch(name: "view", args: ["4"]))
        fake(r).onScreen = { _ in false }
        r.server.mac.windowFullscreen(id: 2, fullscreen: true)
        XCTAssertTrue(native(r, 2))
        XCTAssertEqual(viewed(r), 1 << 3, "macOS shows the desktop: mango's view stays")
    }

    func testEnteringLeavesOverview() {
        let r = rig()
        _ = r.server.dispatch(Dispatch(name: "toggleoverview"))
        XCTAssertTrue(r.server.anyOverview)
        fullscreen(r, 2, true)
        XCTAssertFalse(r.server.anyOverview)
        XCTAssertTrue(native(r, 2))
    }

    /// As macOS does it: the window fills the screen in fullscreen and comes out where macOS puts it.
    func macOSFullscreen(_ r: EngineRig, _ id: ClientID, _ on: Bool, outAt: CGRect = CGRect(x: 300, y: 200, width: 700, height: 500)) {
        let f = on ? r.monitor.screen.frame : outAt
        r.app.frames[id] = f
        r.server.mac.windowGeometryChanged(id: id, frame: f, resized: true, isfullscreen: on)
        r.settle(1)
    }

    func testOutOfMacOSFullscreenItFallsIntoItsTile() {
        let r = rig()
        let tile = r.server.clientByWindowID(2)!.geom.insetBy(dx: r.server.clientByWindowID(2)!.bw, dy: r.server.clientByWindowID(2)!.bw)
        macOSFullscreen(r, 2, true)
        r.server.mac.spaceChanged()
        r.settle(1)
        macOSFullscreen(r, 2, false)
        r.server.mac.spaceChanged()
        r.settle(1)
        XCTAssertEqual(r.app.frames[2], tile, "back on its tile")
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

    func testParkedBeforeMacOSFullscreenIsParkedAgainAfter() {
        let r = rig()
        r.server.clientViewOnMonitor(Arg(ui: 1 << 3), true, r.monitor, true)
        r.settle(1)
        XCTAssertTrue(r.server.clientByWindowID(2)!.parked, "on a tag not viewed")
        macOSFullscreen(r, 2, true)
        r.server.mac.spaceChanged()
        r.settle(1)
        r.server.clientViewOnMonitor(Arg(ui: 1 << 3), true, r.monitor, true)
        r.settle(1)
        macOSFullscreen(r, 2, false, outAt: CGRect(x: 20, y: 50, width: 1600, height: 1000))
        r.app.frames[2] = CGRect(x: 20, y: 50, width: 1600, height: 1000)   // macOS puts it back when its Space change ends
        r.server.mac.spaceChanged()
        r.settle(1)
        XCTAssertTrue(Hider.isParked(r.app.frames[2]!, in: r.screen.frame), "parked again: \(r.app.frames[2]!)")
    }

    /// macOS may be done with the Space change before the window says it is out of fullscreen, and then
    /// moves it back to where it stood: seen in view, it is parked again.
    func testOutOfMacOSFullscreenAfterItsSpaceChangeIsParkedWhereMacOSPutsIt() {
        let r = rig()
        macOSFullscreen(r, 2, true)
        r.server.mac.spaceChanged()
        r.settle(1)
        r.server.clientViewOnMonitor(Arg(ui: 1 << 3), true, r.monitor, true)
        r.settle(1)
        fake(r).onScreen = { $0 != 2 }   // macOS shows the desktop's Space
        r.server.mac.spaceChanged()
        r.settle(0.1)
        XCTAssertEqual(viewed(r), 1 << 3)
        macOSFullscreen(r, 2, false)
        XCTAssertTrue(Hider.isParked(r.app.frames[2]!, in: r.screen.frame), "parked as it comes out: \(r.app.frames[2]!)")
        let back = CGRect(x: 20, y: 50, width: 1600, height: 1000)
        r.app.frames[2] = back   // macOS puts it back where it stood before fullscreen
        r.server.mac.windowGeometryChanged(id: 2, frame: back, resized: false, isfullscreen: nil)
        r.settle(1)
        XCTAssertTrue(Hider.isParked(r.app.frames[2]!, in: r.screen.frame), "parked again: \(r.app.frames[2]!)")
    }

    func testOffItIsOutOfTheLayout() {
        let r = rig(on: false)
        fullscreen(r, 2, true)
        XCTAssertNil(r.server.clientByWindowID(2))
        XCTAssertEqual(viewed(r), 1)
    }

    func testFollowingMacOSBackToTheDesktopMovesNoFocus() {
        let r = rig()
        fullscreen(r, 2, true)
        fake(r).focused = []
        fake(r).onScreen = { _ in false }
        r.server.mac.spaceChanged()
        XCTAssertTrue(fake(r).focused.isEmpty, "no native focus that could take macOS to another Space")
    }

    func testWhatThePortKnewIsForgottenAndNothingIsWrittenToIt() {
        let r = rig()
        let c = r.server.clientByWindowID(2)!
        r.app.minSize[2] = CGSize(width: 1200, height: 900)   // the app keeps it larger than its tile
        r.server.clients.append(r.server.clients.removeFirst())   // a new tile: written
        r.arrange()
        r.settle(3)
        XCTAssertNotNil(c.refusedSize)
        fullscreen(r, 2, true)
        XCTAssertNil(c.refusedSize)
        let frame = r.app.frames[2]
        r.server.mac.windowGeometryChanged(id: 2, frame: r.monitor.screen.frame, resized: true, isfullscreen: true)
        r.settle(1)
        XCTAssertEqual(r.app.frames[2], frame, "macOS moving it is not the user moving it")
    }
}
