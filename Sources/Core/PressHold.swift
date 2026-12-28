import CoreGraphics
import Foundation

/// While `isOn`, holds each mouse press until `work` has run on the main thread, `limit` at most, and then lets it through. Its tap
/// has a thread of its own, so neither an app that does not answer nor a main thread at work holds a press longer.
@MainActor
public final class PressHold {
    /// Seconds, which `work` gets as the time to be done by.
    nonisolated static let limit = 0.09

    private let work: (Date) -> Void
    private var tap: CFMachPort?

    public init(work: @escaping (Date) -> Void) { self.work = work }

    public var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            if isOn, tap == nil { install() }
            if let tap { CGEvent.tapEnable(tap: tap, enable: isOn) }
        }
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
        // `isOn` turning it off is told the same way.
        if isOn, let tap { CGEvent.tapEnable(tap: tap, enable: true) }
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
