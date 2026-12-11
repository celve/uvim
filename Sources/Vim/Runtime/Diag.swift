import Core
import Foundation
import os

/// One line per command decision; no call sits on `InputHub`'s per-keystroke path.
enum Diag {
    static let bind = Logger(subsystem: Log.subsystem, category: "bind")
    static let cmd = Logger(subsystem: Log.subsystem, category: "cmd")
    static let settle = Logger(subsystem: Log.subsystem, category: "settle")
    static let learn = Logger(subsystem: Log.subsystem, category: "learn")
    static let gate = Logger(subsystem: Log.subsystem, category: "gate")
    static let audit = Logger(subsystem: Log.subsystem, category: "audit")

    /// Kept only for `isEnabled`, which `Logger` does not have.
    private static let cmdLevel = OSLog(subsystem: Log.subsystem, category: "cmd")
    private static let gateLevel = OSLog(subsystem: Log.subsystem, category: "gate")

    static let recordsTextKey = "recordText"

    /// Records field content; read once per process, so both edges need a relaunch.
    static let recordsText = UserDefaults.standard.bool(forKey: recordsTextKey)

    // MARK: - Binding

    /// `epoch` is the binding's identity; every line below carries it.
    static func bind(_ epoch: UInt64, _ transition: FocusTransition, _ binding: FocusTracker.Binding?) {
        guard let binding else {
            self.bind.log("e\(epoch, privacy: .public) unbound \(transition.traceName, privacy: .public)")
            return
        }
        var line = "e\(epoch) \(transition.traceName)"
        line += " forced=\(binding.isForced ? 1 : 0) overlay=\(binding.isOverlay ? 1 : 0)"
        // nil is the signal: the learner keys on this rung and needs one.
        line += " rung=\(binding.surface.roleRung ?? "nil")"
        line += " ver=\(binding.versions.app ?? "nil")"
        if let engine = binding.versions.engine {
            line += " engine=\(engine)"
        }
        if let report = binding.capabilityReport {
            line += " caps=\(report.traceGrid)"
        }
        if let beliefs = binding.beliefs {
            line += " offsets=\(beliefs.readModel.traceName)"
        }
        if binding.surface.engine == .chromium {
            line += " chromium=1"
        }
        if let editor = binding.surface.editor {
            line += " editor=\(editor)"
        }
        // The grid hides the read where a seed or the user answers first.
        if binding.enclosing != nil {
            line += " enclosed=1"
        }
        if recordsText, let identifier = binding.surface.identifier {
            line += " id=\(identifier)"
        }
        self.bind.log("\(line, privacy: .public)")
        for belief in binding.beliefs?.traceLines ?? [] {
            self.bind.log("e\(epoch, privacy: .public) \(belief, privacy: .public)")
        }
        if recordsText {
            self.bind.log("""
                TEXT RECORDING ON — to stop: defaults delete io.github.celve.uvim \
                \(recordsTextKey, privacy: .public), then RELAUNCH uvim (read once per process)
                """)
        }
    }

    // MARK: - Commands

    /// The anchor event — everything else joins to it through `e<epoch>.c<seq>`.
    static func command(
        _ epoch: UInt64, _ seq: UInt64,
        command: RawCommand,
        from before: VimState.Mode?, to after: VimState.Mode?,
        plan: PhysicalPlan,
        rejection: PhysicalPlanner.Rejection?,
        bell: LogicalStep.BellReason?,
        executed: Bool,
        evidence: Executor.RunEvidence,
        insertPayload: String?,
        emptyLines: Int = 0,
        foldedLength: Int = 0,
        generated: Int = 0
    ) {
        let anomalous = !executed
            || rejection != nil
            || bell != nil
            || evidence.failedCapability != nil
            || !evidence.settleFailures.isEmpty
            || evidence.departure != nil
        guard anomalous || cmdLevel.isEnabled(type: .debug) else { return }

        let tag = "e\(epoch).c\(seq)"
        var line = "\(tag) keys=\(command.traceKeys)"
        line += " mode=\(before.traceName)→\(after.traceName)"
        line += " steps=\(plan.traceShape.isEmpty ? "-" : plan.traceShape)"
        if let rejection {
            line += " reject=\(rejection.step.traceName)@\(rejection.index)"
        }
        if let bell {
            line += " bell=\(bell.traceName)"
        }
        if let abortedAt = evidence.abortedAt {
            line += " abort@\(abortedAt)"
        }
        if let departure = evidence.departure {
            line += " left=\(departure.rawValue)"
        }
        line += " ok=\(executed ? 1 : 0)"
        line += " fail=\(evidence.failedCapability?.traceName ?? "nil")"
        line += " settled=\((executed ? plan.ways : []).traceNames)"
        if emptyLines != 0 {
            line += " empty=\(emptyLines)"
        }
        if foldedLength != 0 {
            line += " folded=\(foldedLength)"
        }
        if generated != 0 {
            line += " generated=\(generated)"
        }
        if !evidence.learnedStops.isEmpty {
            line += " learned=" + evidence.learnedStops.map { "\($0.chord == .right ? "→" : "←")\($0.line)" }.joined(separator: ",")
        }
        if let insertPayload {
            line += recordsText ? " insert=\(insertPayload)" : " insert=(\(insertPayload.utf16.count))"
        }
        if anomalous || !evidence.learnedStops.isEmpty {
            cmd.log("\(line, privacy: .public)")
        } else {
            cmd.debug("\(line, privacy: .public)")
        }

        for failure in evidence.settleFailures {
            settleFailed(tag, failure)
        }
    }

    /// Every audited attempt at the default level, `met` included, so the classes can be counted where Debug is not kept; a
    /// `caretOff`'s repair adds the audit after the move and, where uvim's state took the caret as read, `state=read`; `retry`, the
    /// way put off before the command plans again; `stay`, why a failed attempt was the command's last.
    static func audit(
        _ epoch: UInt64, _ seq: UInt64, _ audit: Audit, goal: Goal?, milliseconds: Int?, document: Discovery.Origin?, executed: Bool,
        retry: Capability? = nil, undo: String? = nil, stay: String? = nil, repair: (audit: Audit?, held: String?, milliseconds: Int?, followed: Range<Int>?, leftInsert: Bool)? = nil
    ) {
        var line = "e\(epoch).c\(seq) audit \(audit.traceFields)"
        if let milliseconds { line += " ms=\(milliseconds)" }
        if let document { line += " \(document.traceField)" }
        if goal?.unsureLength == true { line += " unsure=length" }
        if !executed { line += " ran=0" }
        if let retry { line += " retry=\(retry.rawValue)" }
        if let undo { line += " undo=\(undo)" }
        if let stay { line += " stay=\(stay)" }
        if let repair {
            line += " " + Audit.repairFields(
                repair.audit, held: repair.held, milliseconds: repair.milliseconds, followed: repair.followed, leftInsert: repair.leftInsert
            )
        }
        self.audit.log("\(line, privacy: .public)")
    }

    /// The cursor move after `u`, or none where the undo put back no whole lines, joined to its command's line; `late` where
    /// the next command made it, and `pending=1` where it is left to the next command, with the `route` that one resumes at.
    static func undoLanding(
        _ epoch: UInt64, _ seq: UInt64, plan: PhysicalPlan?, executed: Bool, evidence: Executor.RunEvidence,
        waited: (polls: Int, milliseconds: Int)?, lengths: (Int, Int?), fallbacks: [PhysicalPlan], route: Int?
    ) {
        let tag = "e\(epoch).c\(seq)"
        let line = "\(tag) undo landing\(waited == nil ? " late" : "") steps=\(plan.map(\.traceShape) ?? "none") ok=\(executed ? 1 : 0)"
            + (waited.map { " waited=\($0.polls) ms=\($0.milliseconds)" } ?? "")
            + " len=\(lengths.0)→\(lengths.1.map(String.init) ?? "nil")"
            + (fallbacks.isEmpty ? "" : " fallback=" + fallbacks.map(\.traceShape).joined(separator: ","))
            + (evidence.departure.map { " left=\($0.rawValue)" } ?? "")
            + (route.map { " pending=1 route=\($0)" } ?? "")
        if executed, route == nil { cmd.debug("\(line, privacy: .public)") } else { cmd.log("\(line, privacy: .public)") }
        for failure in evidence.settleFailures {
            settleFailed(tag, failure)
        }
    }

    /// Includes the waits, which ring nothing and abort nothing.
    private static func settleFailed(_ tag: String, _ failure: Executor.SettleFailure) {
        var line = "\(tag) \(failure.hard ? "FAIL" : "wait")@\(failure.index)"
        line += " want \(failure.expectation.traceFields(text: recordsText))"
        let observed = Expectation(
            selection: failure.observedSelection, length: failure.observedLength,
            selectedText: failure.observedSelectedText
        )
        line += " got \(observed.traceFields(text: recordsText))"
        // A field that answered something else, versus one that would not answer.
        line += " answered=\(failure.answered ? 1 : 0)"
        line += " polls=\(failure.polls) ms=\(failure.milliseconds)"
        if let error = failure.writeError {
            line += " axerror=\(error)"
        }
        if !failure.misfit.isEmpty {
            line += " misfit=" + failure.misfit.map { "\($0.lowerBound)..\($0.upperBound)" }.joined(separator: ",")
        }
        if failure.retried { line += " hidden retried" }
        settle.log("\(line, privacy: .public)")
    }

    // MARK: - The learner

    static func learned(_ epoch: UInt64, _ seq: UInt64, _ lesson: Learning.Lesson, rung: String, versions: Versions) {
        for line in lesson.traceLines(rung: rung, versions: versions) {
            learn.log("e\(epoch, privacy: .public).c\(seq, privacy: .public) \(line, privacy: .public)")
        }
    }

    /// One line per item; only a settle that did not pass reaches the default level.
    static func evidence(_ epoch: UInt64, _ seq: UInt64, _ items: [Evidence]) {
        for item in items {
            if item.seen == .snapshot || item.outcome == .supports(nil) {
                learn.debug("e\(epoch, privacy: .public).c\(seq, privacy: .public) evidence \(item.traceFields, privacy: .public)")
            } else {
                learn.log("e\(epoch, privacy: .public).c\(seq, privacy: .public) evidence \(item.traceFields, privacy: .public)")
            }
        }
    }

    /// The beliefs file would not read or write; uvim applies the last version that read.
    static func beliefsFile(_ error: Error) {
        learn.error("beliefs-file \(String(describing: error), privacy: .public)")
    }

    /// Each reason is a way the probe-and-learn system can be silently inert.
    static func notLearned(_ epoch: UInt64, _ seq: UInt64, reason: String, _ items: [Evidence]) {
        for item in items {
            learn.log("""
                e\(epoch, privacy: .public).c\(seq, privacy: .public) skip=\(reason, privacy: .public) \
                q=\(item.question.rawValue, privacy: .public) why=\(item.why.rawValue, privacy: .public)
                """)
        }
    }

    // MARK: - The gate

    /// A repeat demotes: the keydown path re-resolves every 150ms and publishes nothing.
    static func denied(_ epoch: UInt64, _ gate: FieldProber.FieldGate, fresh: Bool, repeated: Bool) {
        // The repeat path is on the keydown cache: render nothing if unread.
        guard !repeated || gateLevel.isEnabled(type: .debug) else { return }
        let line = """
            e\(epoch) deny \(fresh ? "fresh" : "bound") \
            textual=\(gate.isTextual ? 1 : 0) secure=\(gate.isSecure ? 1 : 0) \
            enabled=\(gate.isEnabled ? 1 : 0) role=\(gate.role ?? "nil")
            """
        if repeated {
            self.gate.debug("\(line, privacy: .public)")
        } else {
            self.gate.log("\(line, privacy: .public)")
        }
    }

    /// A text's document walk: what each part found, or why it failed, which leaves the field on `AXValue`'s lines.
    static func document(_ epoch: UInt64, _ seq: UInt64, _ memo: FieldDocument.Memo) {
        let document = memo.document
        func failed(_ part: FieldDocument.Parts) -> String { document.exhausted.contains(part) ? "budget" : "read" }
        let empty = document.emptyParagraphs.map { "empty=\($0.count)" } ?? "empty-failed=\(failed(.emptyParagraphs))"
        let found = !memo.request.folds ? "" : document.found.map { " markers=\($0.markers.count) chips=\($0.chips.count)" }
            ?? " runs-failed=\(failed(.found))"
        let runs = Dictionary(grouping: document.runs) { run -> String in
            switch run.kind {
            case .text: "text"
            case .generated: "generated"
            case .atom: "atom"
            case .leaf: "leaf"
            case .stop: "stop"
            }
        }.map { "\($0.key)=\($0.value.count)" }.sorted().joined(separator: ",")
        gate.debug("""
            e\(epoch, privacy: .public).c\(seq, privacy: .public) document \(empty, privacy: .public)\(found, privacy: .public) \
            runs=\(runs, privacy: .public) reads=\(document.reads, privacy: .public) \(memo.origin.traceField, privacy: .public)
            """)
    }

    /// A completed command verify-before-run threw away; one form eats its final key.
    static func dropped(_ epoch: UInt64, _ seq: UInt64, command: RawCommand, reason: String) {
        cmd.log("""
            e\(epoch, privacy: .public).c\(seq, privacy: .public) \
            keys=\(command.traceKeys, privacy: .public) drop=\(reason, privacy: .public)
            """)
    }

    /// An engage key's reads with an input method selected, then what it did; only Normal mode stays at the debug level.
    static func engaged(
        _ epoch: UInt64, key: String, method: String, answers: [Composition], _ engaged: Composition.Engage, since start: UInt64
    ) {
        let milliseconds = (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        let line = """
            e\(epoch) ime key=\(key) method=\(method) read=\(answers.map(\.traceName).joined(separator: ",")) \
            do=\(engaged.traceName) ms=\(milliseconds)
            """
        if engaged == .normal {
            cmd.debug("\(line, privacy: .public)")
        } else {
            cmd.log("\(line, privacy: .public)")
        }
    }

    static func menuClosed(_ epoch: UInt64, held: Bool) {
        bind.log("e\(epoch, privacy: .public) menu closed held=\(held ? 1 : 0, privacy: .public)")
    }

    /// Every notification, activation and keydown resolve takes this exit without re-probing.
    static func shortCircuited(_ epoch: UInt64) {
        gate.debug("e\(epoch, privacy: .public) short-circuit same-element revalidate=0")
    }

    /// A hidden field standing in for a document AX cannot read, which uvim drives by keys alone (LIN-3459).
    static func standIn(_ walk: WebAreaWalk.Result) {
        gate.log("stand-in field: keys only \(walk.traceFields, privacy: .public)")
    }

    /// A web field's walk to its site; a miss keys the page with the app's own chrome.
    static func origin(_ epoch: UInt64, role: String?, walk: WebAreaWalk.Result) {
        let found = walk.origin != nil
        guard !found || gateLevel.isEnabled(type: .debug) else { return }
        let line = """
            e\(epoch) surface origin=\(walk.origin ?? "nil") web=1 \
            role=\(role ?? "nil") \(walk.traceFields)
            """
        if found {
            gate.debug("\(line, privacy: .public)")
        } else {
            gate.log("\(line, privacy: .public)")
        }
    }
}
