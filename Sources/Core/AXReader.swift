import Darwin

/// One scan's budget, independent of AX.until on the main thread.
public struct AXReader: Sendable {
    let pid: pid_t
    let deadline: ContinuousClock.Instant
    let messagingTimeout: Float

    public init(pid: pid_t, deadline: ContinuousClock.Instant, messagingTimeout: Float) {
        self.pid = pid
        self.deadline = deadline
        self.messagingTimeout = messagingTimeout
    }

    public var pastDeadline: Bool { ContinuousClock.now >= deadline }
}
