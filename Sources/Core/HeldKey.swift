import CoreGraphics

/// What a handler says of the key in hand.
public enum KeyVerdict: Equatable, Sendable {
    /// The app gets it.
    case pass
    /// uvim keeps it.
    case take
    /// Undecided: kept from the app of `pid` until its holder settles it, the next key comes, or `until` passes on `KeyEvent.time`'s clock.
    case hold(for: pid_t, until: UInt64)
}

/// A key the hub keeps from an app, to give back as it came.
public struct HeldKey {
    public let key: KeyEvent
    public let pid: pid_t
    public let until: UInt64

    /// A key let go meanwhile needs a key-up after it, as the app got the real one before.
    static func events(_ down: CGEvent, isDown: Bool) -> [CGEvent] {
        guard !isDown, let up = down.copy() else { return [down] }
        up.type = .keyUp
        return [down, up]
    }
}

/// How a held key goes back to its app.
public enum GiveBack: Sendable {
    /// Before the key in hand and through the other taps, while the app of `pid` still has the keyboard; else as `direct`.
    case inOrder
    /// Straight to `pid` past every tap, at once: for a holder that reads the field next, inside the same callback.
    case direct
}

/// The system's side of a hold, which a test stands in for.
@MainActor
protocol KeyKeeper: AnyObject {
    /// Read at each call, nil where nobody can tell.
    var keyboardOwner: pid_t? { get }
    /// The clock of `KeyEvent.time`.
    var uptime: UInt64 { get }
    /// Keeps the event in hand, to call `giveBackHeld` after `wait` nanoseconds or when a mouse button goes down; false where it cannot.
    func keep(_ key: HeldKey, for wait: UInt64) -> Bool
    /// Stops keeping it, and posts it unless `route` is nil.
    func settle(_ key: HeldKey, _ route: GiveBack?)
}
