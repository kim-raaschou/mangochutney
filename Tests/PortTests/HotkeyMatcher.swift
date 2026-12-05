@testable import Mango
@testable import Port

/// A key event matched against a list of binds as the router does it, without a router.
final class HotkeyMatcher {
    var bindings: [KeyBinding] = []
    var mode = "default"

    func match(_ ev: KeyEvent, lastHeldIsThisKey: Bool) -> [KeyBinding] {
        Keyboard.keyboardCheckKeybinding(bindings, mode: mode, keyCode: ev.keyCode, mods: ev.mods, isDown: ev.isDown,
                                         keyModifier: ev.isModifierKey ? InputRouter.modifier(forKeyCode: ev.keyCode) : nil,
                                         lastHoldKeycodeIsThisKey: lastHeldIsThisKey, isRepeat: ev.isRepeat)
    }
}
