/// The command loop the runtime and the Sim share: what it remembers between commands, and the decisions it makes as it drives a
/// `CommandHost` through the field's reads, keys, waits and commits.
struct CommandLoop<Host: CommandHost> {
    /// The command that opened the current Insert session, recorded at its Esc.
    var openChange: (source: String, count: Int?, register: Register?, mutated: Bool)?

    /// What a `u` found where its landing did not finish in time, which the next command lands from first (LIN-2104).
    var pendingUndo: PendingUndo?

    /// The block cursor as it was last drawn, which a command that draws none leaves as it is.
    var drawn: Drawn?

    /// A selection a caret repair could not collapse, with the text it was read in: no command enters Insert mode over it
    /// while a command's read still shows it.
    var stranded: (selection: Range<Int>, text: String)?

    struct PendingUndo {
        /// The text `u` found, and the `AXValue` its command's snapshot read.
        let before: String
        let value: String?
        /// The button events when `u` ran, which a click since has moved.
        let clicks: UInt32
        let witness: Host.Witness
        /// The route the next attempt runs, and the selection the undo left, which tells the restored lines apart.
        var route: Int
        var near: Range<Int>?
    }

    /// Why a command or an engage key was refused, with a beep.
    enum Refusal {
        case composing(RawMonitor.Completed)
        case undoLanding(RawMonitor.Completed)
        /// Nothing read the letters an input method held as committed after ⌃[, so Insert mode stays.
        case uncommitted
        /// The command would enter Insert mode over a selection a caret repair could not collapse.
        case stranded(RawMonitor.Completed)
    }

    /// The field as a command's snapshot read it.
    struct Reading {
        let snapshot: FieldSnapshot
        let observed: Learning.Observation
        /// `AXValue` as read, which a later read compares with to tell the field changed.
        let value: String?
        /// The field may show only text its page generates (LIN-1930).
        let generated: Bool
    }

    /// A plan's run, as the host reports it.
    struct Ran {
        /// Whether every step ran, and where it stopped.
        let executed: Bool
        let abortedAt: Int?
        /// The stops its arrows met that it lacked.
        let learned: [Expectation.StopProbe]
        /// The write or key a failed settle refuted.
        let refuted: Capability?
        /// A quiet run would have rung.
        let heldBell: Bool
        /// The focus left during it, so its keys may have gone to another field.
        let departed: Bool
        /// The paragraph edge the settle that refuted `refuted` missed at.
        var edge: Expectation.Edge? = nil
    }

    /// A block cursor uvim drew.
    struct Drawn {
        /// Where it shows, in field offsets, which `VimState.Field.cursor` can miss after an edit.
        let block: Range<Int>
        /// The button events before it was drawn, nil once the app got a key: while they stand, the user has selected nothing.
        var clicks: UInt32?
    }

    /// One attempt at a command: the field it planned on, its plan and run, and its audit, read and caret repair where it had one.
    struct Attempt {
        let reading: Reading
        let planned: PhysicalPlanner.Planning
        let ran: Ran
        let audit: Audit?
        let read: AuditRead?
        let repair: CaretRepair?

        /// Where the block cursor it drew shows, in field offsets: as read after an edit, else as planned; nil where it drew none.
        var block: Range<Int>? {
            guard ran.executed && planned.block != nil || repair?.followed?.isEmpty == false else { return nil }
            guard let after = repair?.read?.snapshot ?? read?.snapshot, let shown = after.selection, !shown.isEmpty else {
                return planned.block
            }
            return after.breaks?.fieldRange(shown) ?? shown
        }

        /// The audit's class once the caret repair is done: `met` where a read after the repair found the goal's caret.
        var outcome: Audit.Verdict? {
            guard audit?.verdict == .caretOff, let repair, let want = planned.goal?.selection else { return audit?.verdict }
            return repair.audit?.verdict == .met || repair.followed == want ? .met : .caretOff
        }
    }

    /// What an attempt that changed no text leads to.
    enum Round {
        /// Nothing put off: the attempt is the command's last, for `why` where it failed.
        case stays(Stay)
        /// A way put off, but the field could not be put back where the command began, or the time ran out doing it.
        case putOff(Stay)
        /// A way put off and the field put back, read again for the next attempt.
        case again(Capability, Reading)

        /// Why a failed attempt is the command's last.
        var stay: Stay? {
            switch self {
            case .stays(let why): return why
            case .putOff(let why): return why
            case .again: return nil
            }
        }
    }

    /// Why the loop did not go round after a failed attempt, which the audit line names.
    enum Stay: String {
        /// The command made its attempts already.
        case attempts
        /// The focus left during the run.
        case left
        /// The command spent the time its attempts may take.
        case budget
        /// The read after the run answered no selection, or the read after putting the field back none.
        case unread
        /// `Verdicts.blame` names no way the attempt acted by, as for ⌫ or typing on a caret.
        case blameless
        /// A `textOff` began on neither a caret nor a Visual selection, so nothing says where to put it back.
        case noCaret = "no-caret"
        /// The text before the command, or the attempt's, went unanswered, so no undo can be checked.
        case unanswered
        /// `AXValue` did not read the attempt's text throughout the hold: it moved, or a read went unanswered.
        case unsteady
        /// `Learn` keeps the way on: the field has no beliefs or rung, the way is off already, the attempt failed as the one
        /// before it did, the user set it, or the profile is the same without it.
        case refused
        /// The ⌘Z step did not run to its end, as past the command's deadline or with the focus gone.
        case undoInterrupted = "undo-interrupted"
        /// ⌘Z ran and did not bring the text the command began with back.
        case unrestored
        /// No move puts the caret back where the command began, as across an unconfirmed web field's break.
        case unplaced
        /// The read after putting the field back answered a selection elsewhere.
        case misplaced
    }

    /// What an undo of a `textOff` attempt did to the field.
    enum Undo: String {
        /// ⌘Z brought the text the command began with back.
        case restored
        /// ⌘Z took more, so ⇧⌘Z returned it and the attempt's inserted run was deleted by keys, which brought it back.
        case redone
        /// The text the command began with did not come back, so nothing more is done to it.
        case unrestored
    }

    /// The field read again after a command's run, for its audit; `snapshot` is nil where the read ran out of time.
    struct AuditRead {
        let snapshot: FieldSnapshot?
        let milliseconds: Int
        /// How the read came by its document where the last command's memo did not hold: walked again, or replayed across an edit.
        let document: Discovery.Origin?
    }

    /// The caret move after a `caretOff`, and what uvim's state took from the field where the caret still read elsewhere.
    struct CaretRepair {
        /// Why no move was made; nil where one was.
        enum Held: String {
            /// A web field's offsets answer is not confirmed, and a break comes before a caret the command started, planned or ended with.
            case offsets
            /// The goal is a selection, or Visual mode holds one.
            case selection
            /// The move was rejected, or would press more keys than a repair may.
            case plan
        }

        let held: Held?
        /// The audit after the move, and its read; nil where no move was made.
        let audit: Audit?
        let read: AuditRead?
        /// The caret as read that uvim's cursor or insert start now holds; nil where it holds the goal's.
        let followed: Range<Int>?
        /// Insert mode ended on a selection the move could not collapse, which typing would replace.
        var leftInsert = false
    }

    /// A selection read outside a plan, through the markers where `marked` holds them.
    struct Selection {
        let range: Range<Int>
        let caret: Bool
        let marked: Host.Marked?
    }

    /// One attempt at a landing after `u`, for the host's recorder.
    struct LandingTrace {
        /// The walk to Vim's place where this attempt ran it, and whether it ran to its end.
        var walk: PhysicalPlan?
        var executed = true
        /// The walk's run, or where the attempt ran none, the last run before it.
        var evidence: Host.RunRecord
        var fallbacks: [PhysicalPlan] = []
        var departure: KeyDestination.Departure?
        let waited: (polls: Int, milliseconds: Int)?
        let lengths: (before: Int, after: Int?)
        /// The route the next attempt runs; nil where this one finished.
        var route: Int?
    }
}

/// What the loop runs a command against, where the runtime and the Sim differ: the field's reads and keys, the waits that time
/// them, the commits and the records.
protocol CommandHost {
    /// A selection's read through the markers, which tell its paragraph side.
    associatedtype Marked
    /// What a pending landing keeps of the field and moment `u` ran in.
    associatedtype Witness
    /// A plan's run, as the host records it.
    associatedtype RunRecord

    var loop: CommandLoop<Self> { get set }
    var state: VimState { get }
    var profile: CapabilityProfile { get }
    /// The session's button presses and releases, which a click moves.
    var buttonEvents: UInt32 { get }

    mutating func commit(_ effect: VimEffect)
    mutating func refuse(_ reason: CommandLoop<Self>.Refusal)

    /// What an engage key does where an input method is selected, which may hold letters pending; nil where none is.
    mutating func engage(_ token: String) -> Composition.Engage?
    /// The engage key goes to the app, whose input method cancels the letters the Insert log cannot say.
    mutating func passToInputMethod()
    /// The read of the letters an input method holds pending; nil where none is selected.
    var compositionRead: (() -> Composition)? { get }

    /// Runs `body` with the command's keys going to the field's process, and only while the focus stays.
    mutating func postingKeys<T>(_ body: (inout Self) -> T) -> T
    /// The field as it reads for a command, Visual mode's `anchor` with it.
    mutating func snapshot(anchor: Int?) -> CommandLoop<Self>.Reading
    /// The optional routes to plan without.
    func missedRoutes(under offsets: OffsetsAnswer) -> Set<Route>
    /// Stops this field's arrows met beyond its tree's, which the plans after them press once more for.
    var learnedStops: LearnedStops { get set }
    /// Runs a command's plan, holding back its bell where `quiet`.
    mutating func execute(_ plan: PhysicalPlan, paragraphs: Bool, generated: Bool, quiet: Bool) -> CommandLoop<Self>.Ran
    /// Records the command and learns from its last attempt's run and audit, once the loop is done with it; `compared` where that
    /// attempt ran with every way the command put off off and `result` the text it left, and `passed` the ways of an attempt that
    /// met its goal.
    mutating func record(
        _ completed: RawMonitor.Completed, logical: LogicalPlan, planned: PhysicalPlanner.Planning, from before: VimState.Mode,
        reading: CommandLoop<Self>.Reading, executed: Bool, audit: Audit.Verdict?, compared: Bool, result: String?,
        passed: Strikes.Pass
    )
    /// Records an attempt the loop goes round after, which teaches nothing: `Learn` judged its way already.
    mutating func recordAttempt(
        _ completed: RawMonitor.Completed, planned: PhysicalPlanner.Planning, from before: VimState.Mode, to after: VimState.Mode,
        executed: Bool
    )
    /// Puts `way` off for the rest of the command, where `Learn` judges it may after `audit`, whose attempt left `result`: whether
    /// the profile changed.
    mutating func putOff(_ way: Capability, after audit: Audit, result: String?, edge: Expectation.Edge?) -> Bool
    /// Puts uvim's state back to the command's checkpoint.
    mutating func restore(_ state: VimState)
    /// The command has spent the time its attempts may take.
    var pastRetryBudget: Bool { mutating get }
    /// The bell a quiet last attempt held back.
    mutating func ring()
    /// Runs the work a retry adds, putting the field back and the attempt after, within what is left of the command's time.
    mutating func retrying<T>(_ body: (inout Self) -> T) -> T

    /// The field as it reads after a command, for its audit: it teaches nothing, and keeps its document for the next command
    /// only where `keeping`.
    mutating func readForAudit(keeping: Bool) -> CommandLoop<Self>.AuditRead
    /// Records what the audit found; `read` is nil where the goal predicted nothing to read for, `retry` the way put off where
    /// the loop goes round, `undo` what undoing the attempt did, and `stay` why a failed attempt is the command's last.
    mutating func audited(
        _ audit: Audit, goal: Goal?, read: CommandLoop<Self>.AuditRead?, executed: Bool, repair: CommandLoop<Self>.CaretRepair?,
        retry: Capability?, undo: CommandLoop<Self>.Undo?, stay: CommandLoop<Self>.Stay?
    )
    /// Whether `AXValue` reads `value` for about 60 ms, a sign the field has shown all of an edit before it is undone.
    mutating func holdsStill(_ value: String) -> Bool
    /// The `AXValue` once it reads `want`, or reads the same other text than `from` twice running, or once waiting for it is over;
    /// nil where it went unanswered.
    mutating func awaitValue(_ want: String, from: String) -> String?
    /// Runs a caret move after a command, ringing nothing where it fails: whether every step ran.
    @discardableResult mutating func runRepair(_ plan: PhysicalPlan, paragraphs: Bool) -> Bool

    /// The selection as it reads now, in field offsets; nil where it went unanswered.
    mutating func selectionRead(paragraphs: Bool) -> CommandLoop<Self>.Selection?
    mutating func side(of marked: Marked) -> ParagraphBreaks.Side?
    /// `AXValue` as it reads now.
    mutating func value() -> String?
    /// The field as it reads now, outside a command.
    mutating func snapshotAside() -> FieldSnapshot
    /// Runs a plan that cleans up after the command's: whether every step ran.
    @discardableResult mutating func runAside(_ plan: PhysicalPlan, paragraphs: Bool) -> Bool
    /// Whether the selection reads as a caret, in the time the field takes to show one.
    mutating func becomesCaret(paragraphs: Bool) -> Bool

    /// Whether the focus left during a resumed landing, which refuses the command it held.
    mutating func leftDuringLanding(_ completed: RawMonitor.Completed) -> Bool
    /// Runs `body` as one landing attempt, within the deadline that bounds it.
    mutating func attemptLanding<T>(_ body: (inout Self) -> T) -> T
    var witness: Witness { get }
    func isField(of witness: Witness) -> Bool
    /// The `AXValue` once it shows the `u` command's undo, or once waiting for it is over; nil where it went unanswered.
    mutating func awaitUndo(from value: String?) -> (shown: String?, waited: (polls: Int, milliseconds: Int)?)
    /// The `AXValue` once it shows an undo that showed late, or once waiting for it is over; nil where it went unanswered.
    mutating func awaitResumed(_ pending: CommandLoop<Self>.PendingUndo) -> String?
    /// Whether the caret reads the same for a while, a sign that keys an earlier attempt sent are handled.
    mutating func caretHolds() -> Bool
    /// The deadline has passed, so no landing plan starts.
    var pastDeadline: Bool { get }
    /// A read made now answers nothing.
    var readsRefused: Bool { get }
    /// Runs a landing plan, pressing at most `PhysicalPlanner.undoKeys` keys: whether it ran to its end, and why the focus left.
    mutating func runLanding(_ plan: PhysicalPlan, paragraphs: Bool) -> (ran: Bool, departure: KeyDestination.Departure?)
    var lastRun: RunRecord { get }
    mutating func traceLanding(_ trace: CommandLoop<Self>.LandingTrace)
}

// MARK: - A command

extension CommandLoop {
    /// Takes the block cursor off before a click or key that may move the focus, as a web page answers a selection written after
    /// that by taking the focus back. The button events may count the `press` it is for already.
    static func clearCursor(paragraphs: Bool, press: Bool = false, host: inout Host) {
        guard host.state.field.cursor != nil, let read = host.selectionRead(paragraphs: paragraphs) else { return }
        // The user has clicked elsewhere in the field, so their caret stays and no block is left to take off.
        guard !read.caret else { return host.commit(.setCursor(nil)) }
        // Another selection is the user's, unless nobody has clicked and the app got no key: then an edit of someone else's moved it.
        let clicks = host.loop.drawn?.clicks, isUntouched = clicks == host.buttonEvents || press && clicks == host.buttonEvents &- 1
        guard read.range == host.loop.drawn?.block || isUntouched else {
            return host.commit(.setCursor(nil))
        }
        // Where it shows, since an edit moves the paragraphs that uvim's own offsets go by.
        guard host.profile.has(.writeSelection) else { return }
        host.runAside(PhysicalPlan(.setSelection(read.range.lowerBound..<read.range.lowerBound)), paragraphs: paragraphs)
        // One that still shows stays in the state, for the rebind to take off.
        if host.becomesCaret(paragraphs: paragraphs) { host.commit(.setCursor(nil)) }
    }

    /// An engage key in Insert mode, which an input method holding letters pending may take (#69): nil where Normal mode follows,
    /// else whether uvim takes the key.
    static func engage(_ token: String, host: inout Host) -> Bool? {
        switch host.engage(token) {
        case .normal?, nil:
            return nil
        case .passThrough?:
            host.passToInputMethod()
            return false
        case .refuse?:
            host.refuse(.uncommitted)
            return true
        }
    }

    /// A completed command, run unless letters an input method holds pending, or a landing after `u` it waits behind, refuse it;
    /// whether it ran.
    @discardableResult
    static func command(_ completed: RawMonitor.Completed, mode: RawMonitor.Mode, host: inout Host) -> Bool {
        // Pending letters take the field's keys and selection, so a command would misfire and teach uvim wrong.
        if mode != .insert, let read = host.compositionRead, !Composition.runs(completed.command, read: read) {
            host.refuse(.composing(completed))
            return false
        }
        return host.postingKeys { host in
            guard landsPending(completed, host: &host) else { return false }
            return run(completed, host: &host)
        }
    }

    /// Plans a command against the field as it reads now and runs it, again from the start where an attempt changed no text and
    /// `Learn` puts its way off; then the cleanup where the last attempt failed, the bookkeeping for `.`, the landing after `u`, and
    /// last the host's record and lesson; whether it ran.
    @discardableResult
    static func run(_ completed: RawMonitor.Completed, host: inout Host) -> Bool {
        let clicks = host.buttonEvents
        let command = completed.command
        let logical = LogicalPlanner.plan(command, state: host.state)
        var anchor: Int?
        var visual = false
        if case .visual(let context) = host.state.field.mode {
            (anchor, visual) = (context.anchor, true)
        }
        var reading = host.snapshot(anchor: anchor)
        if let stranded = host.loop.stranded {
            // Only a read that answers shows the selection gone; one that does not still may have it.
            if let selection = reading.snapshot.selection, let text = reading.snapshot.text,
               selection != stranded.selection || text != stranded.text {
                host.loop.stranded = nil
            } else if logical.steps.contains(where: { $0 == .setMode(.insert) || $0 == .setMode(.replace) }) {
                let paragraphs = reading.snapshot.breaks != nil
                // ← only on a selection a read shows now, since one placed since would move.
                guard let now = host.selectionRead(paragraphs: paragraphs) else {
                    host.refuse(.stranded(completed))
                    return false
                }
                if !now.caret {
                    host.runRepair(PhysicalPlanner.collapse(stranded.selection, misread: true, profile: host.profile), paragraphs: paragraphs)
                    guard host.becomesCaret(paragraphs: paragraphs) else {
                        host.refuse(.stranded(completed))
                        return false
                    }
                    host.commit(.setCursor(nil))
                    reading = host.snapshot(anchor: anchor)
                }
                host.loop.stranded = nil
            }
        }
        let before = host.state.field.mode
        let (checkpoint, start) = (host.state, reading)
        var count = 1
        var attempt = Self.attempt(logical, reading: reading, visual: visual, quiet: true, comparing: false, host: &host)
        var ended = host.state.field.mode
        // Whether the last attempt ran with every way put off so far off, and the class that put the last way off.
        var compared = false
        var putOff: Audit.Verdict?
        // The text the attempt that put the last way off left, which a second way giving the same is the app's own behaviour.
        var putOffText: String?
        var undo: Undo?
        var ways: Set<Capability> = []
        while let audit = attempt.audit {
            if putOff != nil { compared = true }
            undo = nil
            let round = count < Verdicts.attempts
                ? goRound(
                    after: audit, attempt: attempt, start: start, checkpoint: checkpoint, anchor: anchor, visual: visual,
                    undo: &undo, host: &host
                )
                : .stays(.attempts)
            var retry: (way: Capability, reading: Reading)?
            if case .again(let way, let next) = round { retry = (way, next) }
            host.audited(
                audit, goal: attempt.planned.goal, read: attempt.read, executed: attempt.ran.executed, repair: attempt.repair,
                retry: retry?.way, undo: undo,
                stay: Audit.failures.contains(audit.verdict) ? round.stay : nil
            )
            if case .stays = round { break }
            (putOff, putOffText, compared) = (audit.verdict, attempt.read?.snapshot?.text, false)
            guard let retry else { break }
            host.recordAttempt(completed, planned: attempt.planned, from: before, to: ended, executed: attempt.ran.executed)
            count += 1
            ways.insert(retry.way)
            attempt = host.retrying { [ways] host in
                Self.attempt(
                    logical, reading: retry.reading, visual: visual, quiet: true, comparing: true, putOff: ways, host: &host
                )
            }
            ended = host.state.field.mode
        }
        reading = attempt.reading
        if let block = attempt.block { host.loop.drawn = Drawn(block: block, clicks: clicks) }
        let (planned, ran) = (attempt.planned, attempt.ran)
        let physical = planned.plan
        let outcome = attempt.outcome
        // After the cleanup and the bookkeeping, on both paths, so the republish a lesson causes happens as `run` unwinds.
        defer {
            host.record(
                completed, logical: logical, planned: planned, from: before, reading: reading, executed: ran.executed,
                audit: outcome, compared: compared, result: attempt.read?.snapshot?.text,
                passed: outcome == .met || attempt.audit == nil && ran.executed ? physical.pass : []
            )
        }
        // Two ways that left the same text are the field's own behaviour, kept without a beep.
        let agreed = compared && outcome == .textOff && putOff == .textOff && attempt.read?.snapshot?.text == putOffText
        let failed = undo != nil || outcome.map(Audit.failures.contains) == true
        guard ran.executed, !failed else {
            let asBefore = takeAsIs(attempt, checkpoint: checkpoint, undo: undo, host: &host)
            // A failure rings once: the bell a guard held, or else the one a failure the loop could not go round has.
            if !agreed, ran.heldBell || asBefore != nil { host.ring() }
            // `RawMonitor` drained the payload it will never offer again.
            if let payload = completed.insertPayload, !host.state.field.mode.isInserting {
                closeInsertSession(payload, lossless: completed.insertPayloadIsLossless, host: &host)
            }
            recordChange(
                for: command, from: before, mutated: physical.mutatesText, aborted: !ran.executed || asBefore != nil, host: &host
            )
            return true
        }
        if ran.heldBell { host.ring() }

        if let payload = completed.insertPayload {
            closeInsertSession(payload, lossless: completed.insertPayloadIsLossless, host: &host)
        }

        recordChange(for: command, from: before, mutated: physical.mutatesText, host: &host)
        if logical.steps.contains(.history(.undo)), let text = reading.snapshot.text {
            landUndo(from: text, value: reading.value, host: &host)
        }
        return true
    }

    /// Plans the command against `reading` and runs it, holding its bell back where `quiet`; then the audit where the plan changed
    /// text, undid or redid, or failed, or where `comparing` it with an attempt that put a way off, and the caret repair where only
    /// the caret is off.
    static func attempt(
        _ logical: LogicalPlan, reading: Reading, visual: Bool, quiet: Bool, comparing: Bool, putOff: Set<Capability> = [],
        host: inout Host
    ) -> Attempt {
        let snapshot = reading.snapshot
        let planned = PhysicalPlanner.planning(
            logical, snapshot: snapshot, missed: host.missedRoutes(under: reading.observed.after), visual: visual,
            learned: host.learnedStops, putOff: putOff
        )
        let physical = planned.plan
        let ran = host.execute(physical, paragraphs: snapshot.breaks != nil, generated: reading.generated, quiet: quiet)
        host.learnedStops.learn(ran.learned, in: snapshot.text)
        // Before any cleanup touches the field. Undo and redo post ⌘Z and ⇧⌘Z, which `mutatesText` leaves out for `.`.
        let history = logical.steps.contains { if case .history = $0 { return true } else { return false } }
        guard planned.rejection == nil, physical.mutatesText || history || !ran.executed || comparing else {
            return Attempt(reading: reading, planned: planned, ran: ran, audit: nil, read: nil, repair: nil)
        }
        // A goal planned on a model that failed to build compares with no read, so none is paid for.
        let read = planned.goal?.text == nil || snapshot.incomplete ? nil : host.readForAudit(keeping: ran.executed)
        let audit = Audit.classify(before: snapshot, goal: planned.goal, after: read?.snapshot)
        var repair: CaretRepair?
        if ran.executed, audit.verdict == .caretOff, let goal = planned.goal, let after = read?.snapshot {
            repair = repairCaret(goal: goal, before: snapshot, after: after, reading: reading, host: &host)
        }
        return Attempt(reading: reading, planned: planned, ran: ran, audit: audit, read: read, repair: repair)
    }

    /// After a failed attempt, puts its way off where `Learn` judges it may and that changes the profile, then puts the field
    /// back where the command began under the command's deadline, so the command plans again: the caret where the text is as it
    /// was, and first an undo, verified, where it is not. A start that was a selection the user made is put back only where the
    /// attempt, or its undo, left it as it was.
    static func goRound(
        after audit: Audit, attempt: Attempt, start: Reading, checkpoint: VimState, anchor: Int?, visual: Bool, undo: inout Undo?,
        host: inout Host
    ) -> Round {
        let ran = attempt.ran
        guard !ran.departed else { return .stays(.left) }
        guard !host.pastRetryBudget else { return .stays(.budget) }
        guard let got = audit.got else { return .stays(.unread) }
        guard let way = Verdicts.blame(
            audit, plan: attempt.planned.plan, refuted: ran.refuted, abortedAt: ran.abortedAt,
            written: visual && host.profile.has(.writeSelection)
        ) else { return .stays(.blameless) }
        let field = start.snapshot
        let caret = field.cursor?.lowerBound ?? field.selection.flatMap { $0.isEmpty ? $0.lowerBound : nil }
        // Step 2's rule: an unconfirmed web field's offsets past a break are not acted on, so only counts along a line are.
        let unconfirmed = field.webContent && field.breaks == nil && attempt.reading.observed.source == .start
        let result = attempt.read?.snapshot?.text
        let edge = way == ran.refuted ? ran.edge : nil
        if audit.verdict == .textOff {
            // Only text read before the command says an undo brought it back, and only a field that holds still is undone.
            // The hold spends time, so the budget is asked again before anything is put off or undone.
            guard caret != nil || visual else { return .stays(.noCaret) }
            guard let value = start.value, let shown = host.value() else { return .stays(.unanswered) }
            guard host.holdsStill(shown) else { return .stays(.unsteady) }
            guard !host.pastRetryBudget else { return .stays(.budget) }
            guard host.putOff(way, after: audit, result: result, edge: edge) else { return .stays(.refused) }
            let (undone, completed) = undoAttempt(to: value, from: shown, start: field, host: &host)
            undo = undone
            guard completed else { return .putOff(.undoInterrupted) }
            guard undone != .unrestored else { return .putOff(.unrestored) }
            return host.retrying { host in
                host.restore(checkpoint)
                let now = host.snapshotAside()
                guard let selection = now.selection else { return .putOff(.unread) }
                // A Visual selection the undo did not give back is written again, as Step 2 acts on offsets: before any break,
                // where a web field's offsets are unconfirmed.
                let actsOn = field.selection.map { range in
                    !unconfirmed || field.text.map { !$0.utf16.prefix(range.upperBound + 1).contains(10) } == true
                }
                let along = selection == field.selection ? PhysicalPlan(steps: [])
                    : caret.map { putBack(from: selection, to: $0, in: field.text) }
                        ?? (actsOn == true ? field.selection.flatMap { PhysicalPlanner.reselect($0, in: now) } : nil)
                guard along != nil || caret != nil && !unconfirmed else { return .putOff(.unplaced) }
                return placeBack(
                    from: selection, along: along, caret: caret, way: way, start: field, attempt: attempt, anchor: anchor,
                    host: &host
                )
            }
        }
        let along = got == field.selection ? PhysicalPlan(steps: []) : caret.flatMap { putBack(from: got, to: $0, in: field.text) }
        guard along != nil || (caret != nil && !unconfirmed) else { return .stays(.unplaced) }
        guard host.putOff(way, after: audit, result: result, edge: edge) else { return .stays(.refused) }
        host.restore(checkpoint)
        return host.retrying { host in
            placeBack(from: got, along: along, caret: caret, way: way, start: field, attempt: attempt, anchor: anchor, host: &host)
        }
    }

    /// Moves the caret from `got` back to `caret`, where the command began, by `along` or else a planned move, or for a selection
    /// start by `along` alone, and reads the field for the next attempt, which runs where the read shows it back and the budget lasts.
    static func placeBack(
        from got: Range<Int>, along: PhysicalPlan?, caret: Int?, way: Capability, start: FieldSnapshot, attempt: Attempt,
        anchor: Int?, host: inout Host
    ) -> Round {
        var at = start.selection
        if let caret, got != start.selection {
            // The block cursor is drawn again by the next attempt's plan, from the caret.
            if host.state.field.cursor != nil { host.commit(.setCursor(nil)) }
            guard let back = along ?? move(to: caret, from: attempt.reading, host: &host) else { return .putOff(.unplaced) }
            host.runRepair(shown(back, at: caret..<caret, in: start), paragraphs: start.breaks != nil)
            at = caret..<caret
        } else if got != start.selection {
            guard let along else { return .putOff(.unplaced) }
            host.runRepair(shown(along, at: at, in: start), paragraphs: start.breaks != nil)
        }
        var reading = host.snapshot(anchor: anchor)
        // Putting the field back spends time too, so the budget is asked again before the next attempt.
        guard var read = reading.snapshot.selection else { return .putOff(.unread) }
        // Slack can drop a ← after a selection write (LIN-3846), so a caret the keys left short moves on once from its read.
        if read != at, let caret, at == caret..<caret, got != start.selection,
           let on = putBack(from: read, to: caret, in: start.text), !on.steps.isEmpty {
            host.runRepair(shown(on, at: at, in: start), paragraphs: start.breaks != nil)
            reading = host.snapshot(anchor: anchor)
            guard let again = reading.snapshot.selection else { return .putOff(.unread) }
            read = again
        }
        guard read == at else { return .putOff(.misplaced) }
        guard !host.pastRetryBudget else { return .putOff(.budget) }
        return .again(way, reading)
    }

    /// `plan`, then a wait for the field to show `at` where it presses keys, which Chromium shows late (LIN-3922).
    static func shown(_ plan: PhysicalPlan, at: Range<Int>?, in field: FieldSnapshot) -> PhysicalPlan {
        guard let at, PhysicalPlanner.presses(plan.steps) else { return plan }
        var shown = Expectation(selection: field.breaks?.fieldRange(at) ?? at)
        shown.wait = true
        return PhysicalPlan(steps: plan.steps + [.settle(shown)])
    }

    /// ⌘Z under the command's deadline, then a wait for `value`, the text the command began with; where the undo took more or
    /// less, ⇧⌘Z and a wait for `shown`, the attempt's text, then that attempt's one inserted run deleted by keys and the same wait
    /// (LIN-3277). Once ⌘Z is sent the rest runs on its own bounds, as the deadline's refused reads would hide an undo that took
    /// more and leave the user's earlier edits undone; `completed` where the ⌘Z step ran to its end.
    static func undoAttempt(to value: String, from shown: String, start: FieldSnapshot, host: inout Host) -> (Undo, completed: Bool) {
        let paragraphs = start.breaks != nil
        guard host.retrying({ host in host.runRepair(PhysicalPlan(steps: [.press(.undo, count: 1)]), paragraphs: paragraphs) }) else {
            return (.unrestored, false)
        }
        let undone = host.awaitValue(value, from: shown)
        if undone == value { return (.restored, true) }
        // An undo that did nothing, or no answer, leaves text no step after it could account for.
        guard let undone, undone != shown else { return (.unrestored, true) }
        host.runRepair(PhysicalPlan(steps: [.press(.redo, count: 1)]), paragraphs: paragraphs)
        guard host.awaitValue(shown, from: undone) == shown,
              let removal = PhysicalPlanner.removeInsertion(from: host.snapshotAside(), leaving: start) else { return (.unrestored, true) }
        host.runRepair(removal, paragraphs: paragraphs)
        return (host.awaitValue(value, from: shown) == value ? .redone : .unrestored, true)
    }

    /// A move to `caret` across lines, planned on the field as it reads now without the ways put off; nil where none plans within
    /// a repair's keys, as in a field read only around the caret.
    static func move(to caret: Int, from reading: Reading, host: inout Host) -> PhysicalPlan? {
        let plan = PhysicalPlanner.planning(
            LogicalPlan(steps: [.moveCaret(.offset(caret))]), snapshot: host.snapshotAside(),
            missed: host.missedRoutes(under: reading.observed.after), learned: host.learnedStops
        )
        let presses = plan.plan.steps.reduce(0) { if case .press(_, let count) = $1 { $0 + count } else { $0 } }
        return plan.rejection == nil && presses <= PhysicalPlanner.undoKeys ? plan.plan : nil
    }

    /// ← to the start of the selection an attempt left, then an arrow per character to `caret`: counts on one line, which need no
    /// offset a web field's breaks could have moved (LIN-1533); nil where a line break lies between or it takes too many keys.
    static func putBack(from got: Range<Int>, to caret: Int, in text: String?) -> PhysicalPlan? {
        guard let units = text.map({ Array($0.utf16) }) else { return nil }
        let span = min(got.lowerBound, caret)..<max(got.lowerBound, caret)
        guard span.upperBound <= units.count, !units[span].contains(10) else { return nil }
        let characters = String(decoding: units[span], as: UTF16.self).count
        guard characters < PhysicalPlanner.undoKeys else { return nil }
        var steps: [PhysicalStep] = got.isEmpty ? [] : [.press(.left, count: 1)]
        if characters > 0 { steps.append(.press(caret > got.lowerBound ? .right : .left, count: characters)) }
        return PhysicalPlan(steps: steps)
    }

    /// Moves a caret the field put off the goal's to the goal's and audits once; where it still reads elsewhere, uvim's cursor
    /// or insert start takes the caret as read, so the next command plans from where the field is.
    static func repairCaret(goal: Goal, before: FieldSnapshot, after: FieldSnapshot, reading: Reading, host: inout Host) -> CaretRepair {
        var visual = false
        if case .visual = host.state.field.mode { visual = true }
        guard !visual, let want = goal.selection, want.isEmpty, let read = after.selection else {
            return CaretRepair(held: .selection, audit: nil, read: nil, followed: nil)
        }
        // Chromium counts a caret without the breaks before it (LIN-1533), so a web field whose answer is unconfirmed gives an
        // offset uvim can act on only before its first break, where the caret just past that break cannot read the same, and
        // only with the carets the command started and planned at there too. Every read used here holds the goal's text.
        let unconfirmed = after.webContent && after.breaks == nil && reading.observed.source == .start
        func breaks(_ text: String?, _ offset: Int?) -> Int? { offset.flatMap { at in text.map { $0.utf16.prefix(at + 1).count { $0 == 10 } } } }
        let started = [breaks(before.text, before.selection?.lowerBound), breaks(goal.text, want.lowerBound)]
        func actsOn(_ range: Range<Int>) -> Bool {
            !unconfirmed || (started + [breaks(goal.text, range.upperBound)]).allSatisfy { $0 == 0 }
        }
        var held: CaretRepair.Held? = actsOn(read) ? nil : .offsets
        var moved: (audit: Audit, read: AuditRead)?
        if held == nil {
            let move = LogicalPlan(steps: [.moveCaret(.offset(want.lowerBound))] + (goal.cursor == nil ? [] : [.renderCursor]))
            let planned = PhysicalPlanner.planning(
                move, snapshot: after, missed: host.missedRoutes(under: reading.observed.after), learned: host.learnedStops
            )
            let presses = planned.plan.steps.reduce(0) { if case .press(_, let count) = $1 { $0 + count } else { $0 } }
            if planned.rejection == nil, presses <= PhysicalPlanner.undoKeys {
                host.runRepair(planned.plan, paragraphs: after.breaks != nil)
                let read = host.readForAudit(keeping: true)
                moved = (Audit.classify(before: before, goal: goal, after: read.snapshot), read)
            } else {
                held = .plan
            }
        }
        var repair = CaretRepair(held: held, audit: moved?.audit, read: moved?.read, followed: nil)
        // Only a read with the goal's text says where the caret is in the offsets uvim's state holds.
        let paragraphs = after.breaks != nil
        let inserting = host.state.field.mode.isInserting
        if let moved, moved.audit.verdict == .unreadable, !read.isEmpty {
            // The move may have collapsed the selection read before it: only a caret read says so, and no ← presses blind.
            guard !host.becomesCaret(paragraphs: paragraphs) else { return repair }
            if inserting { leaveInsert(&repair, host: &host) }
            if let text = goal.text { host.loop.stranded = (read, text) }
            return repair
        }
        var last: FieldSnapshot? = after
        if let moved { last = moved.audit.verdict == .caretOff ? moved.read.snapshot : nil }
        guard var caret = last?.selection else { return repair }
        if !caret.isEmpty {
            // ← collapses a selection whatever its offsets read; only a read after it says where the caret went.
            host.runRepair(PhysicalPlanner.collapse(caret, misread: true, profile: host.profile), paragraphs: paragraphs)
            let collapsed = host.becomesCaret(paragraphs: paragraphs)
            let now = host.readForAudit(keeping: true).snapshot
            guard let selection = now?.selection, now?.text == goal.text else {
                // A caret shown but not placed teaches nothing; a selection not shown gone is still the one read before.
                guard !collapsed else { return repair }
                if inserting { leaveInsert(&repair, host: &host) }
                if let text = goal.text { host.loop.stranded = (caret, text) }
                return repair
            }
            caret = selection
            if !collapsed || !caret.isEmpty {
                if inserting { leaveInsert(&repair, host: &host) }
                if let text = goal.text { host.loop.stranded = (caret, text) }
                // Where its offsets hold, the next command collapses it as it does the block cursor, if its own read shows it.
                guard actsOn(caret) else { return repair }
                host.commit(.setCursor(caret))
                return CaretRepair(held: held, audit: moved?.audit, read: moved?.read, followed: caret, leftInsert: repair.leftInsert)
            }
        }
        guard actsOn(caret) else { return repair }
        host.commit(inserting ? .setInsertStart(caret.lowerBound) : .setCursor(nil))
        return CaretRepair(held: held, audit: moved?.audit, read: moved?.read, followed: caret)
    }

    /// As after an aborted run: the edit stands, and Insert mode does not type over a selection it cannot collapse.
    private static func leaveInsert(_ repair: inout CaretRepair, host: inout Host) {
        host.commit(.setMode(.normal))
        repair.leftInsert = true
    }

    /// Takes the field as the last attempt left it, where the loop did not go round from a failure or the run stopped. After a
    /// failure, uvim's state is the checkpoint's with only the plan's mode changes, as after a run that stopped before its edit,
    /// since the plan's registers and `.` say what the audit found did not happen; a selection the field shows is collapsed,
    /// Insert mode staying only where typing would replace the operand still selected; where the text is off, uvim's caret follows
    /// the one read. Whether the text read as before, nil where only a guard stopped the run.
    @discardableResult
    static func takeAsIs(_ attempt: Attempt, checkpoint: VimState, undo: Undo?, host: inout Host) -> Bool? {
        let (planned, ran, reading) = (attempt.planned, attempt.ran, attempt.reading)
        let paragraphs = reading.snapshot.breaks != nil
        let outcome = attempt.outcome
        let asBefore = undo == .restored || undo == .redone || outcome == .noEffect || outcome == .selectionOff
        let textOff = !asBefore && (undo == .unrestored || outcome == .textOff)
        if asBefore || textOff {
            host.restore(checkpoint)
            for case .commit(let effect) in planned.plan.steps where effect.survivesAbort { host.commit(effect) }
        }
        // The guard that stopped the run found other text selected than the plan meant, so the mode it asked for goes too.
        if let at = ran.abortedAt, planned.plan.steps.indices.contains(at), case .settle(let guarded) = planned.plan.steps[at],
           guarded.selectedText != nil {
            if let read = host.selectionRead(paragraphs: paragraphs), !read.caret {
                host.runAside(
                    PhysicalPlanner.collapse(read.range, misread: true, toEnd: planned.collapsesToEnd, profile: host.profile),
                    paragraphs: paragraphs
                )
                _ = host.becomesCaret(paragraphs: paragraphs)
            }
            if host.state.field.mode.isInserting { host.commit(.setMode(checkpoint.field.mode.nonVisual)) }
        } else if !collapseShown(operand: planned.operand, toEnd: planned.collapsesToEnd, reading: reading, host: &host),
                  host.state.field.mode.isInserting {
            // A selection that could not be collapsed is one the app would type over.
            host.commit(.setMode(checkpoint.field.mode.nonVisual))
        }
        if textOff, let read = host.selectionRead(paragraphs: paragraphs), read.caret {
            host.commit(host.state.field.mode.isInserting ? .setInsertStart(read.range.lowerBound) : .setCursor(nil))
        }
        return asBefore ? true : textOff ? false : nil
    }

    /// Collapses a selection the field shows, and reports whether the field is safe to type into.
    private static func collapseShown(operand: Range<Int>?, toEnd: Bool, reading: Reading, host: inout Host) -> Bool {
        let paragraphs = reading.snapshot.breaks != nil
        // Unknown is not empty: a settle can fail *because* the read went dark.
        guard let read = host.selectionRead(paragraphs: paragraphs) else { return false }
        guard !read.caret else { return true }
        // Still the operand: the app's own editor substitutes on the first keystroke.
        if host.state.field.mode.isInserting, read.range == operand { return true }
        var side: ParagraphBreaks.Side?
        var snapshot: FieldSnapshot?
        if let marked = read.marked {
            side = host.side(of: marked)
            // An edit, or a caret Linear drew or took away, leaves the run's snapshot describing other text.
            snapshot = host.value() == reading.value ? reading.snapshot : host.snapshotAside()
        }
        let collapse = PhysicalPlanner.collapse(
            read.range, side: side, paragraphs: paragraphs, snapshot: snapshot, toEnd: toEnd, profile: host.profile
        )
        let settled = host.runAside(collapse, paragraphs: paragraphs)
        // Keys the field ignored fail their settle, and a write lane then writes the start as it was read.
        if !settled, host.profile.has(.writeSelection) {
            let asRead = PhysicalPlanner.collapse(read.range, paragraphs: paragraphs, profile: host.profile)
            host.runAside(asRead, paragraphs: paragraphs)
        }
        // The write that stranded this may be the one that lies, so confirm.
        return host.becomesCaret(paragraphs: paragraphs)
    }
}

// MARK: - The bookkeeping for `.`

extension CommandLoop {
    /// Fold a just-ended Insert session into the dot memories.
    static func closeInsertSession(_ payload: String, lossless: Bool, host: inout Host) {
        if !payload.isEmpty {
            host.commit(.setLastInsert(payload))
        }
        guard let change = host.loop.openChange else { return }
        host.loop.openChange = nil
        guard lossless else {
            host.commit(.setLastChange(.unreplayable))
            return
        }
        // An empty session is still a change if its entry mutated (`ciw`, `o`).
        guard change.mutated || !payload.isEmpty else { return }
        host.commit(.setLastChange(VimState.ChangeMemory(
            body: change.source,
            count: change.count,
            register: change.register,
            insert: payload
        )))
    }

    /// Records a mutating command as `lastChange`, or opens a body if it entered Insert.
    static func recordChange(
        for command: RawCommand, from before: VimState.Mode, mutated: Bool, aborted: Bool = false, host: inout Host
    ) {
        if case .repeat = command.intent { return }   // `.` must not overwrite what it replays
        // An aborted plan mutated nothing, whatever its steps intended.
        let changed = mutated && !aborted
        if case .visual = before {
            // Visual keys name a selection `.` cannot rebuild.
            if changed || host.state.field.mode.isInserting {
                host.commit(.setLastChange(.unreplayable))
            }
            return
        }
        if host.state.field.mode.isInserting {
            if host.loop.openChange == nil {
                host.loop.openChange = (command.source, command.count, command.register, changed)
            }
            return
        }
        guard changed else { return }
        host.commit(.setLastChange(VimState.ChangeMemory(
            body: command.source,
            count: command.count,
            register: command.register
        )))
    }
}

// MARK: - The landing after `u`

extension CommandLoop {
    /// Puts the cursor on the lines `u` put back, as Vim does, from the field as the undo left it, or leaves that to the next
    /// command where the field has not shown them in time; `value` is the `AXValue` the `u` command's snapshot read.
    static func landUndo(from before: String, value: String?, host: inout Host) {
        host.attemptLanding { host in
            // Counted before the landing, so a click during it drops what it leaves.
            let clicks = host.buttonEvents
            let (shown, waited) = host.awaitUndo(from: value)
            // A field that left the last read unanswered would leave a snapshot unanswered too.
            guard shown != nil else {
                host.loop.pendingUndo = PendingUndo(
                    before: before, value: value, clicks: clicks, witness: host.witness, route: 0, near: nil
                )
                return host.traceLanding(LandingTrace(
                    evidence: host.lastRun, waited: waited, lengths: (before.utf16.count, nil), route: 0
                ))
            }
            let landed = landRestoredLines(after: before, changed: shown != value, waited: waited, host: &host)
            if !landed.finished {
                host.loop.pendingUndo = PendingUndo(
                    before: before, value: value, clicks: clicks, witness: host.witness, route: landed.route, near: landed.near
                )
            }
        }
    }

    /// The landing a `u` left, before the next command plans: false where that command must not run, as the landing still cannot
    /// finish or the focus left during it.
    static func landsPending(_ completed: RawMonitor.Completed, host: inout Host) -> Bool {
        let resumed = host.loop.pendingUndo != nil
        // No command plans on the line above lines an undo put back while their landing cannot finish.
        guard landPendingUndo(host: &host) else {
            host.refuse(.undoLanding(completed))
            return false
        }
        return !resumed || !host.leftDuringLanding(completed)
    }

    /// The landing a `u` left to this command, before it plans, its keys going where the command's will; false where it still
    /// cannot finish.
    static func landPendingUndo(host: inout Host) -> Bool {
        guard let pending = host.loop.pendingUndo else { return true }
        // A click, or another field, leaves the caret somewhere the undo did not put it.
        guard host.isField(of: pending.witness), pending.clicks == host.buttonEvents else {
            host.loop.pendingUndo = nil
            return true
        }
        let landed = host.attemptLanding { host in
            guard host.awaitResumed(pending) != nil else { return (finished: false, route: pending.route, near: pending.near) }
            return landRestoredLines(
                after: pending.before, changed: true, waited: nil, resumed: (pending.route, pending.near), host: &host
            )
        }
        if landed.finished {
            host.loop.pendingUndo = nil
        } else {
            host.loop.pendingUndo?.route = landed.route
            host.loop.pendingUndo?.near = landed.near
        }
        return landed.finished
    }

    /// Lands on the lines an undo put back since `before` by its routes in turn, from `resumed`, where a pending landing stopped:
    /// the walk to Vim's place, then for lines that end the text the two fallbacks, each pressing at most `undoKeys` keys. Finished
    /// where the walk lands, a fresh read shows the cursor on those lines, every route ran its course without bringing it nearer,
    /// or the field shows no such lines although it has `changed`; otherwise the result's `route` is the one the next attempt runs,
    /// and `near` the selection that told those lines apart.
    static func landRestoredLines(
        after before: String, changed: Bool, waited: (polls: Int, milliseconds: Int)?,
        resumed: (route: Int, near: Range<Int>?)? = nil, host: inout Host
    ) -> (finished: Bool, route: Int, near: Range<Int>?) {
        // Only a read that answered the text and, in a field whose caret uvim reads, the caret decides anything.
        func answered(_ field: FieldSnapshot) -> Bool {
            field.text != nil && !host.readsRefused && (field.selection != nil || !field.capabilities.has(.readCaret))
        }
        // Keys an earlier attempt sent can still be on their way; a caret holding still is taken as where they leave it.
        let still = resumed == nil || host.caretHolds()
        let after = host.snapshotAside()
        // Equal lines are told apart by the selection the undo left, which a landing's keys have since moved.
        let near = resumed?.near ?? after.selection
        let found = still && answered(after) ? PhysicalPlanner.undoLanding(before: before, snapshot: after, near: near) : nil
        func distance(_ field: FieldSnapshot) -> Int? {
            guard let found, let at = field.selection?.lowerBound else { return nil }
            if at < found.lines.lowerBound { return found.lines.lowerBound - at }
            return found.ending == nil ? max(0, at - found.lines.upperBound + 1) : 0
        }
        // A resumed landing can find the cursor on the lines already, where the app showed its last keys late.
        var finished = found == nil ? still && answered(after) && changed : resumed != nil && distance(after) == 0
        var (field, route, routes) = (after, resumed?.route ?? 0, found?.ending == nil ? 1 : 3)
        var trace = LandingTrace(
            evidence: host.lastRun, waited: waited, lengths: (before.utf16.count, after.text?.utf16.count), route: nil
        )
        while let found, !finished, route < routes, !host.pastDeadline {
            guard let plan = route == 0 ? found.plan
                    : PhysicalPlanner.undoFallback(onto: found.lines, snapshot: field, selecting: route == 2) else {
                route += 1
                continue
            }
            let clicks = host.buttonEvents
            let ran = host.runLanding(plan, paragraphs: field.breaks != nil)
            if ran.ran, let cursor = host.state.field.cursor {
                host.loop.drawn = Drawn(block: field.breaks?.fieldRange(cursor) ?? cursor, clicks: clicks)
            }
            if route == 0 {
                (trace.walk, trace.executed, trace.evidence) = (plan, ran.ran, host.lastRun)
            } else {
                trace.fallbacks.append(plan)
            }
            // The focus leaving ends the landing as it ends a command, and a click or another field would drop it anyway.
            if let left = ran.departure {
                (trace.departure, finished) = (left, true)
                break
            }
            // The walk's checks put the cursor on Vim's place, and where no caret reads nothing can confirm more, as in #64.
            if route == 0, ran.ran || field.selection == nil {
                finished = true
                break
            }
            guard host.caretHolds() else { break }
            let now = host.snapshotAside()
            guard answered(now), let from = distance(field), let to = distance(now) else { break }
            field = now
            // Nearer, the same route again at the next attempt; no nearer, the next route now.
            if to == 0 { finished = true } else if to < from { break } else { route += 1 }
        }
        // Every route ran its course without bringing the cursor nearer, as #64's fallbacks could fail.
        if found != nil, route >= routes { finished = true }
        trace.route = finished ? nil : route
        host.traceLanding(trace)
        return (finished, route, found == nil ? resumed?.near : near)
    }
}
