import AppKit
import Clickables
import Core

@main
struct ScanCommand {
    static func fail(_ message: String) -> Never {
        fputs("\(message)\n", stderr)
        exit(1)
    }

    @MainActor static func main() async {
        _ = NSApplication.shared
        var args = CommandLine.arguments.dropFirst()
        let record = args.first == "record", lab = args.first == "lab"
        if record || lab { args = args.dropFirst() }
        let usage = "uvim-scan [record] --app <bundle id> [--out <fixture.json>]"
        guard args.count == (record ? 4 : 2) else { fail(usage) }
        let option = args.removeFirst(), value = args.removeFirst()
        let pid: pid_t
        if option == "--pid", let number = pid_t(value), number > 0 {
            pid = number
        } else if option == "--app" {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: value).first(where: \.isActive)
                    ?? NSRunningApplication.runningApplications(withBundleIdentifier: value).first else { fail("App is not running") }
            pid = app.processIdentifier
        } else { fail(usage) }
        if record && args.first != "--out" { fail(usage) }
        guard AXIsProcessTrusted() else { fail("Accessibility permission required") }
        if record {
            do {
                let fixture = try Fixture.record(pid: pid)
                let encoder = JSONEncoder()
                encoder.outputFormatting = .sortedKeys
                try encoder.encode(fixture).write(to: URL(fileURLWithPath: args.last!), options: .atomic)
            } catch { fail("Recording failed: \(error)") }
            return
        }
        let scanner = ClickableScanner()
        _ = AX.attributes([kAXRoleAttribute], of: AXUIElementCreateApplication(getpid()))
        func run(_ phase: String) async -> Bool {
            guard let scan = await scanner.scan(pid: pid) else { fail("No focused window") }
            print(phase, scan.trace, "lacksPage=\(scan.stats.lacksPage) width=\(scan.window.width) height=\(scan.window.height)")
            for item in scan.clickables {
                let point = item.hitPoint
                print(item.kind, point.x - scan.window.minX, point.y - scan.window.minY, item.frame)
            }
            return scan.stats.lacksPage || scan.stats.stop == .budget
        }
        var retry = await run("first")
        if lab {
            for _ in 0..<5 {
                if !retry { break }
                retry = await run("retry")
            }
            try? await Task.sleep(for: .milliseconds(2500))
            for _ in 0..<20 { _ = await run("warm") }
        }
    }
}
