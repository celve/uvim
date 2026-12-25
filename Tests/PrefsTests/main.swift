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

UserDefaults.standard.setVolatileDomain([:], forName: UserDefaults.argumentDomain)
let domain = ProcessInfo.processInfo.processName
UserDefaults.standard.removePersistentDomain(forName: domain)
Prefs.registerDefaults()

let terminal = "com.apple.Terminal", jetBrains = "com.jetbrains.intellij", figma = "com.figma.Desktop"
precondition(!Prefs.navigationEnabled && !Prefs.navigates(in: "com.apple.Safari"), "navigation is off until the user opts in")
Prefs.navigationEnabled = true
precondition(Prefs.navigates(in: "com.apple.Safari") && Prefs.navigates(in: nil))
for seeded in [terminal, "com.microsoft.VSCode", jetBrains, figma, "com.seriflabs.affinityphoto2"] {
    precondition(!Prefs.navigates(in: seeded), "\(seeded) starts Off")
}
precondition(Prefs.policy(for: figma) == .auto, "a canvas is off for navigation alone")

for seeded in [terminal, jetBrains, figma] { Prefs.setNavigates(true, in: seeded) }
Prefs.registerDefaults()
precondition([terminal, jetBrains, figma].allSatisfy(Prefs.navigates), "a removed seed stays removed at the next launch")
precondition(!Prefs.navigates(in: "com.jetbrains.pycharm") && !Prefs.navigates(in: "com.googlecode.iterm2"), "and only that one")
precondition(Prefs.policy(for: terminal) == .off && Prefs.policy(for: jetBrains) == .off, "Vim's policy is untouched")
Prefs.setNavigates(false, in: jetBrains)
precondition(!Prefs.navigates(in: jetBrains))

Prefs.setPolicy(.auto, for: "com.googlecode.iterm2")
Prefs.setPolicy(.off, for: "com.apple.Safari")
precondition(!Prefs.navigates(in: "com.googlecode.iterm2") && Prefs.navigates(in: "com.apple.Safari"), "nor does Vim's move navigation's")
precondition(Prefs.policy(for: "com.googlecode.iterm2") == .auto && Prefs.policy(for: "com.apple.Safari") == .off)

let space = KeyChord(keyCode: 49, mods: [.command, .shift])
precondition(Prefs.navigationChord == space, "⌘⇧Space until the user picks another")
Prefs.navigationChord = KeyChord(keyCode: 3, mods: [.control, .option])
precondition(Prefs.navigationChord == KeyChord(keyCode: 3, mods: [.control, .option]))
UserDefaults.standard.set("⌘⇧Space", forKey: Prefs.navigationChordKey)
precondition(Prefs.navigationChord == space, "a value no build wrote reads as the default")

UserDefaults.standard.removePersistentDomain(forName: domain)
// The emptied domain stays a file, which cfprefsd writes back after a bare removal while it still holds the domain.
let delete = Process()
delete.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
delete.arguments = ["delete", domain]
delete.standardError = FileHandle.nullDevice
try! delete.run()
delete.waitUntilExit()
try? FileManager.default.removeItem(at: .homeDirectory.appending(path: "Library/Preferences/\(domain).plist"))
print("Prefs tests passed")
