#if os(macOS) && KEEFORGE_AUTO_TYPE
import Carbon.HIToolbox
import CoreGraphics
import Foundation

@MainActor
protocol AutoTypeEventPosting: AnyObject {
    /// Types one character (a whole grapheme cluster), on its real key where `layout` has one.
    func postText(_ character: String, layout: AutoTypeKeyboardLayout)
    func postKey(_ key: AutoTypeKey, modifiers: AutoTypeModifiers, layout: AutoTypeKeyboardLayout)
}

/// One low-level keyboard event. Modifier presses become `flagsChanged`
/// events; `flags` is the modifier state after the event.
struct AutoTypeKeyEvent: Sendable, Equatable {
    var keyCode: CGKeyCode
    var keyDown: Bool
    var flags: AutoTypeModifiers
    var isModifier: Bool = false
    var text: String?
}

/// Posts synthetic keystrokes to the session tap: the layout's keycode and
/// modifiers, plus the Unicode string for text. Modifiers are pressed as keys
/// of their own around the key, because remote-desktop and VM clients track
/// modifier state from those events rather than from each key's flags.
/// Requires the post-event privilege (`AutoTypePermission`).
@MainActor
final class CGEventAutoTypePoster: AutoTypeEventPosting {
    private let send: @MainActor (AutoTypeKeyEvent) throws -> Void

    nonisolated init(send: @escaping @MainActor (AutoTypeKeyEvent) throws -> Void = CGEventAutoTypePoster.postToSession) {
        self.send = send
    }

    func postText(_ character: String, layout: AutoTypeKeyboardLayout) {
        post(layout.keystroke(forText: character))
    }

    func postKey(_ key: AutoTypeKey, modifiers: AutoTypeModifiers, layout: AutoTypeKeyboardLayout) {
        guard let keystroke = layout.keystroke(for: key, modifiers: modifiers) else { return }
        post(keystroke)
    }

    func post(_ keystroke: AutoTypeKeystroke) {
        var held: AutoTypeModifiers = []
        var pressed: [(modifier: AutoTypeModifiers, keyCode: CGKeyCode)] = []
        // Runs even when a send fails partway, so no modifier is left held down.
        defer {
            for press in pressed.reversed() {
                held.remove(press.modifier)
                try? send(AutoTypeKeyEvent(keyCode: press.keyCode, keyDown: false, flags: held, isModifier: true))
            }
        }
        do {
            for (modifier, keyCode) in AutoTypeModifiers.keyCodes where keystroke.modifiers.contains(modifier) {
                held.insert(modifier)
                pressed.append((modifier, keyCode))
                try send(AutoTypeKeyEvent(keyCode: keyCode, keyDown: true, flags: held, isModifier: true))
            }
            try send(AutoTypeKeyEvent(keyCode: keystroke.keyCode, keyDown: true, flags: held, text: keystroke.text))
            try send(AutoTypeKeyEvent(keyCode: keystroke.keyCode, keyDown: false, flags: held, text: keystroke.text))
        } catch {
            return
        }
    }

    private struct EventCreationFailed: Error {}

    nonisolated static func postToSession(_ keyEvent: AutoTypeKeyEvent) throws {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyEvent.keyCode, keyDown: keyEvent.keyDown) else {
            throw EventCreationFailed()
        }
        if keyEvent.isModifier { event.type = .flagsChanged }
        // Always set, so a modifier the user still holds cannot change the character.
        event.flags = keyEvent.flags.eventFlags
        if let text = keyEvent.text {
            let utf16 = Array(text.utf16)
            utf16.withUnsafeBufferPointer { buffer in
                event.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
            }
        }
        event.post(tap: .cgSessionEventTap)
    }
}

extension AutoTypeModifiers {
    /// The left-hand modifier keys, in the order they are pressed.
    static let keyCodes: [(AutoTypeModifiers, CGKeyCode)] = [
        (.control, CGKeyCode(kVK_Control)), (.option, CGKeyCode(kVK_Option)),
        (.shift, CGKeyCode(kVK_Shift)), (.command, CGKeyCode(kVK_Command)),
    ]
}
#endif
