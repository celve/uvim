import Foundation

/// `InputHub`'s handlers in order, the grab one of them may have and the key one may hold, apart from the tap so tests need no grant.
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

    private struct Entry {
        let token: Token
        let priority: Priority
        let onGiveBack: ((HeldKey) -> Void)?
        let handler: (KeyEvent) -> KeyVerdict
    }
    private struct Grab { let token: Token; let app: pid_t?; let onLoss: (GrabLoss) -> Void }

    private var entries: [Entry] = []           // kept sorted by priority, descending
    private var nextID: UInt64 = 0
    private var grab: Grab?
    /// The key a holder last took, whose repeats stay taken when it is still down as the grab ends.
    private var takenKey: Int?
    private var hold: (key: HeldKey, holder: Entry)?
    private var isInHand = false
    weak var keeper: KeyKeeper?

    var isEmpty: Bool { entries.isEmpty }
    var isGrabbed: Bool { grab != nil }

    func register(
        _ priority: Priority, onGiveBack: ((HeldKey) -> Void)? = nil, _ handler: @escaping (KeyEvent) -> KeyVerdict
    ) -> Token {
        let token = Token(id: nextID); nextID &+= 1
        entries.append(Entry(token: token, priority: priority, onGiveBack: onGiveBack, handler: handler))
        entries.sort { $0.priority.rawValue > $1.priority.rawValue }
        return token
    }

    func unregister(_ token: Token) {
        giveBack(token, .direct)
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
        isInHand = true
        defer { isInHand = false }
        var isTaken = false
        var held: (key: HeldKey, holder: Entry)?
        for entry in entries where holder == nil || entry.token == holder {   // do NOT short-circuit
            switch entry.handler(event) {
            case .pass: break
            case .take: isTaken = true
            case .hold(let pid, let until): held = held ?? (HeldKey(key: event, pid: pid, until: until), entry)
            }
        }
        if let hold { giveBack(hold.holder.token) }
        takenKey = holder != nil && isTaken ? event.keyCode : nil
        guard !isTaken, let held, entries.contains(where: { $0.token == held.holder.token }), let keeper,
              keeper.keep(held.key, for: held.key.until - min(held.key.until, keeper.uptime)) else { return isTaken }
        hold = held
        return true
    }

    // MARK: - The held key

    func held(by token: Token) -> HeldKey? { hold?.holder.token == token ? hold?.key : nil }

    func giveBack(_ token: Token, _ route: GiveBack = .inOrder) {
        guard let hold, hold.holder.token == token else { return }
        self.hold = nil
        // At the tap it would reach whichever app has the keyboard by now.
        let isInOrder = route == .inOrder && isInHand && keeper?.keyboardOwner == hold.key.pid
        keeper?.settle(hold.key, isInOrder ? .inOrder : .direct)
        hold.holder.onGiveBack?(hold.key)
    }

    func drop(_ token: Token) {
        guard let hold, hold.holder.token == token else { return }
        self.hold = nil
        keeper?.settle(hold.key, nil)
    }

    /// For what no key brings: the time is up, a mouse button goes down, or the tap was off.
    func giveBackHeld() {
        if let hold { giveBack(hold.holder.token, .direct) }
    }
}
