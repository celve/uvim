import AppKit
import CoreGraphics

/// The one keyboard tap: every handler, or the one with the grab, sees every key on the main run loop and must return at once. Any `.take`
/// keeps the key from the app, and a `.hold` does until it is settled, for one key at a time.
@MainActor
public final class InputHub {
    public static let shared = InputHub()

    public typealias Priority = KeyHandlers.Priority
    public typealias Token = KeyHandlers.Token
    public typealias GrabLoss = KeyHandlers.GrabLoss

    /// Called in the tap's callback for each key an app gets, which may move the focus, and after keys the tap missed.
    public var onPass: (() -> Void)?

    private let handlers = KeyHandlers()
    private var grabWatch: Timer?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var refused = false
    private var inHand: (event: CGEvent, proxy: CGEventTapProxy)?

    private var held: CGEvent?
    private var holdTimer: Timer?
    /// On only while a key is held, as a press may move the caret or take the focus.
    private lazy var pressHold = PressHold { [weak self] _ in self?.handlers.giveBackHeld() }

    private init() { handlers.keeper = self }

    public var tapStanding: TapStanding { tap != nil ? .installed : refused ? .refused : .waiting }

    /// Registers a keystroke handler, and creates the shared tap if Accessibility is granted; the type doc has the contract.
    /// `onGiveBack` runs once for each key it held that the app got after all, before any later key.
    @discardableResult
    public func register(
        _ priority: Priority, onGiveBack: ((HeldKey) -> Void)? = nil, _ handler: @escaping (KeyEvent) -> KeyVerdict
    ) -> Token {
        let token = handlers.register(priority, onGiveBack: onGiveBack, handler)
        installTap()
        return token
    }

    /// Remove a previously registered handler. Tears the tap down when the
    /// last one leaves.
    public func unregister(_ token: Token) {
        handlers.unregister(token)
        if handlers.isEmpty { teardownTap() }
    }

    // MARK: - Holding a key back

    /// The key `token`'s handler holds, nil for none.
    public func held(by token: Token) -> HeldKey? { handlers.held(by: token) }

    /// Gives the held key back to its app, then calls `onGiveBack`; does nothing where none is held.
    public func giveBack(_ token: Token, _ route: GiveBack = .inOrder) { handlers.giveBack(token, route) }

    /// The held key is uvim's after all: no app gets it.
    public func drop(_ token: Token) { handlers.drop(token) }

    // MARK: - The exclusive grab

    /// From the next key on, only `token`'s handler sees keys, and an app only those it passes.
    /// False without a tap, under secure input or while another handler holds it; `onLoss` reports an end the holder did not ask for.
    public func grab(_ token: Token, onLoss: @escaping (GrabLoss) -> Void) -> Bool {
        guard tap != nil, handlers.grab(token, in: Self.surroundings(), onLoss: onLoss) else { return false }
        if grabWatch == nil { watchGrab() }
        return true
    }

    public func release(_ token: Token) { handlers.release(token) }

    /// Secure input stops the keys and is announced nowhere, so only a timer sees it come and go.
    private func watchGrab() {
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in
                guard let self else { return }
                self.handlers.recheck(Self.surroundings())
                guard !self.handlers.isGrabbed else { return }
                self.grabWatch?.invalidate()
                self.grabWatch = nil
            }
        }
        grabWatch = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func surroundings() -> KeyHandlers.Surroundings {
        KeyHandlers.Surroundings(
            app: NSWorkspace.shared.frontmostApplication?.processIdentifier, secureInput: SecureInput.isActive
        )
    }

    // MARK: - tap lifecycle (one tap, one run-loop source, one re-enable, one attempt)

    /// Creates the tap once a handler wants it and Accessibility is granted, which may be after launch: the app polls this.
    @discardableResult
    public func installTap() -> TapStanding {
        guard tapStanding.attempts(wanted: !handlers.isEmpty, trusted: AX.ensureTrusted(prompt: false)) else {
            return tapStanding
        }
        // keyDown only: vim consumes key-downs. flagsChanged and keyUp are
        // deliberately not observed — uvim has no consumer for either.
        let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: inputHubCallback, userInfo: selfPtr) else {
            Log.system.error("tapCreate refused with Accessibility granted")
            refused = true
            return .refused
        }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return .installed
    }

    private func teardownTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil; source = nil
    }

    /// Keys went by unseen while the tap was off, so what a grab's holder has read of them is incomplete.
    fileprivate func reenable() {
        onPass?()
        handlers.lose(.tapReset)
        handlers.giveBackHeld()
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Builds the `KeyEvent` once for every handler.
    fileprivate func dispatch(_ type: CGEventType, _ event: CGEvent, _ proxy: CGEventTapProxy) -> Bool {
        guard let keyEvent = KeyEvent(cgType: type, cgEvent: event) else { return false }
        inHand = (event, proxy)
        defer { inHand = nil }
        let consume = handlers.dispatch(keyEvent, in: Self.surroundings)
        if !consume { onPass?() }
        return consume
    }
}

extension InputHub: KeyKeeper {
    var keyboardOwner: pid_t? { AX.keyboardOwner() }

    func keep(_ key: HeldKey) -> Bool {
        guard let event = inHand?.event.copy() else { return false }
        held = event
        // From now, as the next key reaches the tap as late after its press as this one did.
        let timer = Timer(timeInterval: Double(key.until - min(key.key.time, key.until)) / 1e9, repeats: false) { _ in
            MainActor.assumeIsolated { [weak self] in self?.handlers.giveBackHeld() }
        }
        holdTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        pressHold.isOn = true
        return true
    }

    func settle(_ key: HeldKey, _ route: GiveBack?) {
        holdTimer?.invalidate()
        pressHold.isOn = false
        defer { held = nil }
        guard let held, let route else { return }
        let code = CGKeyCode(key.key.keyCode)
        let isDown = [CGEventSourceStateID.hidSystemState, .combinedSessionState].contains { CGEventSource.keyState($0, key: code) }
        for event in HeldKey.events(held, isDown: isDown) {
            // A post at the session stage can land behind a key typed after it, so without the key in hand it goes past every tap.
            if route == .inOrder, let inHand { event.tapPostEvent(inHand.proxy) } else { Synth.post(event, to: key.pid) }
        }
    }
}

/// Top-level C callback (no captures). Runs on the main run loop (the source
/// is added to the main run loop), so `MainActor.assumeIsolated` is valid.
private func inputHubCallback(proxy: CGEventTapProxy, type: CGEventType,
                              event: CGEvent, userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let userInfo {
            let hub = Unmanaged<InputHub>.fromOpaque(userInfo).takeUnretainedValue()
            MainActor.assumeIsolated { hub.reenable() }
        }
        return Unmanaged.passUnretained(event)
    }
    // Bypass tagged synthesized events. uvim's own no longer traverse this
    // tap (Synth posts below the session stage — the settle-deadlock
    // lesson), but Vibe's do, and the shared magic is a cross-app ABI:
    // otherwise Normal mode would consume a dictation transcript as
    // commands.
    if SynthTag.isSelf(event) { return Unmanaged.passUnretained(event) }
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let hub = Unmanaged<InputHub>.fromOpaque(userInfo).takeUnretainedValue()
    let consume = MainActor.assumeIsolated { hub.dispatch(type, event, proxy) }
    return consume ? nil : Unmanaged.passUnretained(event)
}
