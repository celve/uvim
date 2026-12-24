import AppKit

// Window <case> <bundle> <url or -> <command> [args...] appends the launch state and pid.
let args = CommandLine.arguments
let name = args[1], bundle = args[2]
let url = args[3] == "-" ? nil : URL(string: args[3])
let space = NSWorkspace.shared
_ = NSApplication.shared

func read(_ e: AXUIElement, _ key: String) -> AnyObject? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(e, key as CFString, &value)
    return value
}

func children(_ e: AXUIElement) -> [AXUIElement] { read(e, "AXChildren") as? [AXUIElement] ?? [] }
func wait(_ seconds: Double) { RunLoop.main.run(until: Date() + seconds) }

func fail(_ reason: String) -> Int32 {
    fputs("\(name): \(reason)\n", stderr)
    return 1
}

func measure() throws -> Int32 {
    let front = space.frontmostApplication
    defer { front?.activate() }
    let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
    let config = NSWorkspace.OpenConfiguration()
    let temporary = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LAB_DIR"]!)
    let chrome = bundle == "com.google.Chrome", editor = name == "code"
    let appURL = editor ? URL(fileURLWithPath: ProcessInfo.processInfo.environment["LAB_CODE"]!) :
        space.urlForApplication(withBundleIdentifier: bundle)
    guard let appURL else { throw CocoaError(.fileNoSuchFile) }
    let fresh = chrome || editor || existing == nil
    let safari = bundle == "com.apple.Safari", finder = name == "finder"
    let newWindow = !fresh && (finder || safari)
    var before = [AXUIElement]()
    var owned: AXUIElement?
    defer {
        if let owned, let close = read(owned, "AXCloseButton") {
            AXUIElementPerformAction(close as! AXUIElement, "AXPress" as CFString)
            wait(0.6)
        }
    }
    if newWindow, let existing {
        let app = AXUIElementCreateApplication(existing.processIdentifier)
        guard let windows = read(app, "AXWindows") as? [AXUIElement] else { return fail("Cannot read open windows") }
        before = windows
        if safari {
            existing.activate()
            wait(0.5)
            guard let bar = read(app, "AXMenuBar"),
                  let item = children(bar as! AXUIElement).flatMap(children).flatMap(children).first(where: {
                      read($0, "AXMenuItemCmdChar") as? String == "N" && read($0, "AXMenuItemCmdModifiers") as? Int == 0
                  }) else { throw CocoaError(.featureUnsupported) }
            AXUIElementPerformAction(item, "AXPress" as CFString)
            wait(1)
            let windows = read(app, "AXWindows") as? [AXUIElement] ?? []
            let added = windows.filter { !before.contains($0) }
            guard added.count == 1 else { return fail("Could not identify the new Safari window") }
            owned = added[0]
            guard windows.first == owned else { return fail("New Safari window is not in front") }
        }
    }
    if chrome {
        config.createsNewApplicationInstance = true
        config.arguments = ["--user-data-dir=\(temporary.path)/\(name)", "--no-first-run", "--no-default-browser-check",
                            "--use-mock-keychain", "--disable-search-engine-choice-screen", "--window-position=20,45",
                            "--window-size=800,700", url!.absoluteString]
    } else if editor {
        config.createsNewApplicationInstance = true
        config.environment = ["VSCODE_PORTABLE": temporary.appendingPathComponent("portable").path]
        config.arguments = ["--skip-welcome", "--skip-release-notes", "--use-mock-keychain", temporary.appendingPathComponent("a.txt").path]
    }
    var launched: NSRunningApplication?
    var finished = false
    func opened(_ app: NSRunningApplication?, _ error: Error?) { launched = app; finished = true }
    if let url, !chrome && (fresh || newWindow) {
        space.open([url], withApplicationAt: appURL, configuration: config, completionHandler: opened)
    } else if fresh {
        space.openApplication(at: appURL, configuration: config, completionHandler: opened)
    } else { existing?.activate(); launched = existing; finished = true }
    while !finished { wait(0.1) }
    guard let running = launched, !fresh || running != existing else { return fail("Could not obtain the requested app instance") }
    let pid = running.processIdentifier, app = AXUIElementCreateApplication(pid)
    defer { if fresh { running.terminate(); wait(1) } }
    wait(fresh || safari ? 6 : 1)
    running.activate()
    wait(0.5)
    guard running.isActive else { return fail("App did not activate") }
    var restore: (() -> Void)?
    defer { restore?(); wait(0.5) }
    if bundle.hasPrefix("com.apple.") && (newWindow || fresh) {
        guard let focused = read(app, "AXFocusedWindow") else { return fail("No focused window") }
        let w = focused as! AXUIElement
        if newWindow {
            guard !before.contains(w), owned == nil || owned == w else { return fail("Focus is outside the new window") }
            owned = w
        }
        guard let size = read(w, "AXSize"), let position = read(w, "AXPosition") else { return fail("Cannot read window geometry") }
        restore = {
            AXUIElementSetAttributeValue(w, "AXSize" as CFString, size)
            AXUIElementSetAttributeValue(w, "AXPosition" as CFString, position)
        }
        struct Recording: Decodable {
            struct Window: Decodable { let frame: CGRect }
            let windows: [Window]
        }
        let file = URL(fileURLWithPath: "Tests/ClickablesTests/Corpus/\(name).json")
        let tree = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: file))
        guard let frame = tree.windows.last?.frame else { return fail("Recording has no window bounds") }
        var p = frame.origin, s = frame.size
        // Safari can discard a resize followed immediately by a move.
        AXUIElementSetAttributeValue(w, "AXPosition" as CFString, AXValueCreate(.cgPoint, &p)!)
        wait(0.3)
        AXUIElementSetAttributeValue(w, "AXSize" as CFString, AXValueCreate(.cgSize, &s)!)
        wait(0.7)
    }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: args[4])
    task.arguments = Array(args.dropFirst(5)) + [name, fresh ? "cold" : newWindow ? "new" : "existing", String(pid)]
    try task.run()
    task.waitUntilExit()
    return task.terminationStatus
}

do { exit(try measure()) } catch { fputs("Could not measure \(name): \(error)\n", stderr); exit(1) }
