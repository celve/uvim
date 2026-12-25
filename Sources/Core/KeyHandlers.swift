import Foundation

/// `InputHub`'s handlers in order and the grab one of them may hold, apart from the tap so tests need no grant.
@MainActor
public final class KeyHandlers {
    /// Higher priority observes (and so its deferred side effects fire) first.
    public enum Priority: Int { case editor = 100, trigger = 50 }

    /// Opaque handle returned by `register`, passed back to `unregister`.
    public struct Token: Hashable { fileprivate let id: UInt64 }

    public enum GrabLoss { case appChanged, secureInput, tapReset }

    /// What a grab depends on besides its holder.
    struct Surroundings {
        var app: pid_t?
        var secureInput = false
    }

    private struct Entry { let token: Token; let priority: Priority; let handler: (KeyEvent) -> Bool }
    private struct Grab { let token: Token; let app: pid_t?; let onLoss: (GrabLoss) -> Void }

    private var entries: [Entry] = []           // kept sorted by priority, descending
    private var nextID: UInt64 = 0
    private var grab: Grab?
    /// The key a holder last took, whose repeats stay taken when it is still down as the grab ends.
    private var takenKey: Int?

    var isEmpty: Bool { entries.isEmpty }
    var isGrabbed: Bool { grab != nil }

    func register(_ priority: Priority, _ handler: @escaping (KeyEvent) -> Bool) -> Token {
        let token = Token(id: nextID); nextID &+= 1
        entries.append(Entry(token: token, priority: priority, handler: handler))
        entries.sort { $0.priority.rawValue > $1.priority.rawValue }
        return token
    }

    func unregister(_ token: Token) {
        entries.removeAll { $0.token == token }
        release(token)
    }

    func grab(_ token: Token, in now: Surroundings, onLoss: @escaping (GrabLoss) -> Void) -> Bool {
        guard !now.secureInput, entries.contains(where: { $0.token == token }), grab == nil || grab?.token == token else {
            return false
        }
        grab = Grab(token: token, app: now.app, onLoss: onLoss)
        return true
    }

    func release(_ token: Token) {
        if grab?.token == token { grab = nil }
    }

    func lose(_ loss: GrabLoss) {
        guard let lost = grab else { return }
        grab = nil
        lost.onLoss(loss)
    }

    func recheck(_ now: Surroundings) {
        guard let grab else { return }
        if now.secureInput { lose(.secureInput) } else if now.app != grab.app { lose(.appChanged) }
    }

    /// Every handler sees the key, or the grab's holder alone; who that is stays settled for the key in hand.
    func dispatch(_ event: KeyEvent, in now: () -> Surroundings) -> Bool {
        if grab != nil { recheck(now()) }
        let holder = grab?.token
        if holder == nil, event.isRepeat, event.keyCode == takenKey { return true }
        var consume = false
        for entry in entries where holder == nil || entry.token == holder {
            if entry.handler(event) { consume = true }   // do NOT short-circuit
        }
        takenKey = holder != nil && consume ? event.keyCode : nil
        return consume
    }
}
