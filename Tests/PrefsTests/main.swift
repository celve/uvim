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

precondition(normalModeKey(stored: "jk") == .jk)

precondition(NormalModeKey.allCases.map(\.name) == ["⌃[", "Esc", "jk"])
precondition(NormalModeKey.allCases.map(\.nameInAnyMode) == ["⌃[", "Esc", "⌃["], "jk is two motions in Visual mode")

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

func testJKSwitch() {
    let stored = UserDefaults.standard
    for key in [nil, "escape", "controlBracket"] {
        stored.set(key, forKey: Prefs.normalModeKeyKey)
        stored.set(false, forKey: Prefs.jkSwitchKey)
        precondition(Prefs.normalModeKey == (key == "controlBracket" ? .controlBracket : .escape), "the switch was off")
        stored.set(true, forKey: Prefs.jkSwitchKey)
        precondition(Prefs.normalModeKey == .jk, "the switch was on, beside \(key ?? "no key")")
    }
    for key in NormalModeKey.allCases {
        stored.set(true, forKey: Prefs.jkSwitchKey)
        Prefs.normalModeKey = key
        precondition(Prefs.normalModeKey == key, "a choice outranks the old switch")
    }
    stored.removeObject(forKey: Prefs.normalModeKeyKey)
}

func testFirstLaunch() {
    testJKSwitch()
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
