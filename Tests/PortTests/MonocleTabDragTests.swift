import XCTest
@testable import Mango
@testable import Port

/// A tab dragged off a bar: mango's group bar (pointer_process_motion's group_bar_drag_pending), and the
/// monocle's tab bar with chutney_monocle_tab_drag (Port extension).
@MainActor
final class MonocleTabDragTests: MangoTestCase {
    func twoMonitors(_ r: EngineRig) -> Monitor {
        let side = Screen(displayID: 2, name: "Side", frame: CGRect(x: 1728, y: 0, width: 1920, height: 1080),
                          workArea: CGRect(x: 1728, y: 0, width: 1920, height: 1080), scale: 1, isMain: false)
        r.server.rebuildMonitors(screens: [r.screen, side])
        return r.server.monitors.first { $0.screen.name == "Side" }!
    }

    /// The press on a bar at `from` as the tap and the bar's panel give it, a drag to `to`, and the release.
    func dragOffBar(_ r: EngineRig, _ c: Client, isTab: Bool, from: CGPoint, to: CGPoint) {
        let fake = r.server.system as! FakeWindowSystem
        let router = fake.router
        router.server = r.server
        router.publish { $0.tabBarFrames = [CGRect(x: from.x - 50, y: from.y - 10, width: 100, height: 20)] }
        fake.fakePointer = from
        fake.fakeMouseButtons = 1
        _ = router.mouseButton(MouseButtonEvent(button: 0, mods: [], isDown: true, location: from))
        r.server.mac.barPress(c.windowID, isTab: isTab, right: false, onClose: false)
        r.settle()
        for i in 1...10 {
            let p = CGPoint(x: from.x + (to.x - from.x) * CGFloat(i) / 10, y: from.y + (to.y - from.y) * CGFloat(i) / 10)
            fake.fakePointer = p
            router.dragged(p)
            r.settle()
        }
        fake.fakeMouseButtons = 0
        _ = router.mouseButton(MouseButtonEvent(button: 0, mods: [], isDown: false, location: to))
        r.settle(0.3)
    }

    func testAMonocleTabDraggedToTheOtherMonitorGoesThere() {
        let r = EngineRig()
        let side = twoMonitors(r)
        r.monitor.pertag.ltidxs[getMonCurtag(r.monitor)] = .monocle
        r.server.config.chutneyMonocleTabDrag = true
        let a = r.map(1), _ = r.map(2)
        r.arrange()
        r.settle()
        dragOffBar(r, a, isTab: true, from: CGPoint(x: a.geom.midX, y: a.geom.minY + 5), to: CGPoint(x: 2600, y: 500))
        XCTAssertTrue(a.mon === side, "let go on the other monitor, the window is there")
        XCTAssertNil(r.server.grabClient)
    }

    func testWithoutTheKeyAMonocleTabStaysAClick() {
        let r = EngineRig()
        _ = twoMonitors(r)
        r.monitor.pertag.ltidxs[getMonCurtag(r.monitor)] = .monocle
        let a = r.map(1), _ = r.map(2)
        r.arrange()
        r.settle()
        let home = r.monitor
        dragOffBar(r, a, isTab: true, from: CGPoint(x: a.geom.midX, y: a.geom.minY + 5), to: CGPoint(x: 2600, y: 500))
        XCTAssertTrue(a.mon === home, "as in mango, a monocle tab is not dragged")
    }
}
