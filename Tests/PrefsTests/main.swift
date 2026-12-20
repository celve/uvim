import Foundation

// The argument domain stands in for a stored choice, so no defaults are written.

func normalModeKey(stored value: String?) -> NormalModeKey {
    UserDefaults.standard.setVolatileDomain(
        value.map { [Prefs.normalModeKeyKey: $0] } ?? [:], forName: UserDefaults.argumentDomain
    )
    return Prefs.normalModeKey
}

precondition(normalModeKey(stored: nil) == .escape, "Esc until the user chooses")
precondition(normalModeKey(stored: "controlBracket") == .controlBracket, "a stored ⌃[ outlives the default")
precondition(normalModeKey(stored: "escape") == .escape)
precondition(normalModeKey(stored: "meta") == .escape, "a value no build wrote reads as the default")

func updateChannels(stored value: Bool?) -> Set<String> {
    UserDefaults.standard.setVolatileDomain(
        value.map { [Prefs.receivesBetaUpdatesKey: $0] } ?? [:], forName: UserDefaults.argumentDomain
    )
    return Prefs.updateChannels
}

precondition(updateChannels(stored: nil) == [], "stable until the user opts in")
precondition(updateChannels(stored: true) == ["beta"])
precondition(updateChannels(stored: false) == [])

func firstCommandDone(stored value: Bool?) -> Bool {
    UserDefaults.standard.setVolatileDomain(
        value.map { [Prefs.firstCommandDoneKey: $0] } ?? [:], forName: UserDefaults.argumentDomain
    )
    return Prefs.firstCommandDone
}

precondition(!firstCommandDone(stored: nil), "Get Started's last step waits until uvim first sees Normal mode")
precondition(firstCommandDone(stored: true))

print("Prefs tests passed")
