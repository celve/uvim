import Foundation

/// What vim does in one app: engage where a textual field proves itself
/// (`auto`), never (`off`), or bind the app itself when no accessibility
/// surface exists (`forced` — lane-C chords, explicit opt-in only).
public enum VimPolicy: String, CaseIterable, Sendable {
    case auto, off, forced
}

/// The key that enters Normal mode: ⌃[ always does, and `escape` adds Esc.
public enum NormalModeKey: String, CaseIterable, Sendable {
    case controlBracket, escape
}

/// The neutral Prefs store — Core's UserDefaults-backed configuration
/// surface. First resident: the per-app vim policy, consulted by the
/// runtime at *binding* time (never per keystroke).
public enum Prefs {
    static let vimOff = AppList(
        disabledIDsKey: "disabledBundleIDs", disabledPrefixesKey: "disabledBundleIDPrefixes", enabledIDsKey: "enabledBundleIDs"
    )
    static let navigationOff = AppList(
        disabledIDsKey: "navigationDisabledBundleIDs", disabledPrefixesKey: "navigationDisabledBundleIDPrefixes",
        enabledIDsKey: "navigationEnabledBundleIDs"
    )
    static let navigationEnabledKey = "navigationEnabled"
    static let navigationChordKey = "navigationChord"
    static let navigationStateChordKey = "navigationStateChord"
    static let forcedIDsKey = "forcedBundleIDs"
    static let normalModeKeyKey = "normalModeKey"
    static let receivesBetaUpdatesKey = "receivesBetaUpdates"
    static let firstCommandDoneKey = "firstCommandDone"

    /// Apps where engaging vim is destructive by default: terminals (Esc
    /// must reach the shell, or the real vim running inside) and editors
    /// whose users run their own vim emulation.
    static let seedDisabledIDs = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "net.kovidgoyal.kitty",
        "org.alacritty",
        "com.github.wez.wezterm",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "com.microsoft.VSCode",
        "com.todesktop.230313mzl4w4u92",   // Cursor
        "com.apple.dt.Xcode",
        "dev.zed.Zed",
        "com.qvacua.VimR",
        "com.neovide.neovide",
    ]
    static let seedDisabledPrefixes = ["com.jetbrains."]

    /// Canvases, which have nothing to label and use bare letters as tools.
    static let seedCanvasIDs = [
        "com.figma.Desktop",
        "com.bohemiancoding.sketch3",
        "com.adobe.Photoshop",
        "com.adobe.illustrator",
        "com.electron.realtimeboard",   // Miro
        "org.blenderfoundation.blender",
    ]
    static let seedCanvasPrefixes = ["com.seriflabs.affinity"]

    /// Seeds apply until the user writes a key; a written key then owns its
    /// value, so removals of seeded entries persist. (Trade-off: future seed
    /// additions won't reach users who have written the key.)
    public static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            vimOff.disabledIDsKey: seedDisabledIDs,
            vimOff.disabledPrefixesKey: seedDisabledPrefixes,
            vimOff.enabledIDsKey: [String](),
            forcedIDsKey: [String](),   // forced is opt-in: never seeded
            navigationOff.disabledIDsKey: seedDisabledIDs + seedCanvasIDs,
            navigationOff.disabledPrefixesKey: seedDisabledPrefixes + seedCanvasPrefixes,
            navigationOff.enabledIDsKey: [String](),
        ])
    }

    public static var normalModeKey: NormalModeKey {
        get {
            UserDefaults.standard.string(forKey: normalModeKeyKey).flatMap(NormalModeKey.init(rawValue:))
                ?? .escape
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: normalModeKeyKey) }
    }

    /// Off until the user opts in from the menu's Receive Beta Updates.
    public static var receivesBetaUpdates: Bool {
        get { UserDefaults.standard.bool(forKey: receivesBetaUpdatesKey) }
        set { UserDefaults.standard.set(newValue, forKey: receivesBetaUpdatesKey) }
    }

    /// Keyboard navigation, off until the user opts in.
    public static var navigationEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: navigationEnabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: navigationEnabledKey) }
    }

    public static let standardNavigationChord = KeyChord(keyCode: 49, mods: [.command, .shift])

    /// Shows labels, inside a text field too: ⌘⇧Space until the user picks another.
    public static var navigationChord: KeyChord {
        get { chord(forKey: navigationChordKey) ?? standardNavigationChord }
        set { setChord(newValue, forKey: navigationChordKey) }
    }

    /// Enters the navigation state in one press; nil, as until the user picks one, is `navigationChord` pressed again.
    public static var navigationStateChord: KeyChord? {
        get { chord(forKey: navigationStateChordKey).flatMap { $0 == navigationChord ? nil : $0 } }
        set { setChord(newValue, forKey: navigationStateChordKey) }
    }

    /// A stored chord that would type reads as none.
    private static func chord(forKey key: String) -> KeyChord? {
        guard let stored = UserDefaults.standard.dictionary(forKey: key), let keyCode = stored["keyCode"] as? Int,
              let mods = (stored["mods"] as? Int).map(Mods.init) else { return nil }
        let chord = KeyChord(keyCode: keyCode, mods: mods)
        return chord.types ? nil : chord
    }

    private static func setChord(_ chord: KeyChord?, forKey key: String) {
        UserDefaults.standard.set(chord.map { ["keyCode": $0.keyCode, "mods": $0.mods.rawValue] }, forKey: key)
    }

    /// Whether navigation may run in an app, whatever Vim does there; an app without a bundle ID follows the switch alone.
    public static func navigates(in bundleID: String?) -> Bool {
        navigationEnabled && !(bundleID.map(navigationOff.contains) ?? false)
    }

    public static func setNavigates(_ navigates: Bool, in bundleID: String) {
        navigationOff.set(!navigates, for: bundleID)
    }

    /// Set the first time uvim enters Normal mode, which ticks the last step of the Help window's Get Started.
    public static var firstCommandDone: Bool {
        get { UserDefaults.standard.bool(forKey: firstCommandDoneKey) }
        set { UserDefaults.standard.set(newValue, forKey: firstCommandDoneKey) }
    }

    /// The Sparkle channels this install takes updates from besides the default one;
    /// `beta` is the channel scripts/sparkle-release.sh tags a beta's appcast item with.
    public static var updateChannels: Set<String> {
        receivesBetaUpdates ? ["beta"] : []
    }

    public static func policy(for bundleID: String) -> VimPolicy {
        if stringArray(forcedIDsKey).contains(bundleID) { return .forced }
        return isDisabled(bundleID: bundleID) ? .off : .auto
    }

    /// Invariant: `setPolicy(p, for: id)` ⟹ `policy(for: id) == p` — even
    /// for seeded or prefix-family apps (the picker must never show a lie).
    public static func setPolicy(_ policy: VimPolicy, for bundleID: String) {
        var forced = stringArray(forcedIDsKey)
        switch policy {
        case .forced:
            if !forced.contains(bundleID) { forced.append(bundleID) }
            setDisabled(false, for: bundleID)
        case .off:
            forced.removeAll { $0 == bundleID }
            setDisabled(true, for: bundleID)
        case .auto:
            forced.removeAll { $0 == bundleID }
            setDisabled(false, for: bundleID)
        }
        UserDefaults.standard.set(forced, forKey: forcedIDsKey)
    }

    public static func isDisabled(bundleID: String) -> Bool { vimOff.contains(bundleID) }

    public static func setDisabled(_ disabled: Bool, for bundleID: String) { vimOff.set(disabled, for: bundleID) }

    /// The apps a feature is off in, as three stored lists.
    struct AppList {
        let disabledIDsKey: String
        let disabledPrefixesKey: String
        let enabledIDsKey: String

        func contains(_ bundleID: String) -> Bool {
            matches(bundleID,
                    exact: stringArray(disabledIDsKey),
                    prefixes: stringArray(disabledPrefixesKey),
                    exceptions: stringArray(enabledIDsKey))
        }

        func set(_ disabled: Bool, for bundleID: String) {
            var exact = stringArray(disabledIDsKey)
            var exceptions = stringArray(enabledIDsKey)
            if disabled {
                exceptions.removeAll { $0 == bundleID }
                if !exact.contains(bundleID) { exact.append(bundleID) }
            } else {
                exact.removeAll { $0 == bundleID }
                // A prefix-disabled app (JetBrains family) can only be re-enabled
                // by exception — the prefix itself stays.
                if stringArray(disabledPrefixesKey).contains(where: { bundleID.hasPrefix($0) }),
                   !exceptions.contains(bundleID) {
                    exceptions.append(bundleID)
                }
            }
            UserDefaults.standard.set(exact, forKey: disabledIDsKey)
            UserDefaults.standard.set(exceptions, forKey: enabledIDsKey)
        }
    }

    /// The pure matching core: exceptions override prefix families, never an
    /// exact entry (`setDisabled` keeps an ID out of both lists anyway).
    static func matches(_ id: String, exact: [String], prefixes: [String], exceptions: [String]) -> Bool {
        if exact.contains(id) { return true }
        if exceptions.contains(id) { return false }
        return prefixes.contains { id.hasPrefix($0) }
    }

    private static func stringArray(_ key: String) -> [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }
}
