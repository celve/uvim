import CoreGraphics
import Foundation

/// While `isOn`, holds each mouse press until `work` has run on the main thread, `limit` at most, and then lets it through. Its tap
/// has a thread of its own, so neither an app that does not answer nor a main thread at work holds a press longer.
@MainActor
public final class PressHold {
    /// Seconds, which `work` gets as the time to be done by.
    nonisolated static let limit = 0.09

    /// Switching the tap can take some 7 ms, which the next key would wait for on the main thread.
    private static let switching = DispatchQueue(label: "PressHold", qos: .userInteractive)

    private let work: (Date) -> Void
    private let onSwitch: ((Bool) -> Void)?
    private var tap: CFMachPort?
    private var listens = false

    /// `onSwitch` stands in for the tap in a test.
    public init(onSwitch: ((Bool) -> Void)? = nil, work: @escaping (Date) -> Void) { (self.onSwitch, self.work) = (onSwitch, work) }

    /// Followed once the main thread is done with what it is at, so a command that takes the cursor off and draws it again switches
    /// nothing, and a press during it waits.
    public var isOn = false {
        didSet { if isOn != oldValue { DispatchQueue.main.async { MainActor.assumeIsolated { self.follow() } } } }
    }

    private func follow() {
        guard isOn != listens else { return }
        listens = isOn
        if let onSwitch { return onSwitch(isOn) }
        if tap == nil { install() }
        guard let tap else { return }
        nonisolated(unsafe) let port = tap
        Self.switching.async { [isOn] in CGEvent.tapEnable(tap: port, enable: isOn) }
    }

    private func install() {
        let presses: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: presses.reduce(0) { $0 | 1 << $1.rawValue },
            callback: { _, type, event, hold in
                let hold = Unmanaged<PressHold>.fromOpaque(hold!).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if type == .tapDisabledByTimeout { Log.system.error("the system turned the tap for mouse presses off") }
                    DispatchQueue.main.async { MainActor.assumeIsolated { hold.reenable() } }
                } else if !SynthTag.isSelf(event) {
                    let due = Date().addingTimeInterval(PressHold.limit)
                    PressHold.wait(until: due) { MainActor.assumeIsolated { hold.work(due) } }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passRetained(self).toOpaque()
        )
        guard let tap else { return Log.system.error("no tap for mouse presses") }
        nonisolated(unsafe) let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CFRunLoopRun()
        }
        // macOS ends the timed waits of a less urgent thread late.
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private func reenable() {
        // `follow` turning it off is told the same way.
        if listens, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Off the main thread: returns once `body` has run on it, or at `due`, after which it does not start any more.
    nonisolated static func wait(until due: Date, _ body: @escaping () -> Void) {
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            if Date() < due { body() }
            done.signal()
        }
        _ = done.wait(timeout: .now() + max(0, due.timeIntervalSinceNow))
    }
}
