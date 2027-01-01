import AppKit
import ApplicationServices
import Core

/// The runtime: routes the tap's key events through the monitor to the `CommandLoop`, which runs each command against the bound
/// field through `Host`, the runtime's AX reads, keys and waits; and binds and probes fields as the focus moves.
///
/// The per-key path costs zero AX: the `FocusTracker` keeps the binding as
/// event-driven state, and `handle` only reads it (InputHub's contract —
/// the tap handler must return promptly). AX is spent where it counts:
/// focus changes, Esc, the keys of a mapping, and command execution.
@MainActor
public final class Controller {
    public var enabled = true {
        didSet {
            guard enabled != oldValue else { return }
            releaseHeld()
            tracker.setEnabled(enabled)
        }
    }

    /// Physical Esc engages Normal mode alongside ⌃[: the menu's Normal Mode Key.
    public var escapeEngages = false

    /// Navigation is on, and ⌃\ is its key.
    public var navigationKey = false

    public var mappings: [Mapping] = [] {
        didSet { releaseHeld() }
    }

    /// Mode channel for the menu-bar indicator, nil while unbound; setting it publishes the current mode.
    public var onModeChange: ((VimState.Mode?) -> Void)? {
        didSet {
            publishedMode = currentIndicatorMode
            onModeChange?(publishedMode)
        }
    }
    private var publishedMode: VimState.Mode?

    /// Fired whenever the binding changes, mode or no mode.
    ///
    /// The menu used to ride `onModeChange` for this, but `publishMode`
    /// early-returns on an unchanged indicator — so moving between two fields
    /// that are both in Normal fired nothing. That is exactly the case the
    /// capability rows care about: a browser's search box and an `<input>` in
    /// the page are different surfaces, and the menu would have gone on naming
    /// and configuring the one focus had left.
    public var onBindingChange: (() -> Void)?

    /// The bound field's model-gap count changed, which no rebind or republish announces when a command learns nothing else.
    public var onModelGapsChange: (() -> Void)?

    private let tracker = FocusTracker()
    private var monitor = RawMonitor()
    private var state = VimState.initial {
        didSet { followPresses() }
    }

    /// The first key of a mapping, kept from the app.
    private var hold = KeyHold<HeldKey>() {
        didSet {
            holdTimer?.invalidate()
            followPresses()
        }
    }
    private var holdTimer: Timer?
    private let executor = Executor()

    /// Marker sampling for the bound field; a new element starts over.
    private var sampling = OffsetsSampling()

    /// The bound field's document walk, walked again or replayed when its text changes.
    private var document: FieldDocument.Memo?

    /// What this process has counted at each rung.
    private var counts: [String: Learning.Counts] = [:]

    /// Mirror of the tracker's binding, held for unbind hygiene.
    private var binding: FocusTracker.Binding?

    /// The recorder's command counter; its other half, the epoch, is on the tracker.
    private var seq: UInt64 = 0

    /// The open change for `.` and the landing pending after `u`.
    private var loop = CommandLoop<Host>()

    /// Gives a held letter back and clears the block cursor before a press that may move the caret or take the focus.
    private lazy var pressHold = PressHold { [weak self] due in
        AX.until(due) {
            self?.releaseHeld()
            self?.clearCursor(press: true)
        }
    }

    /// Holds a press only while a letter is held, or a block cursor shows in a web field.
    private func followPresses() { pressHold.isOn = hold.held != nil || state.field.cursor != nil && clearsCursor }

    /// The last snapshot's, to convert the drawn cursor at unbind.
    private var fieldBreaks: ParagraphBreaks?
    /// The bound field's stops its arrows met beyond its tree's (LIN-2050).
    private var learnedStops = LearnedStops()

    /// When the app last got a letter in Insert mode, in uptime nanoseconds: an input method shows it pending only later.
    private var letterAt: UInt64?

    public init() {
        tracker.onRebind = { [weak self] binding, transition in
            self?.rebind(to: binding, transition: transition)
        }
        tracker.onPointerAction = { [weak self] in self?.pointerActed() }
        // Force the recorder's one store read off the tap callback's first command.
        _ = Diag.recordsText
    }

    /// Starts focus tracking, once. Only with Accessibility granted: its click monitor costs a process without it its tap.
    public func start() {
        tracker.start()
    }

    /// A click in a forced app moved the caret invisibly — Normal-mode
    /// offsets are fiction now. Back to the entry policy.
    private func pointerActed() {
        if state.field.mode.isInserting { monitor.markInsertLogLossy() }
        guard let binding, binding.isForced, state.field.mode != .insert else { return }
        monitor.reset()
        state.field = VimState.Field(mode: .insert)
        loop.openChange = nil
        publishMode()
    }

    /// uvim's own practice field was clicked, or gained or lost the focus.
    public func practiceFieldActed() {
        tracker.practiceFieldActed()
    }

    /// The disable list changed (menu toggle): re-evaluate the binding now.
    public func refreshPolicy() {
        tracker.refreshPolicy()
    }

    /// Whether navigation is on in an app, nil while it is off everywhere: focus is then followed where Vim is Off too.
    public var navigates: ((_ bundleID: String?) -> Bool)? {
        get { tracker.navigates }
        set { tracker.navigates = newValue }
    }

    /// Fired when the front app says its focus or focused window changed.
    public var onFocusNotice: (() -> Void)? {
        get { tracker.onFocusNotice }
        set { tracker.onFocusNotice = newValue }
    }

    /// What has focus for the key in hand; navigation may take a bare one only at `.other`.
    public func focusKindForKeydown() -> FocusKind { tracker.focusKindForKeydown() }

    /// The text field that has the focus now, read from the app; nil when it is none or cannot be told.
    public func focusedText() -> AXUIElement? {
        tracker.focusedField().flatMap { FieldProber.gate($0).isTextual ? $0 : nil }
    }

    /// A web page takes the focus back for a selection written after it left; a native field does not.
    private var clearsCursor: Bool { binding?.surface.engine.map { $0 != .appkit } == true }

    /// For a click or key that may take the focus out of the field.
    public func clearCursor(press: Bool = false) {
        guard let binding, clearsCursor else { return }
        var host = Host(controller: self, binding: binding, seq: seq)
        CommandLoop.clearCursor(paragraphs: fieldBreaks != nil, press: press, host: &host)
    }

    /// Insert mode, as `i` gives it from Normal mode; Replace mode types already, so only the mode changes.
    public func insert() {
        if state.field.mode == .replace {
            state.field.mode = .insert
            publishMode()
        }
        if case .visual = state.field.mode, take(Self.normalKey), let field = tracker.binding?.element {
            // Chromium shows Normal mode's block cursor late, and `i` clears only what it sees.
            let shownBy = Date(timeIntervalSinceNow: 0.1)
            while AX.selectedRange(of: field)?.length != 1, Date() < shownBy { Thread.sleep(forTimeInterval: 0.005) }
        }
        if state.field.mode == .normal { _ = take("i") }
    }

    /// The bound field's capability resolution, for the menu's rows; nil when unbound or forced.
    public var capabilityReport: CapabilityReport? { binding?.capabilityReport }

    /// The bound field's beliefs, for the menu's Learned section; nil when unbound or forced.
    public var boundBeliefs: ResolvedBeliefs? { binding?.beliefs }

    /// The model gaps counted at the bound field's rung since launch, for the menu: failures no way of acting was to blame for.
    public var boundModelGaps: Int { binding?.surface.roleRung.map { counts[at: $0].tally.misfit } ?? 0 }

    /// What the menu configures and names; its bundle ID keeps rows to their own app, since overlays bind across apps.
    public var boundSurface: Surface? { binding?.surface }

    /// Whether the bound field is Help's practice text, the only one of uvim's own it may bind.
    public var practiceFieldBound: Bool { binding?.pid == getpid() }

    /// A capability override changed (menu): rebuild the binding's profile
    /// now. Deliberately not `refreshPolicy` — its same-element
    /// short-circuit never re-probes.
    public func refreshCapabilities() {
        tracker.reresolveCapabilities()
    }

    /// The menu's On, Off or Auto, written to the beliefs file with the belief it retires.
    public func setOverride(
        _ override: CapabilityConfig.Override?, at rung: String?, on surface: Surface, for capability: Capability
    ) {
        updateBeliefs { contents in
            contents.overrides = CapabilityConfig.setting(
                override, at: rung, on: surface, capability: capability.rawValue, in: contents.overrides
            )
            if override != nil {
                for rung in [surface.roleRung, surface.editorRung].compactMap({ $0 }) { contents.retire(capability, at: rung) }
            }
        }
    }

    public func clearOverrides(atAndBelow rung: String, on surface: Surface) {
        updateBeliefs { $0.overrides = CapabilityConfig.clearing(atAndBelow: rung, on: surface, in: $0.overrides) }
    }

    /// The menu's Try Again and Forget.
    public func forget(_ beliefs: [Belief]) {
        updateBeliefs { $0.forget(beliefs) }
    }

    /// The beliefs file, for the menu to open.
    public var beliefsURL: URL { Beliefs.shared.url }

    /// The overrides uvim applies; not from the file while it does not read, but from the last version that did.
    public func appliedOverrides() -> (overrides: SurfaceLadder.UserStore, fromFile: Bool) {
        let current = Beliefs.shared.current()
        return (current.contents.overrides, current.problem == nil)
    }

    private func updateBeliefs(_ change: (inout Beliefs.Contents) -> Void) {
        do {
            try Beliefs.shared.update(change)
        } catch {
            Diag.beliefsFile(error)
        }
    }

    /// The `InputHub` handler: returns the consume verdict. Zero AX on the
    /// steady paths (insert typing but for a mapping's keys, unbound apps, ⌘-chords); one bounded
    /// resolve on Esc and one verify before running a completed command.
    public func handle(_ event: KeyEvent) -> Bool {
        let consumed = route(event)
        // A key the app gets can move the caret or change the text a pending landing was read from.
        if !consumed, event.kind == .keyDown {
            loop.pendingUndo = nil
            if event.keyCode == 48, event.mods == .shift, !tracker.menuOpen { clearCursor() }  // ⇧⇥, as ⇥ alone is Vim's
            loop.drawn?.clicks = nil
        }
        return consumed
    }

    private func route(_ event: KeyEvent) -> Bool {
        // The user's own paste reads the pasteboard, so it ends a register paste's loan first, even while disabled.
        if event.kind == .keyDown, event.mods.contains(.command), event.characters.lowercased() == "v" || event.keyCode == 9 {
            PasteboardLoan.shared.restore()
        }
        guard enabled, event.kind == .keyDown else { return false }
        // Keys typed while uvim's own menu is open navigate the menu, not the field behind it.
        guard !tracker.menuOpen else { return false }
        // ⌃f/⌃b always tokenize; the field a command runs on may hand them back below.
        let token = gate(event, profile: Self.readsAppKeys)
        if let taken = mapped(event, token) { return taken }
        guard let token else {
            // The app gets this key, so a half-typed command must not outlive
            // it: the app may move the caret, and a later key would complete
            // the command against a position the user never aimed at (`d`,
            // ⌥←, `w` would delete a word somewhere else entirely).
            monitor.cancelPending()
            if state.field.mode.isInserting { monitor.markInsertLogLossy() }
            return false
        }
        return take(token) { self.gate(event, profile: $0) != nil }
    }

    /// Settles the key held before this one, and holds this one where it may begin a mapping; nil where the key is as any other.
    private func mapped(_ event: KeyEvent, _ token: String?) -> Bool? {
        let next = token.map { KeyMap.Key(token: $0, time: event.time) }
        var key: HeldKey?
        if let next, KeyMap.step(pending: hold.held?.key, next: next, isRepeat: event.isRepeat, in: mappings) != .none {
            key = mappingField().flatMap { InputHub.shared.holdKey(for: $0.pid) }
        }
        let (first, step) = hold.key(next, isRepeat: event.isRepeat, event: key, in: mappings)
        if case .completes(let to) = step, let first {
            if take(to, reverifies: false) { return true }
            giveBack(first)
            return nil
        }
        if let first {
            if token.map(Self.engageTokens.contains) == true {
                giveBackAndWait(first)
            } else if Self.keyboardOwner() == first.event.pid {
                giveBack(first) { InputHub.shared.putBefore($0) }
            } else {
                giveBack(first)
            }
        }
        guard case .begins(let until) = step else { return nil }
        let timer = Timer(timeInterval: Double(until - event.time) / 1e9, repeats: false) { _ in
            MainActor.assumeIsolated { [weak self] in self?.releaseHeld() }
        }
        holdTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        return true
    }

    /// The field the key in hand is typed in, where a mapping works; each of its keys has to ask, as any answer can change between them.
    private func mappingField() -> FocusTracker.Binding? {
        guard state.field.mode.isInserting else { return nil }
        // While the first key is still held, so that a focus found elsewhere gives it back to its own app.
        if hold.held != nil { tracker.reverify(force: true) }
        // An input method's syllables may begin with the key.
        guard let binding = boundField(), state.field.mode.isInserting, InputSource.selectedMethod() == nil else { return nil }
        // An app that tells Accessibility nothing names no owner, which Force allows for.
        let owner = Self.keyboardOwner()
        guard owner == binding.pid || owner == nil && binding.isForced else {
            tracker.scheduleReverify()
            return nil
        }
        return binding
    }

    /// The process keys go to, read anew: a panel such as Raycast's takes them unannounced, whatever the binding says.
    private static func keyboardOwner() -> pid_t? { AX.focusedElement().flatMap(AX.ownerPID) }

    private func giveBack(_ held: (key: KeyMap.Key, event: HeldKey), by give: (HeldKey) -> Void = { $0.post() }) {
        give(held.event)
        if state.field.mode.isInserting {
            _ = monitor.feed(held.key.token, mode: .insert)
            appGotTyping(held.key.token)
        }
        loop.pendingUndo = nil
        loop.drawn?.clicks = nil
    }

    private func appGotTyping(_ token: String) {
        if token.count == 1, token.first?.isASCII == true, token.first?.isLetter == true {
            letterAt = DispatchTime.now().uptimeNanoseconds
        }
        // An input method turns these keys into text the log cannot say, so `.` must not replay them.
        if InputSource.selectedMethod() != nil { monitor.markInsertLogLossy() }
    }

    /// For Esc and ⌃[, whose command reads the field next: waits up to 100 ms for the letter to show in it.
    private func giveBackAndWait(_ held: (key: KeyMap.Key, event: HeldKey)) {
        let field = binding?.element, before = field.flatMap(AX.value)
        giveBack(held)
        guard let field, let before else { return }
        let due = Date(timeIntervalSinceNow: 0.1)
        while AX.value(of: field) == before, Date() < due { Thread.sleep(forTimeInterval: 0.003) }
    }

    /// The held letter is the app's: its time is up, or something other than a key came first.
    private func releaseHeld() {
        if let held = hold.release() { giveBack(held) }
    }

    /// The binding for the key in hand, unless its app is no longer in front.
    private func boundField() -> FocusTracker.Binding? {
        guard let binding = tracker.bindingForKeydown() else { return nil }
        // Catches app switches even from apps that never emit AX notifications; an overlay's pid is legitimately not the front app's.
        if !binding.isOverlay, binding.pid != NSWorkspace.shared.frontmostApplication?.processIdentifier {
            tracker.scheduleReverify()
            return nil
        }
        return binding
    }

    /// `isTaken` says whether the bound field leaves the key to Vim.
    private func take(_ token: String, reverifies: Bool = true, isTaken: (CapabilityProfile) -> Bool = { _ in true }) -> Bool {
        // An engage key is where a stale binding has teeth: a rate-limited full re-check.
        if reverifies, Self.engageTokens.contains(token) { tracker.reverify() }

        guard var binding = boundField() else { return false }

        let mode: RawMonitor.Mode
        switch state.field.mode {
        case .normal: mode = .normal
        case .visual: mode = .visual
        case .insert, .replace: mode = .insert
        }

        if mode == .insert, Self.engageTokens.contains(token) {
            var host = Host(controller: self, binding: binding, seq: seq)
            if let engaged = CommandLoop.engage(token, host: &host) { return engaged }
        }

        // Insert-mode non-Esc tokens must keep flowing through the monitor:
        // they build the insert log the dot body replays.
        switch monitor.feed(token, mode: mode, clicks: mode == .insert ? nil : Self.buttonEvents()) {
        case .passthrough:
            if mode == .insert { appGotTyping(token) }
            return false
        case .pending, .cancelled:
            guard isTaken(binding.capabilities) else {
                monitor.cancelPending()
                return false
            }
            return true
        case .command(let completed):
            // Numbered here, not in `run`, so the three silent drops below are too.
            seq &+= 1
            let commandSeq = seq
            // Read before the checks below, so the focus moving after them stops the command's keys.
            let destination = KeyDestinationReads.verified(binding.pid)
            // Never mutate a field focus has left (an overlay emits no event); an engage key already reverified.
            if !Self.engageTokens.contains(token) {
                if binding.isForced {
                    // AX-silent apps resolve no focused element — the
                    // element check would swallow every command. Verify at
                    // the granularity forced bindings have: (pid, window).
                    guard binding.pid == NSWorkspace.shared.frontmostApplication?.processIdentifier,
                          AX.frontWindow(of: binding.pid)?.id == binding.windowID else {
                        drop(completed, commandSeq, "stale-forced")
                        return refusesForPendingUndo()
                    }
                } else {
                    guard let focused = tracker.focusedField() else {
                        drop(completed, commandSeq, "no-focused-element")
                        return refusesForPendingUndo()
                    }
                    if !CFEqual(focused, binding.element) {
                        // The field moved under us. In a block editor that is
                        // routinely OUR doing — the previous command's blind
                        // chord crossed into the next block — and the AX
                        // notification may not have landed yet. Same document
                        // ⇒ retarget and run; bailing here would both destroy
                        // the command and type its final key into the text.
                        guard let moved = tracker.retarget(to: focused, from: binding) else {
                            // Destroys the command AND swallows its final key.
                            drop(completed, commandSeq, "retarget-failed")
                            return refusesForPendingUndo()
                        }
                        binding = moved
                    }
                }
            }
            guard isTaken(binding.capabilities) else {
                Diag.dropped(tracker.epoch, commandSeq, command: completed.command, reason: "app-key")
                return false
            }
            var host = Host(controller: self, binding: binding, seq: commandSeq, destination: destination)
            if CommandLoop.command(completed, mode: mode, host: &host) {
                // Publish even on mid-plan aborts: a .setMode commit may have
                // landed before a later step failed.
                publishMode()
            }
            return true
        }
    }

    /// A key whose command uvim drops is refused while a landing after `u` is pending, not typed into the field (LIN-2104).
    private func refusesForPendingUndo() -> Bool {
        guard loop.pendingUndo != nil else { return false }
        NSSound.beep()
        return true
    }

    private static let readsAppKeys = CapabilityProfile(available: [.nativeMotions])

    private static let normalKey = "<C-[>"
    private static let engageTokens: Set<String> = [normalKey, "<Esc>"]

    private func gate(_ event: KeyEvent, profile: CapabilityProfile) -> String? {
        KeyNotation.token(for: event, profile: profile, escapeEngages: escapeEngages, navigationKey: navigationKey)
    }

    /// The session's button presses and releases, which the window server counts in step with the tap's keys, as no monitor does.
    private static func buttonEvents() -> UInt32 {
        [CGEventType.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp]
            .reduce(0) { $0 &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: $1) }
    }

    /// A completed command verify-before-run threw away, then handed to its reverify.
    private func drop(_ completed: RawMonitor.Completed, _ seq: UInt64, _ reason: String) {
        Diag.dropped(tracker.epoch, seq, command: completed.command, reason: reason)
        tracker.reverify(force: true)
    }

    /// Focus moved (tracker event). The element plumbing is unconditional;
    /// how much of the *session* survives is the transition's call — see
    /// `FocusTransition`. A block crossing keeps the mode it was in, because
    /// a vim motion causing it is not the user going somewhere new.
    private func rebind(to new: FocusTracker.Binding?, transition: FocusTransition) {
        if transition != .sameElement { releaseHeld() }
        if !transition.preservesDrawnCursor, let old = binding, let cursor = state.field.cursor,
           let release = PhysicalPlanner.releaseCursor(cursor, breaks: fieldBreaks, profile: old.capabilities) {
            // Through the executor, which owns all field writes; a dead element rejects it harmlessly (and bounded).
            executor.execute(release, on: old.element, state: &state)
        }
        if !transition.preservesDrawnCursor { fieldBreaks = nil }
        if transition != .sameElement {
            loop.pendingUndo = nil
            loop.stranded = nil
            sampling = OffsetsSampling()
            document = nil
            learnedStops = LearnedStops()
        }
        binding = new
        Diag.bind(tracker.epoch, transition, new)
        // Keys-in-flight and the open dot body are one unit, and neither
        // holds an offset — a block crossing does not stale them.
        if transition.clearsChangeInFlight {
            monitor.reset()
            loop.openChange = nil
        }
        state.field = state.field.carried(across: transition)
        publishMode()
        // Unconditional, unlike publishMode: a same-mode rebind still changes
        // which surface the menu describes.
        onBindingChange?()
    }

    private var currentIndicatorMode: VimState.Mode? {
        binding == nil ? nil : state.field.mode
    }

    private func publishMode() {
        let mode = currentIndicatorMode
        guard !Self.sameIndicator(mode, publishedMode) else { return }
        publishedMode = mode
        onModeChange?(mode)
    }

    /// Case identity only — visual anchor churn must not re-render the icon.
    private static func sameIndicator(_ a: VimState.Mode?, _ b: VimState.Mode?) -> Bool {
        switch (a, b) {
        case (nil, nil), (.normal?, .normal?), (.insert?, .insert?),
             (.replace?, .replace?), (.visual?, .visual?):
            return true
        default:
            return false
        }
    }

    /// The lowering drops `BellReason`, but it never had to survive the planner.
    private static func bellReason(_ logical: LogicalPlan) -> LogicalStep.BellReason? {
        for step in logical.steps {
            if case .bell(let reason) = step { return reason }
        }
        return nil
    }

    /// The optional routes to plan without: those that missed at the rung, or all where no rung remembers a miss.
    private func missedRoutes(on binding: FocusTracker.Binding, under offsets: OffsetsAnswer) -> Set<Route> {
        guard binding.beliefs != nil, let rung = binding.surface.roleRung else { return Set(Route.allCases) }
        return counts[at: rung].verdicts.session.missed(judgedUnder: offsets, app: binding.versions.app)
    }

    /// A change applies at once, keeping the session (`.sameElement`), so the next command routes around it.
    private func learn(
        from evidence: Executor.RunEvidence, observed: Learning.Observation, on binding: FocusTracker.Binding,
        audit: Audit.Verdict?, compared: Bool, result: String?, passed: Strikes.Pass, epoch: UInt64, seq: UInt64
    ) {
        let command = Learning.Command(
            observed: observed, run: evidence.stopped, passed: passed, missedRoute: evidence.missedRoute,
            departed: evidence.departure != nil, model: binding.beliefs?.readModel, rung: binding.surface.roleRung,
            editor: binding.surface.editor, versions: binding.versions, audit: audit, compared: compared, result: result
        )
        Diag.evidence(epoch, seq, command.items)
        let gaps = boundModelGaps
        defer { if boundModelGaps != gaps { onModelGapsChange?() } }
        do {
            let outcome = try Learning.learn(from: command, counts: &counts[at: command.rung]) { change in
                try Beliefs.shared.update { contents in
                    let overrides = contents.overrides
                    // The user has the last word: once they set an atom, stop inferring about it.
                    change(&contents.store, Beliefs.provenance(tag: "e\(epoch).c\(seq)")) {
                        CapabilityConfig.resolve(binding.surface, capability: $0.rawValue, overrides: overrides).override != nil
                    }
                }
            }
            switch outcome {
            case .learned(let lesson, let rung):
                Diag.learned(epoch, seq, lesson, rung: rung, versions: binding.versions)
                if lesson.republish { tracker.reresolveCapabilities() }
            case .skipped(.unbound):
                break
            case .skipped(let reason):
                Diag.notLearned(epoch, seq, reason: reason.rawValue, command.teaching)
            }
        } catch {
            Diag.beliefsFile(error)
            Diag.notLearned(epoch, seq, reason: "beliefs-file", command.teaching)
        }
    }
}

// MARK: - The loop's host

extension Controller {
    /// One command's host for the loop against `binding`: every AX read, key, wait and record of the runtime's.
    @MainActor struct Host: @MainActor CommandHost {
        /// When `u` was sent, and the field it ran in.
        struct Witness {
            let sent: Date
            let element: AXUIElement
        }

        unowned let controller: Controller
        let binding: FocusTracker.Binding
        /// The command's number, and where its keys go; an engage key has neither of its own.
        let seq: UInt64
        let destination: KeyDestination?

        /// When the current landing attempt started, which its deadline counts from.
        private var landingStart = Date()
        /// The epoch the command ran in, its snapshot's generated text, and its run, harvested before a cleanup's plans reset it.
        private var epoch: UInt64 = 0
        private var generated = 0
        private var evidence = Executor.RunEvidence()
        /// The binding's profile less the ways `Learn` put off for this command.
        private var putOffProfile: CapabilityProfile?
        private let started = DispatchTime.now().uptimeNanoseconds
        private let startedAt = Date()

        init(controller: Controller, binding: FocusTracker.Binding, seq: UInt64, destination: KeyDestination? = nil) {
            self.controller = controller
            self.binding = binding
            self.seq = seq
            self.destination = destination
        }

        var loop: CommandLoop<Host> {
            get { controller.loop }
            nonmutating set { controller.loop = newValue }
        }

        var state: VimState { controller.state }

        var profile: CapabilityProfile { putOffProfile ?? binding.capabilities }

        var buttonEvents: UInt32 { Controller.buttonEvents() }

        func commit(_ effect: VimEffect) {
            controller.executor.commit(effect, state: &controller.state)
        }

        func refuse(_ reason: CommandLoop<Host>.Refusal) {
            NSSound.beep()
            switch reason {
            case .composing(let completed):
                Diag.dropped(controller.tracker.epoch, seq, command: completed.command, reason: "composing")
            case .undoLanding(let completed):
                Diag.dropped(controller.tracker.epoch, seq, command: completed.command, reason: "undo-landing")
            case .uncommitted:
                break
            case .stranded(let completed):
                Diag.dropped(controller.tracker.epoch, seq, command: completed.command, reason: "stranded-selection")
            }
        }

        // MARK: Input methods

        func engage(_ token: String) -> Composition.Engage? {
            guard let method = InputSource.selectedMethod() else { return nil }
            let start = DispatchTime.now().uptimeNanoseconds
            var answers: [Composition] = []
            let engaged = Composition.engage(token, read: {
                answers.append(CompositionReads.answer(of: binding, method: method, letter: controller.letterAt))
                return answers[answers.count - 1]
            }, commit: {
                answers.append(CompositionReads.commit(on: binding, method: method))
                return answers[answers.count - 1]
            })
            Diag.engaged(controller.tracker.epoch, key: token, method: method, answers: answers, engaged, since: start)
            return engaged
        }

        func passToInputMethod() {
            controller.monitor.markInsertLogLossy()
        }

        var compositionRead: (() -> Composition)? {
            guard let method = InputSource.selectedMethod() else { return nil }
            let (binding, letter) = (binding, controller.letterAt)
            return { CompositionReads.answer(of: binding, method: method, letter: letter) }
        }

        // MARK: The command

        mutating func postingKeys<T>(_ body: (inout Host) -> T) -> T {
            controller.executor.destination = destination
            defer { controller.executor.destination = nil }
            return body(&self)
        }

        mutating func snapshot(anchor: Int?) -> CommandLoop<Host>.Reading {
            let reading = Snapshotter.snapshot(
                of: binding.element,
                capabilities: profile,
                anchor: anchor,
                cursor: controller.state.field.cursor,
                adapter: binding.surface.adapter,
                model: binding.beliefs?.readModel ?? ReadModel(answer: .value),
                sampling: controller.sampling,
                known: controller.document,
                facts: binding.facts
            )
            if reading.document != controller.document, let memo = reading.document {
                Diag.document(controller.tracker.epoch, seq, memo)
            }
            controller.document = reading.document
            if reading.sampled {
                controller.sampling.sampled(
                    markers: reading.markers, evidence: reading.observed.evidence, text: reading.reads.text,
                    plain: reading.reads.plain
                )
            }
            controller.fieldBreaks = reading.snapshot.breaks
            generated = reading.generated
            return CommandLoop.Reading(
                snapshot: reading.snapshot, observed: reading.observed, value: reading.value, generated: reading.generated > 0
            )
        }

        func missedRoutes(under offsets: OffsetsAnswer) -> Set<Route> {
            controller.missedRoutes(on: binding, under: offsets)
        }

        var learnedStops: LearnedStops {
            get { controller.learnedStops }
            set { controller.learnedStops = newValue }
        }

        mutating func execute(_ plan: PhysicalPlan, paragraphs: Bool, generated: Bool, quiet: Bool) -> CommandLoop<Host>.Ran {
            epoch = controller.tracker.epoch
            let executed = controller.executor.execute(
                plan, on: binding.element, state: &controller.state, adapter: binding.surface.adapter, paragraphs: paragraphs,
                generated: generated, quiet: quiet
            )
            evidence = controller.executor.lastRun
            return CommandLoop.Ran(
                executed: executed, abortedAt: evidence.abortedAt, learned: evidence.learnedStops,
                refuted: evidence.failedCapability, heldBell: evidence.heldBell, departed: evidence.departure != nil,
                edge: evidence.stopped.first { $0.outcome == .refutes }?.edge
            )
        }

        func recordAttempt(
            _ completed: RawMonitor.Completed, planned: PhysicalPlanner.Planning, from before: VimState.Mode, to after: VimState.Mode,
            executed: Bool
        ) {
            Diag.command(
                epoch, seq, command: completed.command, from: before, to: after, plan: planned.plan,
                rejection: planned.rejection, bell: nil, executed: executed, evidence: evidence, insertPayload: nil,
                generated: generated
            )
        }

        mutating func putOff(_ way: Capability, after audit: Audit, result: String?, edge: Expectation.Edge?) -> Bool {
            guard binding.beliefs != nil, let rung = binding.surface.roleRung,
                  let table = controller.counts[at: rung].verdicts.putting(way, offAfter: audit, result: result, edge: edge)
            else { return false }
            // The learner's own test for the user's say, which the report cannot give: an On over a probed atom reads `probed` there.
            let overrides = Beliefs.shared.current().contents.overrides
            let reduced = CapabilityResolver.putting(off: table.putOff, from: binding.capabilities) {
                CapabilityConfig.resolve(binding.surface, capability: $0.rawValue, overrides: overrides).override != nil
            }
            guard reduced != profile else { return false }
            controller.counts[at: rung].verdicts = table
            putOffProfile = reduced
            return true
        }

        func restore(_ state: VimState) {
            controller.state = state
        }

        /// About 600 ms from the command's start, as keys typed meanwhile wait behind it (LIN-2104).
        var pastRetryBudget: Bool { DispatchTime.now().uptimeNanoseconds - started > 600_000_000 }

        /// Under `AX.until`, so a step after the deadline is not run and a read is not answered; one already sent finishes.
        mutating func retrying<T>(_ body: (inout Host) -> T) -> T {
            AX.until(startedAt.addingTimeInterval(0.6)) { body(&self) }
        }

        func ring() {
            NSSound.beep()
        }

        func record(
            _ completed: RawMonitor.Completed, logical: LogicalPlan, planned: PhysicalPlanner.Planning,
            from before: VimState.Mode, reading: CommandLoop<Host>.Reading, executed: Bool, audit: Audit.Verdict?, compared: Bool,
            result: String?, passed: Strikes.Pass
        ) {
            Diag.command(
                epoch, seq,
                command: completed.command,
                from: before, to: controller.state.field.mode,
                plan: planned.plan,
                rejection: planned.rejection,
                bell: Controller.bellReason(logical),
                executed: executed,
                evidence: evidence,
                insertPayload: completed.insertPayload,
                emptyLines: reading.snapshot.valueGap,
                foldedLength: reading.snapshot.foldedLength,
                generated: generated
            )
            // After the record, as the republish a lesson causes re-enters the tracker.
            controller.learn(
                from: evidence, observed: reading.observed, on: binding, audit: audit, compared: compared, result: result,
                passed: passed, epoch: epoch, seq: seq
            )
        }

        // MARK: The audit after a command

        /// A command's snapshot, bounded so a slow field holds the keys behind it no longer; its samples are dropped, and its memo
        /// too unless `keeping`.
        func readForAudit(keeping: Bool) -> CommandLoop<Host>.AuditRead {
            let start = DispatchTime.now().uptimeNanoseconds
            let (reading, late) = AX.until(Date().addingTimeInterval(0.25)) {
                let reading = Snapshotter.snapshot(
                    of: binding.element, capabilities: profile, anchor: nil, cursor: controller.state.field.cursor,
                    adapter: binding.surface.adapter, model: binding.beliefs?.readModel ?? ReadModel(answer: .value),
                    sampling: controller.sampling, known: controller.document, facts: binding.facts
                )
                return (reading, AX.pastDeadline)
            }
            let read = CommandLoop<Host>.AuditRead(
                snapshot: late ? nil : reading.snapshot,
                milliseconds: Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000),
                document: reading.document == controller.document ? nil : reading.document?.origin
            )
            if keeping, !late { controller.document = reading.document }
            return read
        }

        func audited(
            _ audit: Audit, goal: Goal?, read: CommandLoop<Host>.AuditRead?, executed: Bool, repair: CommandLoop<Host>.CaretRepair?,
            retry: Capability?, undo: CommandLoop<Host>.Undo?, stay: CommandLoop<Host>.Stay?
        ) {
            Diag.audit(
                controller.tracker.epoch, seq, audit, goal: goal, milliseconds: read?.milliseconds, document: read?.document,
                executed: executed, retry: retry, undo: undo?.rawValue, stay: stay?.rawValue,
                repair: repair.map { ($0.audit, $0.held?.rawValue, $0.read?.milliseconds, $0.followed, $0.leftInsert) }
            )
        }

        func holdsStill(_ value: String) -> Bool {
            let until = Date().addingTimeInterval(0.06)
            while Date() < until, !AX.pastDeadline {
                Thread.sleep(forTimeInterval: 0.01)
                guard AX.value(of: binding.element) == value else { return false }
            }
            return true
        }

        /// Up to 250 ms, as `awaitUndo` waits for the `u` command's undo.
        func awaitValue(_ want: String, from: String) -> String? {
            let start = Date()
            return ValueWait.value(
                want, from: from, limit: 0.25, read: { AX.value(of: binding.element) },
                sleep: { Thread.sleep(forTimeInterval: 0.01) }, elapsed: { Date().timeIntervalSince(start) }
            )
        }

        /// Bounded as the audit's read is, since keys typed meanwhile wait behind it.
        func runRepair(_ plan: PhysicalPlan, paragraphs: Bool) -> Bool {
            AX.until(Date().addingTimeInterval(0.25)) {
                controller.executor.execute(
                    plan, on: binding.element, state: &controller.state, adapter: binding.surface.adapter, paragraphs: paragraphs,
                    keys: PhysicalPlanner.undoKeys, quiet: true
                )
            }
        }

        // MARK: The cleanup after a failed command

        /// In field offsets, through the markers in a text-content field, where a selected paragraph break is no caret.
        func selectionRead(paragraphs: Bool) -> CommandLoop<Host>.Selection? {
            guard paragraphs, let marked = Snapshotter.markedSelection(of: binding.element) else {
                return AX.selectedRange(of: binding.element).map {
                    CommandLoop.Selection(range: $0.location..<($0.location + $0.length), caret: $0.length == 0, marked: nil)
                }
            }
            return CommandLoop.Selection(range: marked.range, caret: marked.isCollapsed, marked: marked)
        }

        func side(of marked: AX.MarkedSelection) -> ParagraphBreaks.Side? {
            Snapshotter.paragraphSide(of: marked, upper: false, adapter: binding.surface.adapter)
        }

        func value() -> String? {
            AX.value(of: binding.element)
        }

        @discardableResult
        func runAside(_ plan: PhysicalPlan, paragraphs: Bool) -> Bool {
            controller.executor.execute(
                plan, on: binding.element, state: &controller.state, adapter: binding.surface.adapter, paragraphs: paragraphs
            )
        }

        /// Whether the selection reads as a caret within 100 ms: Chromium shows a write or key milliseconds after it is sent,
        /// and a command typed ahead would plan on the selection still shown (LIN-1931).
        func becomesCaret(paragraphs: Bool) -> Bool {
            let deadline = Date().addingTimeInterval(0.1)
            while let read = selectionRead(paragraphs: paragraphs) {
                if read.caret || Date() >= deadline { return read.caret }
                Thread.sleep(forTimeInterval: 0.003)
            }
            return false
        }

        // MARK: The landing after `u`

        func leftDuringLanding(_ completed: RawMonitor.Completed) -> Bool {
            // A click or another app during the landing refuses the command it held, whose writes no departure stops.
            if var destination = controller.executor.destination {
                let left = KeyDestinationReads.departure(of: &destination, readsActive: true)
                controller.executor.destination = destination
                if left != nil {
                    controller.drop(completed, seq, "undo-landing-left")
                    return true
                }
            }
            // The landing's keys can carry the caret into another field, as a block editor's ⌘↓ does.
            if !binding.isForced, !(controller.tracker.focusedField().map { CFEqual($0, binding.element) } ?? false) {
                NSSound.beep()
                controller.drop(completed, seq, "undo-landing-left")
                return true
            }
            return false
        }

        mutating func attemptLanding<T>(_ body: (inout Host) -> T) -> T {
            landingStart = Date()
            // A read may take the whole messaging timeout, and no key is handled meanwhile (LIN-2104).
            return AX.until(landingStart.addingTimeInterval(0.5)) { body(&self) }
        }

        var witness: Witness { Witness(sent: landingStart, element: binding.element) }

        func isField(of witness: Witness) -> Bool { CFEqual(witness.element, binding.element) }

        func awaitUndo(from value: String?) -> (shown: String?, waited: (polls: Int, milliseconds: Int)?) {
            // Chrome can apply ⌘Z after reads that follow it, and a read it cannot answer yet is no change (LIN-1980).
            var waited = 0
            var shown = AX.value(of: binding.element)
            while (shown ?? value) == value, waited < 25, !AX.pastDeadline {
                Thread.sleep(forTimeInterval: 0.01)
                waited += 1
                shown = AX.value(of: binding.element)
            }
            return (shown, (waited, Int(Date().timeIntervalSince(landingStart) * 1000)))
        }

        func awaitResumed(_ pending: CommandLoop<Host>.PendingUndo) -> String? {
            // An undo can show only after `u` gave up on it, while this key waited behind that `u`; half the time stays to land.
            let shownBy = min(pending.witness.sent.addingTimeInterval(1), landingStart.addingTimeInterval(0.25))
            var shown = AX.value(of: binding.element)
            var waited = 0
            while (shown ?? pending.value) == pending.value, Date() < shownBy, waited < 25 {
                Thread.sleep(forTimeInterval: 0.01)
                waited += 1
                shown = AX.value(of: binding.element)
            }
            return shown
        }

        /// Whether the caret read the same for 60 ms before `AX.until`'s deadline, longer than any gap measured between a route's
        /// keys landing (LIN-2104): a sign, not proof, that the keys a landing sent are handled; true where uvim reads no caret.
        func caretHolds() -> Bool {
            guard profile.has(.readCaret) else { return true }
            var (last, since) = (AX.selectedRange(of: binding.element), Date())
            while !AX.pastDeadline {
                Thread.sleep(forTimeInterval: 0.02)
                let now = AX.selectedRange(of: binding.element)
                if let now, let last, now.location == last.location, now.length == last.length {
                    if Date().timeIntervalSince(since) >= 0.06 { return true }
                } else {
                    since = Date()
                }
                last = now
            }
            return false
        }

        func snapshotAside() -> FieldSnapshot {
            Snapshotter.snapshot(
                of: binding.element, capabilities: profile, anchor: nil, cursor: controller.state.field.cursor,
                adapter: binding.surface.adapter, model: binding.beliefs?.readModel ?? ReadModel(answer: .value),
                sampling: controller.sampling, known: controller.document, facts: binding.facts
            ).snapshot
        }

        var pastDeadline: Bool { AX.pastDeadline }

        var readsRefused: Bool { AX.pastDeadline }

        func runLanding(_ plan: PhysicalPlan, paragraphs: Bool) -> (ran: Bool, departure: KeyDestination.Departure?) {
            let ran = controller.executor.execute(
                plan, on: binding.element, state: &controller.state, adapter: binding.surface.adapter, paragraphs: paragraphs,
                keys: PhysicalPlanner.undoKeys
            )
            return (ran, controller.executor.lastRun.departure)
        }

        var lastRun: Executor.RunEvidence { controller.executor.lastRun }

        func traceLanding(_ trace: CommandLoop<Host>.LandingTrace) {
            var evidence = trace.evidence
            if let left = trace.departure { evidence.departure = left }
            Diag.undoLanding(
                controller.tracker.epoch, seq, plan: trace.walk, executed: trace.executed, evidence: evidence,
                waited: trace.waited, lengths: trace.lengths, fallbacks: trace.fallbacks, route: trace.route
            )
        }
    }
}
