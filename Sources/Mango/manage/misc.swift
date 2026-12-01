import CoreGraphics

// not in mango: get_parent_process, is_descendant_process (swallowing), get_layout_abbr, client_at_point
// (the overview's cards are the port's), layer_ignores_focus (no layer shell), and the protocols
// (decoration, idle inhibit, session lock, capture, selection, drm lease, mango_global_filter)

package extension MangoServer {
    // not in mango: the scene is the port's (mango_scene_node_at over layers_wrap); no layer surface, bar or
    // local coordinates
    package func nodeAtPoint(_ p: CGPoint) -> (surface: ClientID?, c: Client?) {
        system.sceneNodeAt(p)
    }

    /// Not in mango: the client's scene node where it stands, its surface with the border.
    func clientGeom(_ c: Client) -> CGRect {
        let bw = borderWidth(c, on: c.mon ?? selectedMonitor)
        return CGRect(origin: system.sceneSurfaceCoords(c), size: system.clientGetGeometry(c).size).insetBy(dx: -bw, dy: -bw)
    }
}
