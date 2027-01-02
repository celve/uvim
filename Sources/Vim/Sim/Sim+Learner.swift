// The app's Vim framework links Core; `make test` builds Surface into the same module, where there is no Core to import.
#if canImport(Core)
import Core
#endif

// MARK: - The learner

public extension Sim {
    /// The Controller's learner for one field.
    struct Learner: Equatable, Sendable {
        public var store: BeliefStore
        public var rung: String
        public var versions: Versions
        public var chromium: Bool
        public var probed: CapabilityProfile
        /// The web origin the Controller's surface would name.
        public var origin: String?
        public var config: [Capability: ConfigChoice] = [:]
        public var sampling = OffsetsSampling()
        public var tally = Tally()
        /// The ways put off for this command and the session's strikes; the store is the kept reach.
        public var verdicts = Verdicts()
        public internal(set) var resolved: ResolvedBeliefs?
        /// What each snapshot's reads said.
        public internal(set) var evidence: [Evidence] = []
        public internal(set) var lessons: [Learning.Lesson] = []

        public init(
            store: BeliefStore = BeliefStore(), rung: String = "sim|role:AXTextArea", versions: Versions = Versions(app: "1"),
            chromium: Bool = false, probed: CapabilityProfile
        ) {
            self.store = store
            self.rung = rung
            self.versions = versions
            self.chromium = chromium
            self.probed = probed
            // A policy the profile leaves out is seeded off, as `nativeMotions` is everywhere.
            for policy in Capability.allCases where policy.species == .policy && !probed.has(policy) {
                config[policy] = ConfigChoice(seededOff: true)
            }
        }

        /// The offsets the Sim's engine starts a field with children at, as `EngineAdapter.startingOffsets` gives uvim's.
        public var start: OffsetsAnswer { chromium ? .textContent : .value }

        public var model: ReadModel { resolved?.readModel ?? ReadModel(answer: start) }
    }
}

extension Sim {
    /// The fake field's reads, which the learner observes here.
    mutating func read() -> (reads: FieldSnapshot.Reads, observed: Learning.Observation) {
        editorCaret = nil
        let (current, source) = learner.map { $0.model.reading(start: $0.start, children: hasChildren) }
            ?? (readModel, .start)
        let plain = readSelection
        var sampled = false
        var reads = FieldSnapshot.Reads(
            field: FieldReads(text: shownValue, plain: plain, selectedText: readSelectedText), length: fieldLength,
            webContent: webContent || self.reads != nil || emptyParagraphs, blocks: blocks
        )
        reads.roots = roots
        reads.proseMirror = listLines != nil && !quill
        if showsPlaceholder {
            // What the Snapshotter makes of a field its scan finds shows only generated text (LIN-1930).
            reads = FieldSnapshot.Reads(
                generatedOnly: FieldReads(text: shownValue, plain: plain, selectedText: readSelectedText), length: fieldLength,
                webContent: reads.webContent, blocks: blocks, markers: (markers || emptyParagraphs) && current != .value
            )
        } else if emptyParagraphs {
            let value = chromium.shown.value
            let text = chromium.shown.markers + (endsInTextlessLeaf ? "\u{FFFC}" : "")
            var memo: FieldDocument.Memo?
            let aligned = FieldSnapshot.Step.run(taking: { take($0, into: &reads, memo: &memo) }) {
                MarkerReads.aligning(value: value, range: plain, text: text, sides: reads.sides)
            }
            reads.field = FieldReads(text: value, plain: plain, selectedText: readSelectedText, markers: aligned.reads)
            reads.marked = plain
            reads.markerText = aligned.text
        } else {
            sampled = current == .value && source.observes && learner?.sampling.samples(text: text, plain: plain) == true
            if markers && (current != .value || sampled) { reads.field.markers = markerReads }
        }
        reads.editor = EditorFacts(classes: fieldClasses)
        if EditorFacts.isSlackComposer(editor: Surface.editor(classes: fieldClasses), origin: learner?.origin) {
            reads.editor.insert(.slackComposer)
        }
        if completes { reads.editor.insert(.spotlight) }
        let field = reads.field
        var observed = Learning.Observation(before: current, source: source)
        if var learner {
            observed = Learning.observe(field, before: current, source: source, newEngine: learner.model.newEngine)
            if sampled { learner.sampling.sampled(markers: markers, evidence: observed.evidence, text: text, plain: plain) }
            if let evidence = observed.evidence {
                learner.tally.count(evidence)
                learner.evidence.append(evidence)
            }
            self.learner = learner
        }
        return (reads, observed)
    }

    /// Answers a step's read from the fake field, as `Snapshotter` does over AX.
    func take(_ need: FieldSnapshot.Need, into reads: inout FieldSnapshot.Reads, memo: inout FieldDocument.Memo?) {
        switch need {
        case .side(let end):
            reads.sides.updateValue(chromium.side(end == .upper ? selection.upperBound : selection.lowerBound), forKey: end)
        case .emptyParagraph:
            reads.inEmptyParagraph = chromium.inEmptyParagraph(selection)
        case .document(let request, let why):
            let shown = chromium
            guard shown.lines != nil else {
                // Plain paragraphs are a tree Chrome 153 draws, walked as the runtime walks it.
                let fails = !findsEmptyParagraphs
                let recorder = Discovery.Recorder<ChromiumParagraphs.Node>(
                    budget: FieldDocument.readBudget, block: { fails ? nil : $0.read }, offset: { $1 ? $0.end : $0.start }
                )
                let tree = TreeReads(budget: FieldDocument.readBudget, block: recorder.block, offset: recorder.offset)
                let document = FieldDocument.walk(request, roots: { recorder.roots(shown.tree) }, tree: tree)
                memo = FieldDocument.Memo(
                    request: request, blocks: blocks, roots: roots, document: document, reads: recorder.reads, origin: .walked(why)
                )
                return
            }
            // Linear's blocks are what `ListLine` says its tree yields, not a tree.
            let document = FieldDocument.build(request, emptyParagraphs: { _ in
                (findsEmptyParagraphs ? shown.shown.found : nil, false)
            }, runs: { candidates in
                (findsUnreachable ? UnreachableLines.Found(
                    markers: shown.listMarkers.filter { marker in candidates.markers.contains { $0.lowerBound == marker.lowerBound } },
                    chips: shown.chips.filter { chip in
                        candidates.chips.contains { $0.lowerBound == chip.range.lowerBound && chip.range.upperBound <= $0.upperBound }
                    },
                    carets: shown.drawnCaret.map { candidates.carets.contains($0.offset) ? [$0] : [] } ?? [],
                    joins: shown.joins, controls: shown.controls, stops: shown.stops, tables: shown.tables,
                    editor: editor
                ) : nil, false)
            })
            memo = FieldDocument.Memo(request: request, blocks: blocks, roots: roots, document: document, origin: .walked(why))
        }
    }

    /// `AXValue`.
    var shownValue: String {
        if showsPlaceholder, let placeholder { return placeholder }
        return emptyParagraphs ? chromium.shown.value : text
    }

    /// `kAXNumberOfCharacters`: `AXValue`'s length.
    var fieldLength: Int { shownValue.utf16.count }

    /// The child count: a block per paragraph.
    var blocks: Int { hasChildren ? text.utf16.filter { $0 == 10 }.count + 1 : 0 }

    /// The roots by identity: a line whose block changes kind is a new root, though the text and the count stay.
    var roots: Int? {
        listLines.map { lines in
            var hasher = Hasher()
            hasher.combine(lines)
            return hasher.finalize()
        }
    }

    var chromium: ChromiumParagraphs {
        let caret = selection.isEmpty ? selection.lowerBound : nil
        let drawn = drawsLate && snapshotting ? nil
            : caret.flatMap { isCodeEdge($0, start: true) || isCodeEdge($0, start: false) ? $0 : nil }
        return ChromiumParagraphs(text: text, lines: listLines, caret: caret, drawn: drawn)
    }

    /// What the caret Linear draws adds to `fieldLength`, which a settle leaves out.
    var drawnLength: Int {
        let shown = chromium
        guard shown.drawnCaret != nil else { return 0 }
        return shown.shown.value.utf16.count
            - ChromiumParagraphs(text: text, lines: listLines, caret: selection.lowerBound).shown.value.utf16.count
    }

    /// The upper end's paragraph side from the Sim's own text, in every Chromium mode.
    var upperSide: ParagraphBreaks.Side? {
        reads != nil || markers || emptyParagraphs ? ChromiumParagraphs.side(selection.upperBound, in: text) : nil
    }

    var markerReads: MarkerReads {
        guard !showsPlaceholder else { return MarkerReads(breaks: ParagraphBreaks(), value: readSelection) }
        return MarkerReads(
            breaks: ParagraphBreaks(value: text, fieldText: text.filter { $0 != "\n" }), value: selection,
            textlessLeaves: endsInTextlessLeaf
        )
    }

    mutating func learn(
        from observed: Learning.Observation, audit: Audit.Verdict? = nil, compared: Bool = false, result: String? = nil,
        passed: Strikes.Pass = []
    ) {
        guard var learner else { return }
        let command = Learning.Command(
            observed: observed, run: stopped, passed: passed, missedRoute: missedRoute, departed: departure != nil,
            snapshotCounted: true, model: learner.model, rung: learner.rung, versions: learner.versions, audit: audit,
            compared: compared, result: result
        )
        var counts = Learning.Counts(tally: learner.tally, verdicts: learner.verdicts)
        let config = learner.config
        let outcome = Learning.learn(from: command, counts: &counts) { change in
            change(&learner.store, Provenance()) { config[$0]?.override != nil }
        }
        (learner.tally, learner.verdicts) = (counts.tally, counts.verdicts)
        if let started = commandProfile {
            (profile, commandProfile) = (started, nil)
        }
        guard case .learned(let lesson, _) = outcome else {
            self.learner = learner
            return
        }
        learner.lessons.append(lesson)
        self.learner = learner
        if lesson.republish { resolveBeliefs() }
    }

    mutating func resolveBeliefs() {
        guard var learner else { return }
        let resolved = learner.store.resolve(
            rungs: [learner.rung], rung: learner.rung, versions: learner.versions, start: learner.start,
            children: hasChildren, userPinsOffsets: learner.config[.readCaret]?.override != nil,
            editor: Surface.editor(classes: fieldClasses) != nil
        )
        learner.resolved = resolved
        profile = CapabilityResolver.resolve(probed: learner.probed, config: learner.config, beliefs: resolved).profile
        self.learner = learner
    }
}
