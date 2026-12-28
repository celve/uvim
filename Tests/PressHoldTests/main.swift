import Foundation

/// Runs `check` off the main thread, as the tap does, while the main thread serves its queue.
func offMain(_ check: @escaping () -> Void) {
    var isDone = false
    Thread.detachNewThread {
        check()
        DispatchQueue.main.async { isDone = true }
    }
    while !isDone { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
}

offMain {
    var ran = false
    PressHold.wait(until: Date().addingTimeInterval(60)) {
        precondition(Thread.isMainThread)
        ran = true
    }
    precondition(ran, "a press goes on once the cursor is cleared")
}

/// Whether the press goes on while the main thread is still at `work`, which lasts until then.
func goesOn(_ work: (DispatchSemaphore) -> Void) {
    let isGone = DispatchSemaphore(value: 0)
    work(isGone)
    isGone.signal()
}

offMain {
    var ran = false
    goesOn { isGone in
        DispatchQueue.main.async { precondition(isGone.wait(timeout: .now() + 5) == .success, "a command under way holds the press") }
        PressHold.wait(until: Date().addingTimeInterval(0.02)) { ran = true }
    }
    DispatchQueue.main.sync {}
    precondition(!ran, "nothing is written once the press has gone on")
}

offMain {
    goesOn { isGone in
        PressHold.wait(until: Date().addingTimeInterval(0.02)) {
            precondition(isGone.wait(timeout: .now() + 5) == .success, "a page that does not answer holds the press")
        }
    }
}

// A command that takes the cursor off and draws it again leaves the tap alone.
MainActor.assumeIsolated {
    var switches: [Bool] = []
    let hold = PressHold(onSwitch: { switches.append($0) }) { _ in }
    for states in [[true], [false, true], [false, true, false]] {
        for state in states { hold.isOn = state }
        offMain {}
    }
    precondition(switches == [true, false], "\(switches)")
}

precondition(PressHold.limit < 0.1)
print("Press hold tests passed")
