#if os(macOS) && KEEFORGE_AUTO_TYPE
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// One key press to post: a virtual keycode, the modifiers held with it, and
/// the Unicode string for text, so apps reading either get the same character.
struct AutoTypeKeystroke: Sendable, Equatable {
    var keyCode: CGKeyCode
    var modifiers: AutoTypeModifiers
    var text: String?
}

/// Which physical key produces each character on a keyboard layout. Remote
/// desktop and VM clients forward keycodes, not Unicode strings, so text is
/// typed on the real key wherever the layout has one.
struct AutoTypeKeyboardLayout: Sendable {
    /// Tried in order, so the plainest way to type a character wins.
    static let modifierCombinations: [AutoTypeModifiers] = [[], .shift, .option, [.option, .shift]]

    private let keys: [String: (keyCode: CGKeyCode, modifiers: AutoTypeModifiers)]

    /// Builds the reverse table from `translate`, which answers what one key
    /// with one modifier combination types (nil for nothing or a dead key).
    init(translate: (CGKeyCode, AutoTypeModifiers) -> String?) {
        var keys: [String: (keyCode: CGKeyCode, modifiers: AutoTypeModifiers)] = [:]
        for modifiers in Self.modifierCombinations {
            for keyCode in CGKeyCode(0)..<128 {
                guard let text = translate(keyCode, modifiers),
                      text.count == 1,
                      text.unicodeScalars.allSatisfy({ $0.properties.generalCategory != .control }),
                      keys[text] == nil
                else { continue }
                keys[text] = (keyCode, modifiers)
            }
        }
        self.keys = keys
    }

    /// A character with no key on the layout (emoji, CJK) goes out as a
    /// Unicode string on keycode 0, as KeePassXC types everything.
    func keystroke(forText character: String) -> AutoTypeKeystroke {
        guard let key = keys[character] else {
            return AutoTypeKeystroke(keyCode: 0, modifiers: [], text: character)
        }
        return AutoTypeKeystroke(keyCode: key.keyCode, modifiers: key.modifiers, text: character)
    }

    /// Nil only for a modified character the layout has no key for.
    func keystroke(for key: AutoTypeKey, modifiers: AutoTypeModifiers) -> AutoTypeKeystroke? {
        guard case .character(let character) = key else {
            return key.virtualKeyCode.map { AutoTypeKeystroke(keyCode: $0, modifiers: modifiers, text: nil) }
        }
        guard let layoutKey = keys[String(character)] else { return nil }
        return AutoTypeKeystroke(keyCode: layoutKey.keyCode, modifiers: layoutKey.modifiers.union(modifiers), text: nil)
    }
}

extension AutoTypeKeyboardLayout {
    /// The layout of the current input source, or of the current ASCII-capable
    /// one when the current source (an input method) has no layout data. Main
    /// thread only, like the TIS calls it makes.
    @MainActor
    static func current() -> AutoTypeKeyboardLayout {
        if let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
           let layout = AutoTypeKeyboardLayout(inputSource: source) {
            return layout
        }
        if let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
           let layout = AutoTypeKeyboardLayout(inputSource: source) {
            return layout
        }
        return AutoTypeKeyboardLayout { _, _ in nil }
    }

    init?(inputSource: TISInputSource) {
        guard let property = TISGetInputSourceProperty(inputSource, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        let keyboardType = UInt32(LMGetKbdType())
        let layout: AutoTypeKeyboardLayout? = data.withUnsafeBytes { buffer in
            guard let keyboardLayout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            return AutoTypeKeyboardLayout { keyCode, modifiers in
                var deadKeyState: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    keyboardLayout,
                    keyCode,
                    UInt16(kUCKeyActionDown),
                    modifiers.carbonKeyState,
                    keyboardType,
                    0,
                    &deadKeyState,
                    characters.count,
                    &length,
                    &characters
                )
                guard status == noErr, deadKeyState == 0, length > 0 else { return nil }
                return String(utf16CodeUnits: characters, count: length)
            }
        }
        guard let layout else { return nil }
        self = layout
    }
}

extension AutoTypeKey {
    /// Nil for `character`, whose keycode depends on the layout.
    var virtualKeyCode: CGKeyCode? {
        let code: Int
        switch self {
        case .tab: code = kVK_Tab
        case .enter: code = kVK_Return
        case .space: code = kVK_Space
        case .backspace: code = kVK_Delete
        case .delete: code = kVK_ForwardDelete
        // Mac keyboards have no Insert; Help sits where it was on extended keyboards.
        case .insert: code = kVK_Help
        case .escape: code = kVK_Escape
        case .up: code = kVK_UpArrow
        case .down: code = kVK_DownArrow
        case .left: code = kVK_LeftArrow
        case .right: code = kVK_RightArrow
        case .home: code = kVK_Home
        case .end: code = kVK_End
        case .pageUp: code = kVK_PageUp
        case .pageDown: code = kVK_PageDown
        case .function(let number):
            let functionKeys = [
                kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8,
                kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16,
            ]
            guard functionKeys.indices.contains(number - 1) else { return nil }
            code = functionKeys[number - 1]
        case .character:
            return nil
        }
        return CGKeyCode(code)
    }
}

extension AutoTypeModifiers {
    var eventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if contains(.shift) { flags.insert(.maskShift) }
        if contains(.control) { flags.insert(.maskControl) }
        if contains(.option) { flags.insert(.maskAlternate) }
        if contains(.command) { flags.insert(.maskCommand) }
        return flags
    }

    /// `UCKeyTranslate`'s modifier state: Carbon `EventModifiers` shifted down a byte.
    var carbonKeyState: UInt32 {
        var state = 0
        if contains(.shift) { state |= shiftKey }
        if contains(.control) { state |= controlKey }
        if contains(.option) { state |= optionKey }
        if contains(.command) { state |= cmdKey }
        return UInt32((state >> 8) & 0xFF)
    }
}
#endif
