import CoreGraphics

/// A key-down uvim keeps from the app of `pid`, to give back as it came.
public struct HeldKey {
    let down: CGEvent
    public let pid: pid_t

    /// A key let go meanwhile needs a key-up after it, as the app got the real one before.
    func events(isDown: Bool) -> [CGEvent] {
        guard !isDown, let up = down.copy() else { return [down] }
        up.type = .keyUp
        return [down, up]
    }

    var isDown: Bool {
        let key = CGKeyCode(down.getIntegerValueField(.keyboardEventKeycode))
        return [CGEventSourceStateID.hidSystemState, .combinedSessionState].contains { CGEventSource.keyState($0, key: key) }
    }

    /// Past every tap, since a post at the session stage can land behind a key typed after it (LIN-4743).
    public func post() {
        for event in events(isDown: isDown) { Synth.post(event, to: pid) }
    }
}
