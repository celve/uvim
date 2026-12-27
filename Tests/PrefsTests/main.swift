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
let terminal = "com.apple.Terminal", jetBrains = "com.jetbrains.intellij", figma = "com.figma.Desktop"

func testFirstLaunch() {
    Prefs.registerDefaults()

    precondition(!Prefs.navigationEnabled && !Prefs.navigates(in: "com.apple.Safari"), "navigation is off until the user opts in")
    Prefs.navigationEnabled = true
    precondition(Prefs.navigates(in: "com.apple.Safari") && Prefs.navigates(in: nil))
    for seeded in [terminal, "com.microsoft.VSCode", jetBrains, figma, "com.seriflabs.affinityphoto2"] {
        precondition(!Prefs.navigates(in: seeded), "\(seeded) starts Off")
    }
    precondition(Prefs.policy(for: figma) == .auto, "a canvas is off for navigation alone")

    for seeded in [terminal, jetBrains, figma] { Prefs.setNavigates(true, in: seeded) }
    precondition([terminal, jetBrains, figma].allSatisfy(Prefs.navigates))
    precondition(!Prefs.navigates(in: "com.jetbrains.pycharm") && !Prefs.navigates(in: "com.googlecode.iterm2"), "and only that one")
    precondition(Prefs.policy(for: terminal) == .off && Prefs.policy(for: jetBrains) == .off, "Vim's policy is untouched")
    Prefs.setNavigates(false, in: "com.jetbrains.goland")
    Prefs.setNavigates(true, in: "com.jetbrains.goland")
    Prefs.setNavigates(false, in: "com.jetbrains.goland")
    precondition(!Prefs.navigates(in: "com.jetbrains.goland"))

    Prefs.setPolicy(.auto, for: "com.googlecode.iterm2")
    Prefs.setPolicy(.off, for: "com.apple.Safari")
    precondition(!Prefs.navigates(in: "com.googlecode.iterm2") && Prefs.navigates(in: "com.apple.Safari"), "nor does Vim's move navigation's")
    precondition(Prefs.policy(for: "com.googlecode.iterm2") == .auto && Prefs.policy(for: "com.apple.Safari") == .off)

    let space = KeyChord(keyCode: 49, mods: [.command, .shift])
    precondition(Prefs.navigationChord == space, "⌘⇧Space until the user picks another")
    Prefs.navigationChord = KeyChord(keyCode: 3, mods: [.control, .option])
    precondition(Prefs.navigationChord == KeyChord(keyCode: 3, mods: [.control, .option]))
    for typed in [Mods(), .shift] {
        Prefs.navigationChord = KeyChord(keyCode: 3, mods: typed)
        precondition(Prefs.navigationChord == space, "a key that types in a field cannot be the chord")
    }
    UserDefaults.standard.set("⌘⇧Space", forKey: Prefs.navigationChordKey)
    precondition(Prefs.navigationChord == space, "a value no build wrote reads as the default")

    let k = KeyChord(keyCode: 40, mods: [.command, .control])
    precondition(Prefs.navigationStateChord == nil, "the labels' shortcut again, until the user picks one")
    Prefs.navigationStateChord = k
    precondition(Prefs.navigationStateChord == k && Prefs.navigationChord == space)
    Prefs.navigationChord = k
    precondition(Prefs.navigationStateChord == nil, "the same shortcut for both is one pressed twice")
    Prefs.navigationChord = space
    Prefs.navigationStateChord = KeyChord(keyCode: 3, mods: [.option, .shift])
    precondition(Prefs.navigationStateChord == nil, "⌥ types too")
    Prefs.navigationStateChord = nil

    func refusal(_ keyCode: Int, _ mods: Mods, _ character: String, isVims: Bool = false) -> String? {
        KeyChord(keyCode: keyCode, mods: mods).refusal(name: "It", character: character, isVims: isVims)
    }
    for typed: Mods in [[], .shift, .option, [.option, .shift], .fn] {
        precondition(refusal(3, typed, "f") == "It can type in a text field. Hold ⌘ or ⌃ with it.")
    }
    precondition(refusal(15, .control, "r", isVims: true)?.contains("Vim") == true)
    precondition(refusal(8, .command, "c") != nil && refusal(48, .command, "\t") != nil, "every app's own")
    precondition(refusal(8, [.command, .shift], "c") == nil && refusal(40, .command, "k") == nil && refusal(49, [.command, .shift], " ") == nil)
}

func testNextLaunch() {
    Prefs.registerDefaults()
    precondition([terminal, jetBrains, figma].allSatisfy(Prefs.navigates), "a removed seed stays removed at the next launch")
    precondition(!Prefs.navigates(in: "com.jetbrains.goland") && !Prefs.navigates(in: "com.microsoft.VSCode"))
    precondition(Prefs.policy(for: terminal) == .off, "for navigation alone")
}

func run(_ program: URL, _ arguments: [String]) -> Int32 {
    let process = Process()
    process.executableURL = program
    process.arguments = arguments
    try! process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

// Each launch is a process of its own, and a program's name is its defaults domain, so a copy with a name of its own shares none.
switch CommandLine.arguments.dropFirst().first {
case "first": testFirstLaunch()
case "next": testNextLaunch()
default:
    let domain = "uvim-prefs-test-\(getpid())"
    let program = FileManager.default.temporaryDirectory.appending(path: domain)
    try! FileManager.default.copyItem(at: Bundle.main.executableURL!, to: program)
    let passed = run(program, ["first"]) == 0 && run(program, ["next"]) == 0
    try! FileManager.default.removeItem(at: program)
    // The emptied domain stays a file, which cfprefsd writes back after a bare removal while it still holds the domain.
    _ = run(URL(fileURLWithPath: "/usr/bin/defaults"), ["delete", domain])
    try? FileManager.default.removeItem(at: .homeDirectory.appending(path: "Library/Preferences/\(domain).plist"))
    precondition(passed, "a launch failed")
    print("Prefs tests passed")
}
