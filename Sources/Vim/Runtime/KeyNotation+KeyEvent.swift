import Core

public extension KeyNotation {
    /// nil means "not vim's key" — the controller passes it through untouched.
    static func token(
        for event: KeyEvent, profile: CapabilityProfile = CapabilityProfile(),
        escapeEngages: Bool = false, navigationKey: Bool = false
    ) -> String? {
        guard event.kind == .keyDown else { return nil }
        return token(
            keyCode: event.keyCode, chord: event.mods, characters: event.characters, profile: profile,
            escapeEngages: escapeEngages, navigationKey: navigationKey
        )
    }
}
