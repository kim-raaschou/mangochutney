import Foundation
import CoreGraphics
import Mango
extension MangoServer {
    func registerPortExtensions() {
        portHooks = PortHooks()
        portHooks.configWriteIsOwn = { paths in paths.allSatisfy { MenuSave.isOwnWrite(URL(fileURLWithPath: $0)) } }
        portHooks.extraDispatchers["chutney_launch_or_focus"] = { server, d in
            guard let app = d.args.first, !app.isEmpty, app != "0" else { return "missing app" }
            server.launchOrFocus(app, command: d.args.dropFirst().joined(separator: ","))
            return nil
        }
        portHooks.extraDispatchers["chutney_restart"] = { server, _ in
            (server.system as? MacWindowSystem)?.restarting = true
            return server.dispatch(Dispatch(name: "quit"))
        }
        portHooks.extraDispatchers["chutney_keybindings"] = { server, _ in
            HotkeysPalette.shared.toggle(server)
            return nil
        }
        portHooks.extraDispatchers["chutney_fit_layout"] = { server, _ in
            FitLayout.fit(server)
            return nil
        }
        portHooks.extraDispatchers["chutney_view_fullscreen"] = { server, d in
            FullscreenTag.viewDispatch(server, d.args.first ?? "")
        }
        portHooks.extraDispatchers["chutney_toggle_fullscreen"] = { server, d in
            FullscreenTag.toggleDispatch(server, d.args.first ?? "")
        }
        portHooks.extraDispatchers["chutney_layout_switcher"] = { server, _ in
            LayoutPalette.shared.toggle(server)
            return nil
        }
        func memory(_ server: MangoServer) -> WindowMemory? { (server.system as? MacWindowSystem)?.memory }
        (system as? MacWindowSystem)?.fullscreenHooks = FullscreenTagHooks(self)   // chutney_fullscreen_tag
        (system as? MacWindowSystem)?.statusFollowers = [{ FitLayout.statusChanged($0) }]   // chutney_fit_layout
        let tabDrag = MonocleTabDrag(self)   // chutney_monocle_tab_drag
        (system as? MacWindowSystem)?.barDragHooks = (pressed: { tabDrag.pressed($0, at: $1) }, dragged: { tabDrag.dragged(to: $0) })
        portHooks.windowLeaving = { server, c, group, focus, order in
            FullscreenTag.unmapped(server, c)   // before the memory, which keeps its own tags
            memory(server)?.leaving(server, c, group: group, groupFocus: focus, order: order)
        }
        portHooks.ipcGets["get binds"] = { server in ShortcutFormatter.bindsReply(server.shortcutRows) }
        portHooks.titleMessageBarGeometry = { server, m in LaunchOrFocusPicker.shared.titleMessageBarGeometry(server, m) }
        portHooks.barsInsideBorder = { server in server.config.chutneyMacOSAppearance }
        portHooks.configLoaded.append { server in (server.system as? MacWindowSystem)?.configLoaded(server.config) }
        portHooks.configLoaded.append { server in
            for b in KeyboardOptions.unreachable(server.config) {
                mangoError(true, .info, "\(b): these keys held are HYPER (chutney_hyper_modifier), so the binding is never reached; write HYPER")
            }
        }
        // The type is written out: Swift 6.3 finds the bare trailing closure ambiguous.
        let syncTheme: @MainActor (MangoServer) -> Void = { server in
            guard ChutneyTheme.sync(configURL: server.configURL, style: server.config.chutneyMacOSAppearance) else { return }
            mangoError(true, .info, "chutney_macos_appearance: \(ChutneyTheme.fileName) written for chutney_macos_appearance=\(server.config.chutneyMacOSAppearance ? 1 : 0)")
            DispatchQueue.main.async { MainActor.assumeIsolated { server.reloadConfig(nil) } }
        }
        portHooks.configLoaded.append(syncTheme)
        observeMacOSTheme()
    }
}

extension MangoServer {
    /// Port extension: not in mango. focus_monitor's steps once it has the monitor, for the port's
    /// menus, which know the monitor itself rather than its name.
    func chutneyFocusMonitor(_ tm: Monitor) {
        guard tm !== selectedMonitor else { return }
        setSelectedMonitor(tm)
        if config.warpcursor { pointerWarpToMonitor(tm) }
        if let c = clientFocusTop(tm) {
            clientFocus(c, true)
        } else {
            tm.sel = nil
            system.keyboardNotifyClearFocus()
            clientFocus(nil, false)
        }
    }
}
