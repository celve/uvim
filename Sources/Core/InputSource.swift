import Carbon.HIToolbox
import CoreGraphics

/// The keyboard input source macOS has selected, which an input method can hold letters back in (LIN-2053).
public enum InputSource {
    /// The selected input method's ID, such as `com.apple.inputmethod.SCIM.Shuangpin`; nil under a layout such as U.S.
    public static func selectedMethod() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let type = property(source, kTISPropertyInputSourceType),
              type != kTISTypeKeyboardLayout as String else { return nil }
        return property(source, kTISPropertyInputSourceID)
    }

    /// The current keyboard layout's text for the key under the event's own flags; main thread only, as TIS requires.
    public static func text(forKey keyCode: Int, flags: CGEventFlags) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        var carbon = 0
        if flags.contains(.maskShift) { carbon |= shiftKey }
        if flags.contains(.maskAlphaShift) { carbon |= alphaLock }
        if flags.contains(.maskAlternate) { carbon |= optionKey }
        if flags.contains(.maskCommand) { carbon |= cmdKey }
        var deadKeys: UInt32 = 0
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout in
            UCKeyTranslate(
                layout, UInt16(keyCode), UInt16(kUCKeyActionDown), UInt32((carbon >> 8) & 0xFF), UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, 4, &length, &buffer
            )
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: buffer, count: length)
    }

    private static func property(_ source: TISInputSource, _ key: CFString) -> String? {
        guard let value = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String
    }
}

extension KeyChord {
    private static let keyNames = [
        36: "⏎", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc", 76: "⌤", 115: "↖", 116: "⇞", 117: "⌦", 119: "↘", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]

    /// What the key writes alone, under the current layout.
    public var character: String { InputSource.text(forKey: keyCode, flags: []) ?? "" }

    /// As menus write it, such as ⇧⌘K; macOS itself marks arrows and F-keys as Globe's, which says nothing of the user's hand.
    public var name: String {
        let named = Self.keyNames[keyCode]
        return (named == nil ? mods : mods.subtracting(.fn)).glyphs + (named ?? (character.isEmpty ? "key \(keyCode)" : character.uppercased()))
    }
}
