/// One scan's budget, independent of AX.until on the main thread.
public struct AXReader: Sendable {
    public let deadline: ContinuousClock.Instant
    let messagingTimeout: Float

    public init(deadline: ContinuousClock.Instant, messagingTimeout: Float) {
        self.deadline = deadline
        self.messagingTimeout = messagingTimeout
    }

    public var pastDeadline: Bool { ContinuousClock.now >= deadline }
}
