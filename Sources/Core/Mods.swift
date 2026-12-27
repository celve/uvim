import CoreGraphics

/// Canonical modifier set — decoupled from the CGEvent bit layout so
/// persisted preferences stay stable. uvim's copy carries no NSEvent or
/// Carbon conversions (no recorder, no Carbon hotkeys).
public struct Mods: OptionSet, Hashable, Codable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let command = Mods(rawValue: 1 << 0)
    public static let option  = Mods(rawValue: 1 << 1)
    public static let control = Mods(rawValue: 1 << 2)
    public static let shift   = Mods(rawValue: 1 << 3)
    public static let fn      = Mods(rawValue: 1 << 4)   // Fn / Globe

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(Int.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// From CGEvent flags (the event tap).
    public init(cgFlags: CGEventFlags) {
        var mods: Mods = []
        if cgFlags.contains(.maskCommand)     { mods.insert(.command) }
        if cgFlags.contains(.maskAlternate)   { mods.insert(.option) }
        if cgFlags.contains(.maskControl)     { mods.insert(.control) }
        if cgFlags.contains(.maskShift)       { mods.insert(.shift) }
        if cgFlags.contains(.maskSecondaryFn) { mods.insert(.fn) }
        self = mods
    }

    public var glyphs: String {
        var glyphs = ""
        if contains(.fn)      { glyphs += "🌐" }
        if contains(.control) { glyphs += "⌃" }
        if contains(.option)  { glyphs += "⌥" }
        if contains(.shift)   { glyphs += "⇧" }
        if contains(.command) { glyphs += "⌘" }
        return glyphs
    }
}

/// One key with its modifiers, as preferences store a shortcut.
public struct KeyChord: Hashable, Sendable {
    public var keyCode: Int
    public var mods: Mods

    public init(keyCode: Int, mods: Mods) {
        self.keyCode = keyCode
        self.mods = mods
    }

    /// Whether it writes in a text field, as every key can without ⌘ or ⌃: ⌥F writes ƒ.
    public var types: Bool { mods.isDisjoint(with: [.command, .control]) }

    /// Why it cannot be a shortcut of uvim's, nil when it can; `name` is what the user sees, `character` what its key writes alone.
    public func refusal(name: String, character: String, isVims: Bool) -> String? {
        if types { return "\(name) can type in a text field. Hold ⌘ or ⌃ with it." }
        if isVims { return "\(name) is a Vim key. Hold ⌘ or ⌥ as well." }
        if mods == .command, "qwaszxcv\t".contains(character) { return "Every app needs \(name). Hold ⇧, ⌃ or ⌥ as well." }
        return nil
    }
}
