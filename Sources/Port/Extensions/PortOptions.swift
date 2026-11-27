import Mango
enum PortOptions {
    static let setters: [String: ConfigOptions.Setter] = {
        typealias O = ConfigOptions
        var t: [String: ConfigOptions.Setter] = [:]
        t["chutney_hyper_modifier"] = { config, value in
            guard let mods = BindingParser.parseMod(value), !mods.isEmpty, !mods.contains(.hyper) else {
                return .invalid("Invalid chutney_hyper_modifier: \(value)")
            }
            config.chutneyHyperModifier = value
            return .applied
        }
        t["chutney_hyper_key"] = { config, value in
            let v = value.lowercased()
            guard ["", "none"].contains(v) || KeyboardOptions.hyperKey(v) != nil else {
                return .invalid("Invalid chutney_hyper_key: \(value) (caps_lock, left_/right_ control, shift, option or command, f1 … f12)")
            }
            config.chutneyHyperKey = v == "none" ? "" : v
            return .applied
        }
        t["chutney_menu_bar"] = O.bool(\.chutneyMenuBar)
        t["chutney_menu_bar_tag_style"] = { config, value in
            let v = value.lowercased()
            guard ["square", "circle", "text"].contains(v) else {
                return .invalid("Invalid chutney_menu_bar_tag_style: \(value) (square, circle or text)")
            }
            config.chutneyMenuBarTagStyle = v
            return .applied
        }
        t["chutney_menu_config"] = { config, value in
            config.chutneyMenuConfig = value.trimmingCharacters(in: .whitespaces)
            return .applied
        }
        t["chutney_menu_bar_logo"] = { config, value in
            switch value.lowercased() {
            case "1", "color", "colour": config.chutneyMenuBarLogo = "color"
            case "mono": config.chutneyMenuBarLogo = "mono"
            case "0": config.chutneyMenuBarLogo = "off"
            default: return .invalid("Invalid chutney_menu_bar_logo: \(value) (color, mono or 0)")
            }
            return .applied
        }
        t["chutney_menu_bar_layout"] = O.bool(\.chutneyMenuBarLayout)
        t["chutney_menu_bar_mode"] = O.bool(\.chutneyMenuBarMode)
        t["chutney_macos_appearance"] = O.bool(\.chutneyMacOSAppearance)
        t["chutney_tab_bar_decorate_icon"] = O.bool(\.chutneyTabBarDecorateIcon)
        t["chutney_group_bar_decorate_icon"] = O.bool(\.chutneyGroupBarDecorateIcon)
        t["chutney_workspace_overview_layout"] = O.bool(\.chutneyWorkspaceOverviewLayout)
        t["chutney_monocle_tab_drag"] = O.bool(\.chutneyMonocleTabDrag)
        t["chutney_overlap_warning"] = O.bool(\.chutneyOverlapWarning)
        t["chutney_fullscreen_tag"] = O.bool(\.chutneyFullscreenTag)
        t["chutney_fit_layout"] = { config, value in
            guard let level = Int(value.trimmingCharacters(in: .whitespaces)), (0...3).contains(level) else {
                return .invalid("Invalid chutney_fit_layout: \(value) (0, 1: the menu, 2: and a notification, 3: by itself)")
            }
            config.chutneyFitLayout = level
            return .applied
        }
        t["chutney_keybindings_spotlight_launch"] = O.bool(\.chutneyKeybindingsSpotlightLaunch)
        t["chutney_layout_switcher_keys"] = { config, value in
            let keys = value.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let arrows: Set<String> = ["left", "down", "up", "right"]
            guard keys.count == 4, keys.allSatisfy({ $0.count == 1 || arrows.contains($0) }) else {
                return .invalid("Invalid chutney_layout_switcher_keys: \(value) (four keys: left,down,up,right or h,j,k,l)")
            }
            config.chutneyLayoutSwitcherKeys = keys
            return .applied
        }
        return t
    }()
}
