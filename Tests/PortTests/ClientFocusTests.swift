import XCTest
@testable import Mango
@testable import Port

/// mango's client_focus (client.c): the seat, the early return, lift and the end's notify.
@MainActor
final class ClientFocusTests: MangoTestCase {
    func rig() -> (EngineRig, Client, Client) {
        let r = EngineRig()
        let a = r.window(1), b = r.window(2)
        r.arrange()
        r.server.clientFocus(a, true)
        r.settle()
        fake(r).focused = []
        fake(r).raised = []
        return (r, a, b)
    }

    func fake(_ r: EngineRig) -> FakeWindowSystem { r.server.system as! FakeWindowSystem }

    func testTheSeatIsTheClientMangoLastNotified() {
        let (r, a, b) = rig()
        XCTAssertTrue(r.server.system.keyboardFocusedSurface === a)
        r.server.clientFocus(b, true)
        XCTAssertTrue(r.server.system.keyboardFocusedSurface === b)
        r.settle()
        XCTAssertEqual(fake(r).focused.map(\.id), [b.windowID])
    }

    func testAlreadyFocusedItReturnsEarly() {
        let (r, a, b) = rig()
        r.monitor.prevsel = b
        r.server.clientFocus(a, true)
        XCTAssertEqual(r.monitor.prevsel?.windowID, b.windowID, "the state is left as it is")
        r.settle()
        XCTAssertTrue(fake(r).focused.isEmpty, "no notify")
        XCTAssertEqual(fake(r).raised, [a.windowID], "lift comes before the early return")
    }

    func testAPressOnTheClientsPopupLeavesMacOSAsItIs() {
        let (r, a, _) = rig()
        fake(r).fakeNative.surfaceOverride = 999
        fake(r).fakeNative.owners[999] = a.pid
        r.server.system.keyboardNotifyClearFocus()   // the popup has the keyboard
        r.server.mac.popupMouseDown(at: CGPoint(x: a.geom.midX, y: a.geom.midY))
        r.server.clientFocus(a, true)
        r.settle()
        XCTAssertTrue(fake(r).focused.isEmpty)
        XCTAssertTrue(fake(r).raised.isEmpty)
    }

    func testAPressOnAWindowGetsItsFocusAtTheRelease() {
        let (r, _, b) = rig()
        let p = CGPoint(x: b.geom.midX, y: b.geom.midY)
        r.server.mac.plainMouseDown(at: p)
        r.server.clientFocus(b, true)
        r.settle()
        XCTAssertTrue(fake(r).focused.isEmpty, "no mouse down and up to the app while the button is held")
        r.server.mac.userButtonReleased(button: 0, at: p)
        r.settle()
        XCTAssertEqual(fake(r).focused.map(\.id), [b.windowID])
        XCTAssertEqual(fake(r).focused.first?.raise, true)
    }

    func testFocusedAgainPrevselIsSel() {
        let (r, a, _) = rig()
        r.server.system.keyboardNotifyClearFocus()
        r.server.clientFocus(a, true)
        XCTAssertEqual(r.monitor.prevsel?.windowID, a.windowID)
        XCTAssertEqual(r.monitor.sel?.windowID, a.windowID)
    }

    func testLiftAndFocusAreOneNativeCall() {
        let (r, _, b) = rig()
        r.server.clientFocus(b, true)
        r.settle()
        XCTAssertEqual(fake(r).focused.first?.id, b.windowID)
        XCTAssertEqual(fake(r).focused.first?.raise, true)
        XCTAssertTrue(fake(r).raised.isEmpty, "the raise goes with the focus")
    }

    func testWithoutLiftTheKeyboardStillMoves() {
        let (r, _, b) = rig()
        r.server.clientFocus(b, false)
        r.settle()
        XCTAssertEqual(fake(r).focused.first?.id, b.windowID, "client_notify_enter, as sloppy focus gives it")
        XCTAssertEqual(fake(r).focused.first?.raise, false)
    }

    func testAClickInMacOSUpdatesSelAndSendsNoFocusBack() {
        let (r, _, b) = rig()
        r.server.mac.windowFocused(id: b.windowID)
        XCTAssertEqual(r.monitor.sel?.windowID, b.windowID)
        XCTAssertTrue(r.server.system.keyboardFocusedSurface === b)
        r.settle()
        XCTAssertTrue(fake(r).focused.isEmpty, "macOS has it already")
    }

    func testAnotherAppTakingTheKeyboardClearsTheSeat() {
        let (r, a, _) = rig()
        r.server.mac.appActivated(pid: a.pid + 1)
        XCTAssertNil(r.server.system.keyboardFocusedSurface)
        r.server.clientFocus(a, true)
        r.settle()
        XCTAssertEqual(fake(r).focused.map(\.id), [a.windowID], "given back")
    }

    func testAGoneClientIsNotTheSeat() {
        let (r, a, _) = rig()
        r.server.handleClientUnmap(a)
        r.server.handleClientDestroy(a)
        XCTAssertFalse(r.server.system.keyboardFocusedSurface === a)
    }

    func testWhileHeldNoFocusGoesToMacOSUntilReleased() {
        let (r, _, b) = rig()
        r.server.holdNativeFocus = true
        r.server.clientFocus(b, true)
        r.settle()
        XCTAssertTrue(fake(r).focused.isEmpty)
        r.server.holdNativeFocus = false
        r.settle()
        XCTAssertEqual(fake(r).focused.map(\.id), [b.windowID])
    }

    func testFocusingNothingClearsTheSeat() {
        let (r, _, _) = rig()
        r.server.clientFocus(nil, false)
        XCTAssertNil(r.server.system.keyboardFocusedSurface)
    }

    func testAParkedGroupMemberIsNotRaised() {
        let (r, a, b) = rig()
        r.server.clientGroupJoin(b, a)
        r.arrange()
        XCTAssertTrue(r.server.clientIsGroupMember(b))
        r.settle()
        fake(r).raised = []
        r.server.system.keyboardNotifyClearFocus()
        r.server.clientFocus(b, true)
        r.settle()
        XCTAssertFalse(fake(r).raised.contains(where: { id in r.server.clientByWindowID(id).map { r.server.clientIsParked($0) } == true }),
                       "a parked group member is not raised")
    }

    func testTheGroupMemberSwitchedToIsLifted() {
        let (r, a, b) = rig()
        r.server.clientGroupJoin(b, a)
        r.arrange()
        r.settle()
        let shown = a.isGroupFocus ? a : b, other = shown === a ? b : a
        XCTAssertTrue(other.parked)
        fake(r).focused = []
        r.server.groupFocus(Arg(i: shown.groupNext === other ? NEXT : PREV))
        r.settle()
        XCTAssertEqual(r.server.focused?.windowID, other.windowID)
        XCTAssertEqual(fake(r).focused.last?.id, other.windowID)
        XCTAssertEqual(fake(r).focused.last?.raise, true,
                       "parked when it is focused, placed by the arrange after: macOS gets it lifted")
    }
}
