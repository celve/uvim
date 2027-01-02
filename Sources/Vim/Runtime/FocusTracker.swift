import AppKit
import ApplicationServices
import Core

/// "Which field does vim own right now?" as event-driven cached state — the
/// answer the tap callback reads for free, instead of re-deriving it with
/// synchronous AX round trips on every keystroke system-wide.
///
/// Rebinds are pushed, not pulled: app activation (NSWorkspace), the focused
/// app's own AX notifications, a global mouse monitor (clicks are how focus
/// moves in apps that emit no AX events), and two bounded pull escapes — a
/// rate-limited negative cache for non-activating overlays (Raycast /
/// Spotlight never announce themselves), and `reverify()` on Esc, the one
/// keystroke where a stale verdict has teeth.
///
/// The per-app disable list gates here, at binding time: a disabled app gets
/// no observer and no binding, so its every keystroke passes with zero work,
/// unless navigation is on there and needs to know what has focus.
@MainActor
public final class FocusTracker {
    public struct Binding {
        public let element: AXUIElement
        public let pid: pid_t
        public let capabilities: CapabilityProfile
        /// Accessory-app focus (Raycast/Spotlight): frontmost stays the
        /// regular app, so the per-key pid staleness guard must not apply.
        public let isOverlay: Bool
        /// App-level binding for an AX-silent app (policy `.forced`): the
        /// element is a stand-in app element, capabilities are empty (lane C
        /// only), and identity is `(pid, windowID)` — never the element.
        public let isForced: Bool
        public let windowID: CGWindowID

        /// The window containing `element`, resolved once at publish time.
        /// Distinct from `windowID`, which carries *forced* identity: this
        /// answers "same document?" for real bindings, where a block editor
        /// hands out one element per block but one window per page. nil when
        /// AX would not say — the transition then fails closed to a new
        /// session.
        public let window: AXUIElement?

        /// The outermost editable field around `element` where the page names
        /// another one: a block editor's page, which every block of it names
        /// (LIN-1855).
        public let enclosing: AXUIElement?

        /// What capability config is keyed by — the text engine behind the
        /// field, not the app hosting it. Resolved once at publish time and
        /// frozen; recomputing it mid-session would let the key drift out from
        /// under the answers already resolved against it.
        public let surface: Surface

        /// Editor facts the bound surface gives, which the field's classes alone cannot.
        var facts: EditorFacts {
            EditorFacts.isSlackComposer(editor: surface.editor, origin: surface.origin) ? .slackComposer : []
        }

        /// An app update reopens every trial, an engine update the read model.
        public let versions: Versions

        /// Provenance behind `capabilities`, for the menu's rows; nil for forced bindings, which resolve nothing.
        public let capabilityReport: CapabilityReport?

        /// Nil for forced bindings, which learn nothing.
        public let beliefs: ResolvedBeliefs?
    }

    /// Fired on every change, including transitions to nil. The transition
    /// is a property of the *edge*, not of either binding — it tells the
    /// controller how much of the session survives.
    public var onRebind: ((Binding?, FocusTransition) -> Void)?
    /// Fired on every global mouse-up — forced bindings reset to Insert on
    /// clicks (the caret moved invisibly).
    public var onPointerAction: (() -> Void)?
    /// Fired when the followed app says its focus or focused window changed.
    public var onFocusNotice: (() -> Void)?
    public private(set) var binding: Binding?

    /// Here, not on the controller: the gate events below fire where nothing is published.
    public private(set) var epoch: UInt64 = 0

    /// Whether navigation is on in an app; nil while it is off everywhere, which keeps Vim-Off apps free of observers and reads.
    public var navigates: ((_ bundleID: String?) -> Bool)? {
        didSet {
            InputHub.shared.onPass = navigates == nil ? nil : { [weak self] in self?.focusMayMove() }
            trackingChanged()
            focusMayMove()
        }
    }

    /// What had focus at `kindReadAt` and in which app, where navigation is on and nothing is bound.
    private var unbound: (kind: FocusKind, pid: pid_t)?
    private var kindReadAt: CFAbsoluteTime = 0
    /// The last key an app got, click, app switch or menu.
    private var movedAt: CFAbsoluteTime = 0
    private var kindReadScheduled = false

    private var appObserver: AXObserver?
    private var observedPid: pid_t = 0
    /// Exact (element, notification) pairs successfully registered — torn
    /// down pair-for-pair so retargets never leak run-loop work.
    private var registrations: [(AXUIElement, String)] = []
    private var workspaceTokens: [NSObjectProtocol] = []
    private var mouseMonitor: Any?
    /// Shared stamp: the negative-cache window and the reverify rate limit.
    private var lastResolveAt: CFAbsoluteTime = 0
    private var reverifyScheduled = false
    /// Throttles the keydown path; the pid is load-bearing, as nothing else marks an app change.
    private struct Denial: Equatable {
        let pid: pid_t
        let fresh: Bool
        let textual: Bool
        let secure: Bool
        let enabled: Bool
        let role: String?
    }
    private var lastDenial: Denial?
    private var enabled = true
    private var tracking: Bool { enabled || navigates != nil }
    private var started = false
    private var menuTokens: [NSObjectProtocol] = []
    /// Menus tracking in this process; a host may move its focus while uvim's own status menu is open (Slack, LIN-3754).
    private var menuDepth = 0
    private var heldWhileMenuOpen = false

    /// While uvim's menu is open its keys go to the menu, and focus changes wait until it closes.
    public var menuOpen: Bool { menuDepth > 0 }

    public init() {}

    public func start() {
        guard !started else { return }
        started = true
        workspaceTokens = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification].map { name in
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { note in
                MainActor.assumeIsolated { [weak self] in
                    name == NSWorkspace.didLaunchApplicationNotification ? self?.appLaunched(note) : self?.appActivated(note)
                }
            }
        }
        // Synchronous (no queue), so tracking is known before any AX notification the menu causes is handled.
        menuTokens = [NSMenu.didBeginTrackingNotification, NSMenu.didEndTrackingNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated { [weak self] in
                    self?.menuTracking(began: name == NSMenu.didBeginTrackingNotification)
                }
            }
        }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseUp, .rightMouseUp, .otherMouseUp]
        ) { _ in
            MainActor.assumeIsolated { [weak self] in
                self?.focusMayMove()
                self?.onPointerAction?()
                self?.scheduleReverify()
            }
        }
        resolveAndPublish(revalidateGate: false)
    }

    public func setEnabled(_ enabled: Bool) {
        guard self.enabled != enabled else { return }
        self.enabled = enabled
        trackingChanged()
    }

    private func trackingChanged() {
        if tracking {
            refreshPolicy()
        } else {
            publish(nil)
            teardownObserver()
        }
    }

    /// The per-key lookup: the cache when bound; when unbound, at most one
    /// inline resolve per window — the escape hatch for overlays that took
    /// focus without telling anyone.
    public func bindingForKeydown() -> Binding? {
        if let binding { return binding }
        guard enabled, CFAbsoluteTimeGetCurrent() - lastResolveAt >= 0.15 else { return nil }
        resolveAndPublish(revalidateGate: false, inKeyPath: true)
        return binding
    }

    /// What has focus for the key in hand; unknown or stale reads as editable.
    ///
    /// No accessibility call unless navigation may take the key, and then one lookup at most every 150 ms: focus can move unannounced.
    public func focusKindForKeydown() -> FocusKind {
        guard navigates != nil, !menuOpen else { return .unboundEditable }
        if binding == nil, settledKind == .other, CFAbsoluteTimeGetCurrent() - kindReadAt >= 0.15 {
            resolveAndPublish(revalidateGate: false)
        }
        return binding == nil ? settledKind : .boundField
    }

    private var settledKind: FocusKind {
        let kind = FocusKind.current(
            unbound?.kind, settled: kindReadAt - movedAt,
            inFront: unbound?.pid == NSWorkspace.shared.frontmostApplication?.processIdentifier
        )
        guard kind == .other else { return kind }
        // The monitor hears of a button only on its release, and later than the window server does.
        let sincePress = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        return FocusKind.current(kind, settled: kindReadAt - (CFAbsoluteTimeGetCurrent() - sincePress), inFront: true)
    }

    private func focusMayMove() {
        guard navigates != nil else { return }
        movedAt = CFAbsoluteTimeGetCurrent()
        scheduleKindRead(in: Self.kindReadDelay)
    }

    /// Longer than the gap between typed letters, so steady typing waits it out unread.
    private static let kindReadDelay = 0.25

    /// Reads what has focus once `kindReadDelay` has passed since it last could move, outside the tap's callback.
    private func scheduleKindRead(in delay: Double) {
        guard !kindReadScheduled else { return }
        kindReadScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            MainActor.assumeIsolated { [weak self] in
                guard let self else { return }
                self.kindReadScheduled = false
                let left = self.movedAt + Self.kindReadDelay - CFAbsoluteTimeGetCurrent()
                guard left <= 0 else { return self.scheduleKindRead(in: left) }
                guard self.binding == nil, let front = NSWorkspace.shared.frontmostApplication,
                      self.navigates?(front.bundleIdentifier) == true else { return }
                self.reverify(force: true, inKeyPath: false)
            }
        }
    }

    /// One synchronous re-resolution with a full gate re-check (secure /
    /// enabled flips included). The rate limit absorbs Esc autorepeat.
    public func reverify(force: Bool = false, inKeyPath: Bool = true) {
        guard tracking else { return }
        guard !menuOpen else {
            heldWhileMenuOpen = true
            return
        }
        guard force || CFAbsoluteTimeGetCurrent() - lastResolveAt >= 0.1 else { return }
        resolveAndPublish(revalidateGate: true, inKeyPath: inKeyPath)
    }

    /// Debounced reverify — the mouse monitor's entry: lets focus land after
    /// the click; the app's own AX notification corrects any race.
    public func scheduleReverify() {
        guard tracking, !reverifyScheduled else { return }
        reverifyScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            MainActor.assumeIsolated { [weak self] in
                guard let self else { return }
                self.reverifyScheduled = false
                self.reverify(force: true, inKeyPath: false)
            }
        }
    }

    /// The practice field's entry: neither the click monitor nor app activation reports uvim's own windows.
    public func practiceFieldActed() {
        onPointerAction?()
        scheduleReverify()
    }

    /// The disable list changed: re-evaluate the current binding now.
    public func refreshPolicy() {
        guard tracking else { return }
        lastResolveAt = 0
        resolveAndPublish(revalidateGate: true)
    }

    /// Re-probes and republishes the same element (`.sameElement`), so mode, marks and cursor survive.
    public func reresolveCapabilities() {
        guard enabled, let bound = binding, !bound.isForced else { return }
        let gate = FieldProber.gate(bound.element)
        guard gate.engageable else {
            resolveAndPublish(revalidateGate: true)
            return
        }
        let identity = Self.appIdentity(for: bound.pid)
        // Carry the bound origin: the answer applied here was written at its rung.
        let surface = Surface(
            bundleID: identity.bundleID,
            origin: bound.surface.origin,
            role: gate.role,
            identifier: gate.identifier,
            editor: gate.editor,
            engine: gate.engine
        )
        let resolved = FieldProber.resolve(bound.element, surface: surface, versions: identity.versions)
        publish(Binding(
            element: bound.element,
            pid: bound.pid,
            capabilities: resolved.profile,
            isOverlay: bound.isOverlay,
            isForced: false,
            windowID: bound.windowID,
            // Recomputed, never carried: this method exists to apply a menu
            // override, and toggling `fieldIsSession` off makes the fresh
            // profile scoped while the held window is still nil — carrying it
            // would leave `sameDocument` unreachable until the next full
            // resolve.
            window: Self.documentWindow(of: bound.element, report: resolved.report),
            enclosing: resolved.enclosing,
            surface: surface,
            versions: identity.versions,
            capabilityReport: resolved.report,
            beliefs: resolved.beliefs
        ))
    }

    /// Adopt a freshly-focused element **only** if it is the same document
    /// as `current` — the block-crossing case, where our own motion moved
    /// focus and the AX notification has not landed yet.
    ///
    /// Returns the new binding on success, nil when this is a genuine focus
    /// change the caller must handle as such. Costs one gate plus one
    /// resolve, and only on the rare keystroke that finds the element moved.
    public func retarget(to element: AXUIElement, from current: Binding) -> Binding? {
        // The pid must be proven, not assumed: `candidate` is stamped with
        // `current.pid`, so an element from another app would compare equal
        // to itself and could masquerade as the same document.
        guard enabled, !current.isForced,
              AX.ownerPID(of: element) == current.pid else { return nil }
        let gate = FieldProber.gate(element)
        guard gate.engageable else { return nil }
        let identity = Self.appIdentity(for: current.pid)
        // The origin is INHERITED, not walked. This is the one hot path — it
        // runs on the block-crossing keystroke — and a parent walk per
        // keystroke is exactly what the round-trip budget cannot absorb.
        // Sound because retarget only survives a `.sameDocument` verdict below,
        // which demands the same enclosing field, or the same window in the
        // same app: the page cannot have navigated out from under it. The
        // element half is still recomputed, since that is the thing that just
        // changed.
        let surface = Surface(
            bundleID: identity.bundleID,
            origin: current.surface.origin,
            role: gate.role,
            identifier: gate.identifier,
            editor: gate.editor,
            engine: gate.engine
        )
        let resolved = FieldProber.resolve(element, surface: surface, versions: identity.versions)
        let candidate = Binding(
            element: element,
            pid: current.pid,
            capabilities: resolved.profile,
            isOverlay: current.isOverlay,
            isForced: false,
            windowID: current.windowID,
            window: Self.documentWindow(of: element, report: resolved.report),
            enclosing: resolved.enclosing,
            surface: surface,
            versions: identity.versions,
            capabilityReport: resolved.report,
            beliefs: resolved.beliefs
        )
        guard transition(from: current, to: candidate) == .sameDocument else { return nil }
        publish(candidate)
        return candidate
    }

    // MARK: - The resolve (the moved rebind body)

    /// `inKeyPath` leaves out waking the app and what only navigation reads, so a key costs Vim's lookup what it did.
    private func resolveAndPublish(revalidateGate: Bool, inKeyPath: Bool = false) {
        // A menu choice can ask before `start`, which waits for Accessibility.
        guard started else { return }
        let readsKind = navigates != nil && !inKeyPath
        if readsKind {
            unbound = nil
            kindReadAt = CFAbsoluteTimeGetCurrent()
        }
        guard tracking else {
            publish(nil)
            return
        }
        lastResolveAt = CFAbsoluteTimeGetCurrent()
        // Secure input suspends both paths: defense-in-depth for AX fields,
        // THE password guard for forced bindings (the flag is system-wide,
        // covering fields AX cannot see). ⌃[ reverifies through here, so
        // engage-time coverage is free.
        guard !SecureInput.isActive else {
            if readsKind { unbound = (.secure, 0) }
            publish(nil)
            return
        }
        let focused = AX.focusedElement()
        if !inKeyPath { wakeFrontApp(unlessNamed: focused) }
        guard let reported = focused, let pid = AX.ownerPID(of: reported) else {
            publishForcedOrNil()   // nothing resolves — the forced fallback's home turf
            return
        }
        // Policy first, before any further AX: an off app gets no binding
        // and no observer. Forced never overrides a real element below —
        // it is a fallback.
        let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        if policy(for: bundleID) == .off {
            publish(nil)
            guard navigates?(bundleID) == true else {
                teardownObserver()
                return
            }
            guard readsKind else { return }
            retargetObserver(to: pid)
            let element = typingTarget(of: reported)
            readKind(of: element, gate: FieldProber.gate(element), pid: pid, bundleID: bundleID)
            return
        }
        let element = typingTarget(of: reported)
        if let bound = binding, !bound.isForced, CFEqual(bound.element, element) {
            guard revalidateGate else {
                Diag.shortCircuited(epoch)
                return
            }
            let gate = FieldProber.gate(element)
            if gate.engageable { return }
            reportDenial(gate, fresh: false, pid: pid)
            if readsKind { readKind(of: element, gate: gate, pid: pid, bundleID: bundleID) }
            publishForcedOrNil()   // the bound element lost the gate
            return
        }
        // Watch this app either way: an unbound-but-enabled app must still
        // report when focus reaches a textual field.
        retargetObserver(to: pid)
        let gate = FieldProber.gate(element)
        guard gate.engageable else {
            reportDenial(gate, fresh: true, pid: pid)
            if readsKind { readKind(of: element, gate: gate, pid: pid, bundleID: bundleID) }
            publishForcedOrNil()   // the fresh element fails the gate
            return
        }
        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let isOverlay = pid != frontPid
            && NSRunningApplication(processIdentifier: pid)?.activationPolicy == .accessory
        let identity = Self.appIdentity(for: pid)
        let (surface, walk) = Self.surface(for: element, gate: gate, bundleID: identity.bundleID)
        let resolved = FieldProber.resolve(element, surface: surface, versions: identity.versions, walk: walk)
        publish(Binding(
            element: element,
            pid: pid,
            capabilities: resolved.profile,
            isOverlay: isOverlay,
            isForced: false,
            windowID: 0,
            window: Self.documentWindow(of: element, report: resolved.report),
            enclosing: resolved.enclosing,
            surface: surface,
            versions: identity.versions,
            capabilityReport: resolved.report,
            beliefs: resolved.beliefs
        ))
        // After the publish, so it carries its own binding's epoch, not the outgoing one.
        if let walk { Diag.origin(epoch, role: gate.role, walk: walk) }
    }

    private func readKind(of element: AXUIElement, gate: FieldProber.FieldGate, pid: pid_t, bundleID: String?) {
        guard navigates?(bundleID) == true else { return }
        unbound = (FocusKindReads.kind(of: element, gate: gate), pid)
    }

    /// Chromium and Electron name no focus until something reads their application's role; an overlay's may be read instead.
    private func wakeFrontApp(unlessNamed focused: AXUIElement?) {
        guard let app = NSWorkspace.shared.frontmostApplication,
              policy(for: app.bundleIdentifier) != .off || navigates?(app.bundleIdentifier) == true,
              focused.flatMap(AX.ownerPID) != app.processIdentifier else { return }
        // Before the read, as the app tells of its focus once its page's tree is there.
        if focused == nil { retargetObserver(to: app.processIdentifier) }
        _ = AX.role(of: AXUIElementCreateApplication(app.processIdentifier))
    }

    /// The focused element, or the field typing reaches where Chromium reports that field's highlighted popup row instead.
    public func focusedField() -> AXUIElement? {
        AX.focusedElement().map(typingTarget)
    }

    private func typingTarget(of reported: AXUIElement) -> AXUIElement {
        TypingTarget.target(
            of: reported, bound: binding.flatMap { $0.isForced ? nil : $0.element },
            field: TypingTargetReads.field, refocus: AX.focusedElement
        )
    }

    /// Value-typed, so the keydown negative cache allocates nothing.
    private func reportDenial(_ gate: FieldProber.FieldGate, fresh: Bool, pid: pid_t) {
        let verdict = Denial(
            pid: pid, fresh: fresh, textual: gate.isTextual,
            secure: gate.isSecure, enabled: gate.isEnabled, role: gate.role
        )
        Diag.denied(epoch, gate, fresh: fresh, repeated: lastDenial == verdict)
        lastDenial = verdict
    }

    /// The key capability config resolves on; only a fresh web bind pays the walk.
    private static func surface(
        for element: AXUIElement, gate: FieldProber.FieldGate, bundleID: String?
    ) -> (surface: Surface, walk: WebAreaWalk.Result?) {
        let walk = gate.isWebElement ? AX.enclosingWebArea(of: element) : nil
        let surface = Surface(
            bundleID: bundleID,
            origin: walk?.origin,
            role: gate.role,
            identifier: gate.identifier,
            editor: gate.editor,
            engine: gate.engine
        )
        return (surface, walk)
    }

    /// Resolved only at real publish sites — the same-element short-circuit
    /// returns first, so ⌃[ reverifies never touch the app's Info.plist.
    private static func appIdentity(for pid: pid_t) -> (bundleID: String?, versions: Versions) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return (nil, Versions()) }
        let version = app.bundleURL.flatMap(Bundle.init(url:))?
            .infoDictionary?["CFBundleShortVersionString"] as? String
        // Electron ships its engine as a framework; a Chromium browser's engine changes with the app.
        let engine = app.bundleURL
            .flatMap { Bundle(url: $0.appendingPathComponent("Contents/Frameworks/Electron Framework.framework")) }?
            .infoDictionary?["CFBundleVersion"] as? String
        return (app.bundleIdentifier, Versions(app: version, engine: engine))
    }

    /// The `sameDocument` window, resolved only where `FocusTransition.between`
    /// consults it: the one predicate decides both, so they cannot drift.
    /// Everywhere else these one-to-two round trips bought a value nothing read.
    ///
    /// Resolved eagerly (at publish) rather than lazily (at transition) on
    /// purpose: by transition time the outgoing element may already be
    /// destroyed, and a nil there would read as "different document" and end
    /// the very block-editor session `handleAXNotification` exists to keep.
    private static func documentWindow(
        of element: AXUIElement, report: CapabilityReport
    ) -> AXUIElement? {
        report.windowIsDocument ? AX.window(of: element) : nil
    }

    /// The forced fallback: no engageable element anywhere, but the
    /// frontmost app may be opted into app-level lane-C vim. Gate order is
    /// cheap→expensive: workspace facts → policy → one CG window read →
    /// display compare → one bounded AX title read.
    private func publishForcedOrNil() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.activationPolicy == .regular,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let bundleID = app.bundleIdentifier,
              policy(for: bundleID) == .forced else {
            publish(nil)
            return
        }
        let pid = app.processIdentifier
        guard let window = AX.frontWindow(of: pid) else {
            publish(nil)   // zero on-screen windows: nothing to bind
            return
        }
        guard !AX.coversFullScreen(window.bounds) else {
            publish(nil)   // fullscreen is game/video territory
            return
        }
        if let title = AX.focusedWindowTitle(of: pid), title.lowercased().contains("vim") {
            publish(nil)   // a real vim runs inside — back off
            return
        }
        // Identity is (pid, windowID), NEVER the element: app-element
        // stand-ins always CFEqual each other, and a republish would reset
        // the field to Insert on every reverify.
        if let bound = binding, bound.isForced, bound.pid == pid, bound.windowID == window.id {
            return
        }
        retargetObserver(to: pid)   // harmless if AX-silent; catches events if any
        publish(Binding(
            element: AXUIElementCreateApplication(pid),
            pid: pid,
            capabilities: CapabilityProfile(),   // empty: the engine plans lane C only
            isOverlay: false,
            isForced: true,
            windowID: window.id,
            window: nil,   // forced identity is (pid, windowID); there is no real element
            enclosing: nil,

            // App-only: a forced binding has no real element, so there is no
            // role and nothing to resolve an origin from.
            surface: Surface(bundleID: bundleID),
            versions: Versions(),
            capabilityReport: nil,
            beliefs: nil
        ))
    }

    private func publish(_ new: Binding?) {
        if binding == nil, new == nil { return }
        let edge = transition(from: binding, to: new)
        epoch &+= 1
        lastDenial = nil
        // The element-destroyed registration moves with the binding; forced
        // stand-ins register nothing.
        if let old = binding, !old.isForced {
            unobserve(kAXUIElementDestroyedNotification, on: old.element)
        }
        binding = new
        if let new, !new.isForced {
            observe(kAXUIElementDestroyedNotification, on: new.element)
        }
        onRebind?(new, edge)
    }

    /// Which edge focus just traversed, by the pure rule `make test` covers.
    private func transition(from old: Binding?, to new: Binding?) -> FocusTransition {
        FocusTransition.between(old.map(Self.focus), new.map(Self.focus))
    }

    /// Site keeps the old role check and adds the origin, so crossing from a
    /// page into the chrome (same window, same role) reads as a new session.
    private static func focus(_ binding: Binding) -> FocusTransition.Focus<AXUIElement, Surface> {
        FocusTransition.Focus(
            element: binding.element,
            pid: binding.pid,
            site: binding.surface.site,
            forcedWindow: binding.isForced ? binding.windowID : nil,
            everyFieldIsSession: binding.capabilityReport?.everyFieldIsSession ?? false,
            windowIsDocument: binding.capabilityReport?.windowIsDocument ?? false,
            enclosing: binding.enclosing,
            window: binding.window
        )
    }

    private func policy(for bundleID: String?) -> VimPolicy {
        enabled ? bundleID.map(Prefs.policy) ?? .auto : .off
    }

    // MARK: - Event sources

    private func menuTracking(began: Bool) {
        menuDepth = max(0, menuDepth + (began ? 1 : -1))
        guard !menuOpen else { return }
        focusMayMove()
        Diag.menuClosed(epoch, held: heldWhileMenuOpen)
        guard heldWhileMenuOpen else { return }
        heldWhileMenuOpen = false
        // Debounced, so a host that moved focus for the menu has put it back before the re-check reads it.
        scheduleReverify()
    }

    private func appActivated(_ note: Notification) {
        guard tracking else { return }
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        focusMayMove()
        // Only `.off` stops here — `.forced` must retarget and resolve so
        // forced apps bind at activation, before their first keydown.
        if policy(for: app.bundleIdentifier) == .off, navigates?(app.bundleIdentifier) != true {
            publish(nil)
            teardownObserver()
            return
        }
        // Retarget first, resolve second: focus may not have landed yet, and
        // the fresh observer catches it when it does.
        retargetObserver(to: app.processIdentifier)
        resolveAndPublish(revalidateGate: false)
    }

    /// Chrome comes to the front before it has launched, when it refuses both the read that wakes it and the observer.
    private func appLaunched(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        if registrations.isEmpty { teardownObserver() }
        appActivated(note)
    }

    fileprivate func handleAXNotification(_ notification: String, element: AXUIElement) {
        onFocusNotice?()
        guard !menuOpen else {
            heldWhileMenuOpen = true
            return
        }
        // A destroyed bound element does NOT unbind on its own: in a block
        // editor, deleting a block (`3dd`, `dj`) destroys the very element
        // vim is driving, and an eager `publish(nil)` would end the session
        // — dropping the user to Insert for doing exactly what vim is for.
        // Let the resolve below decide; it can still reach `sameDocument`
        // against the surviving window. Only if nothing binds does the
        // destruction actually unbind us.
        let destroyedBound = notification == kAXUIElementDestroyedNotification
            && binding.map { CFEqual($0.element, element) } == true
        resolveAndPublish(revalidateGate: false)
        if destroyedBound, let bound = binding, CFEqual(bound.element, element) {
            publish(nil)   // the resolve found nothing better; the element really is gone
        }
    }

    // MARK: - AXObserver lifecycle

    private func retargetObserver(to pid: pid_t) {
        if pid == observedPid, appObserver != nil { return }
        teardownObserver()
        observedPid = pid
        var observer: AXObserver?
        // Creation fails for AX-silent apps; the binding still works — the
        // mouse monitor, Esc reverify, and verify-before-run cover
        // invalidation.
        guard AXObserverCreate(pid, focusTrackerAXCallback, &observer) == .success,
              let observer else { return }
        appObserver = observer
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        let appElement = AXUIElementCreateApplication(pid)
        observe(kAXFocusedUIElementChangedNotification, on: appElement)
        observe(kAXFocusedWindowChangedNotification, on: appElement)
    }

    /// `passUnretained` is safe: the tracker lives for the app's lifetime
    /// and teardown always precedes release.
    private func observe(_ notification: String, on element: AXUIElement) {
        guard let observer = appObserver else { return }
        let error = AXObserverAddNotification(
            observer, element, notification as CFString,
            Unmanaged.passUnretained(self).toOpaque()
        )
        if error == .success {
            registrations.append((element, notification))
        }
    }

    private func unobserve(_ notification: String, on element: AXUIElement) {
        guard let observer = appObserver,
              let index = registrations.firstIndex(where: {
                  CFEqual($0.0, element) && $0.1 == notification
              }) else { return }
        AXObserverRemoveNotification(observer, element, notification as CFString)
        registrations.remove(at: index)
    }

    private func teardownObserver() {
        observedPid = 0
        guard let observer = appObserver else {
            registrations = []
            return
        }
        for (element, notification) in registrations {
            // The app may be dead; removal failures are fine.
            AXObserverRemoveNotification(observer, element, notification as CFString)
        }
        registrations = []
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        appObserver = nil
    }
}

/// Top-level C callback (no captures); the source lives on the main run
/// loop, so `MainActor.assumeIsolated` is valid — the InputHub pattern.
private func focusTrackerAXCallback(_ observer: AXObserver, _ element: AXUIElement,
                                    _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let tracker = Unmanaged<FocusTracker>.fromOpaque(refcon).takeUnretainedValue()
    MainActor.assumeIsolated {
        tracker.handleAXNotification(notification as String, element: element)
    }
}
