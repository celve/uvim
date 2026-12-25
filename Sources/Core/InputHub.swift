import AppKit
import CoreGraphics

/// The one keyboard tap: every handler, or the one holding the grab, sees every key on the main run loop, must return at once, and any `true` consumes it.
@MainActor
public final class InputHub {
    public static let shared = InputHub()

    public typealias Priority = KeyHandlers.Priority
    public typealias Token = KeyHandlers.Token
    public typealias GrabLoss = KeyHandlers.GrabLoss

    /// When a key last went on to an app, which may have moved the focus.
    public private(set) var lastPassedAt: CFAbsoluteTime = 0

    private let handlers = KeyHandlers()
    private var grabWatch: Timer?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var refused = false

    private init() {}

    public var tapStanding: TapStanding { tap != nil ? .installed : refused ? .refused : .waiting }

    /// Registers a keystroke handler, and creates the shared tap if Accessibility is granted; the type doc has the contract.
    @discardableResult
    public func register(_ priority: Priority, _ handler: @escaping (KeyEvent) -> Bool) -> Token {
        let token = handlers.register(priority, handler)
        installTap()
        return token
    }

    /// Remove a previously registered handler. Tears the tap down when the
    /// last one leaves.
    public func unregister(_ token: Token) {
        handlers.unregister(token)
        if handlers.isEmpty { teardownTap() }
    }

    // MARK: - The exclusive grab

    /// From the next key on, only `token`'s handler sees keys, and an app only those it returns `false` for.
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
        lastPassedAt = CFAbsoluteTimeGetCurrent()
        handlers.lose(.tapReset)
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Builds the `KeyEvent` once for every handler.
    fileprivate func dispatch(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard let keyEvent = KeyEvent(cgType: type, cgEvent: event) else { return false }
        let consume = handlers.dispatch(keyEvent, in: Self.surroundings)
        if !consume { lastPassedAt = CFAbsoluteTimeGetCurrent() }
        return consume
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
    let consume = MainActor.assumeIsolated { hub.dispatch(type, event) }
    return consume ? nil : Unmanaged.passUnretained(event)
}
