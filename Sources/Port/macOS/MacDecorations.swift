import AppKit
import Mango

/// mango's borders and bars as the port shows them: drawn where the windows stand on the screen (not
/// where mango has written them, till their apps answer), and shown again when an app answers.
extension MacWindowSystem {
    /// The borders and bars mango last drew, shown again where the windows stand now: an app answered,
    /// and nothing of mango's changed.
    func showAgain() {
        showBorders()
        if let d = drawnTabBars { showTabBars(d.strips, style: d.style) }
        if let d = drawnGroupBars { showGroupBars(d.strips, style: d.style) }
    }

    func showBorders() {
        let specs = MacOSAppearance.borders(shownBorders(drawnBorders), server.config)
        borders.update(specs)
        for c in server.clientsAll where onEdgePlate(c) { panels.setEdgePlateBorder(c.windowID, plateBorder(c)) }
    }

    /// The borders macOS shows now: mango's, around the window where it stands. A parked window has
    /// none, and a window coming back from parking gets its border when the app has moved it
    /// (showsBorder). Port extension: chutney_fullscreen_tag. No border for a window in its own
    /// fullscreen Space.
    func shownBorders(_ specs: [BorderSpec]) -> [BorderSpec] {
        specs.compactMap { s in
            guard let c = server.clientByWindowID(s.id) else { return s }
            if !showsBorder(c) || leftToMacOS(c) { return nil }
            guard let d = lag(c) else { return nil }
            var s = s
            s.frame = CGRect(x: s.frame.minX + d.dx, y: s.frame.minY + d.dy,
                             width: s.frame.width + d.dw, height: s.frame.height + d.dh)
            return s
        }
    }

    /// A strip moves with its window's border (lag): bars and border lie together. A parked window's tab
    /// bar is not shown.
    func followingWindows(_ strips: [TabStrip], tabs: Bool) -> [TabStrip] {
        strips.compactMap { strip in
            guard let c = server.clientByWindowID(strip.above) else { return strip }
            if tabs && c.parked { return nil }
            guard let d = lag(c), d.dx != 0 || d.dy != 0 else { return strip }
            var s = strip
            s.frame.origin.x += d.dx
            s.frame.origin.y += d.dy
            for i in s.segments.indices {
                s.segments[i].frame.origin.x += d.dx
                s.segments[i].frame.origin.y += d.dy
            }
            return s
        }
    }

    func showTabBars(_ strips: [TabStrip], style: TabStripStyle) {
        let strips = followingWindows(strips, tabs: true)
        var style = withAppIcons(style, server.config.chutneyTabBarDecorateIcon)
        style.decorate = MacOSAppearance.bar(style.decorate, set: server.config.tabbardata, server.config)
        tabBars.update(strips, style: style, keyFocus: server.focused?.windowID)
        let frames = strips.map { CGRect(x: $0.frame.minX, y: $0.frame.minY, width: $0.frame.width, height: $0.barHeight) }
        router.publish { $0.tabBarFrames = frames }
    }

    func showGroupBars(_ strips: [TabStrip], style: TabStripStyle) {
        let strips = followingWindows(strips, tabs: false)
        var style = withAppIcons(style, server.config.chutneyGroupBarDecorateIcon)
        style.decorate = MacOSAppearance.bar(style.decorate, set: server.config.groupbardata, server.config)
        groupBars.update(strips, style: style, keyFocus: server.focused?.windowID)
        let frames = strips.map { CGRect(x: $0.frame.minX, y: $0.frame.minY, width: $0.frame.width, height: $0.barHeight) }
        router.publish { $0.groupBarFrames = frames }
    }
}
