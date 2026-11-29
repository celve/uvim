/// One concrete executable action. This is the machine code of the engine:
/// offsets, chords, pasteboard transactions, and state commits — nothing
/// symbolic left. The executor runs steps in order; a failed `settle` ends the
/// run, and only the residency commits behind it still land.
public enum PhysicalStep: Equatable, Sendable {
    /// AX: set the selected range (UTF-16 units; an empty range is the caret).
    case setSelection(Range<Int>)

    /// AX: replace the selection with literal text; `""` deletes it.
    case replaceSelection(String)

    /// Post a chord `count` times.
    case press(Chord, count: Int)

    /// Type text as synthesized keystrokes (replaces any selection).
    case typeText(String)

    /// Post ⌘X — the field cuts its selection to the pasteboard, which IS
    /// the register (see `TextPayload.pasteboard`). Fire-and-forget:
    /// nothing read back, nothing waited on, silence on failure.
    case clipboardCut

    /// Post ⌘C — copy without mutating. Fire-and-forget, as above.
    case clipboardCopy

    /// Paste text on a `PasteboardLoan`; `nil` pastes the user's pasteboard as-is (`+`, `*`, markers).
    case clipboardInsert(String?)

    /// AX: read the selected text into the slot without touching anything.
    case captureSelectedText(into: CaptureSlot)

    /// Wait for the field to converge on the planner's prediction; on timeout,
    /// ring and end the run, sparing only residency. Follows an **AX write** —
    /// non-convergence means the write silently didn't take.
    case settle(Expectation)

    /// The best-effort twin of `settle`, following a **blind** action
    /// (synthesized keys). It polls the same way — so a later step that reads
    /// AX state still sees the action land — but on timeout it **proceeds**
    /// rather than aborting, and never rings. A blind action's exact result
    /// was never ours to guarantee, so a mismatch is not a failure: it must
    /// not take down the mode change that follows a blind `ciw`/`o`/`s`.
    case softSettle(Expectation)

    /// Hand an effect to the reducer (capture slots resolved to literals).
    case commit(VimEffect)

    /// Signal invalidity; changes nothing. A plan that cannot be realized
    /// in this field is exactly `[.bell]`.
    case bell
}

public extension PhysicalStep {
    /// Whether executing this step changes the field's text content. Sole
    /// consumer: dot-worthiness — the runtime records a change body only
    /// for plans that mutate.
    var mutatesText: Bool {
        switch self {
        case .replaceSelection, .typeText, .clipboardInsert, .clipboardCut:
            return true
        case .press(let chord, _):
            return chord.mutatesText
        case .setSelection, .clipboardCopy, .captureSelectedText, .settle, .softSettle, .commit, .bell:
            return false
        }
    }
}

// MARK: - Chords

/// A symbolic keystroke. Keycodes are the runtime's business; the pure
/// layer never speaks hardware.
public struct Chord: Equatable, Hashable, Sendable {
    public let key: Key
    public let modifiers: Modifiers

    public init(_ key: Key, _ modifiers: Modifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }

    public var shifted: Chord {
        Chord(key, modifiers.union(.shift))
    }

    /// Typed keys mutate; ⌘-shortcuts do not — deliberately, so undo is not
    /// a "change" for dot purposes. Paste always goes through
    /// `clipboardInsert`, never a bare chord.
    public var mutatesText: Bool {
        switch key {
        case .delete, .forwardDelete, .enter:
            return true
        case .character:
            return modifiers.subtracting(.shift).isEmpty
        case .arrowLeft, .arrowRight, .arrowUp, .arrowDown, .pageUp, .pageDown, .escape:
            return false
        }
    }
}

public enum Key: Equatable, Hashable, Sendable {
    case arrowLeft
    case arrowRight
    case arrowUp
    case arrowDown
    case pageUp
    case pageDown
    case delete
    case forwardDelete
    case enter
    case escape
    case character(Character)
}

public struct Modifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let shift = Modifiers(rawValue: 1 << 0)
    public static let option = Modifiers(rawValue: 1 << 1)
    public static let command = Modifiers(rawValue: 1 << 2)
    public static let control = Modifiers(rawValue: 1 << 3)
}

/// The Cocoa navigation vocabulary the planner speaks.
public extension Chord {
    static let left = Chord(.arrowLeft)
    static let right = Chord(.arrowRight)
    static let up = Chord(.arrowUp)
    static let down = Chord(.arrowDown)
    static let wordLeft = Chord(.arrowLeft, [.option])
    static let wordRight = Chord(.arrowRight, [.option])
    static let lineStart = Chord(.arrowLeft, [.command])
    static let lineEnd = Chord(.arrowRight, [.command])
    static let documentStart = Chord(.arrowUp, [.command])
    static let documentEnd = Chord(.arrowDown, [.command])
    static let selectLeft = Chord(.arrowLeft, [.shift])
    static let selectRight = Chord(.arrowRight, [.shift])
    static let selectDown = Chord(.arrowDown, [.shift])
    static let selectWordRight = Chord(.arrowRight, [.shift, .option])
    static let selectWordLeft = Chord(.arrowLeft, [.shift, .option])
    /// Cocoa: `moveBackward:` + `moveToBeginningOfParagraph:`, and the forward pair.
    static let paragraphBackward = Chord(.arrowUp, [.option])
    static let paragraphForward = Chord(.arrowDown, [.option])
    /// `pageUp:`/`pageDown:` carry the caret; bare PgUp/PgDn only scroll.
    static let pageBackward = Chord(.pageUp, [.option])
    static let pageForward = Chord(.pageDown, [.option])
    static let selectLineEnd = Chord(.arrowRight, [.shift, .command])
    static let paragraphStart = Chord(.character("a"), [.control])
    static let paragraphEnd = Chord(.character("e"), [.control])
    static let selectAll = Chord(.character("a"), [.command])
    static let deleteBack = Chord(.delete)
    static let undo = Chord(.character("z"), [.command])
    static let redo = Chord(.character("z"), [.command, .shift])
}

// MARK: - Expectations

/// A way with fewer presses to a landing that counting reaches without it, so one miss sends plans back to counting (LIN-1686).
public enum Route: String, CaseIterable, Hashable, Sendable {
    /// ⌃A or ⇧⌃A, then arrows from the line's start.
    case lineStart = "line-start"
    /// ⌃E or ⇧⌃E, then arrows from the line's end.
    case lineEnd = "line-end"
    /// ⇧← from the caret across a selection that ends there.
    case selectBack = "select-back"
}

/// Where a settle expects the selection: a prediction, or a relation to a read for keys the app lands.
public enum Landing: Equatable, Sendable {
    case exact(Range<Int>)
    case caretAfter(Int, strict: Bool)
    case caretBefore(Int, strict: Bool)
    case caretWithin(ClosedRange<Int>)
    /// The span between two kept carets (`Expectation.keeps`).
    case between(Int, Int)

    public func matches(_ observed: Range<Int>) -> Bool {
        switch self {
        case .exact(let range):
            return observed == range
        case .caretAfter(let offset, let strict):
            return observed.isEmpty && (strict ? observed.lowerBound > offset : observed.lowerBound >= offset)
        case .caretBefore(let offset, let strict):
            return observed.isEmpty && (strict ? observed.lowerBound < offset : observed.lowerBound <= offset)
        case .caretWithin(let range):
            return observed.isEmpty && range.contains(observed.lowerBound)
        case .between:
            return false
        }
    }
}

/// The planner's prediction of the field after a step, checked by the
/// settle engine. Fields are optional in the shape of what is readable.
public struct Expectation: Equatable, Sendable {
    /// In field offsets, while `length` counts `AXValue`.
    public let landing: Landing?
    public let length: Int?

    /// The boundary side the upper end must settle on, which only a marker read can tell.
    public let edge: Edge?

    public enum Edge: Equatable, Sendable {
        case paragraphEnd
        case paragraphStart
    }

    /// `AXSelectedText`: offsets alone pass a selection Chromium read shifted (LIN-1533), its text does not.
    public let selectedText: String?

    /// The native key this settle checks.
    public var blame: Blame?

    /// The widest selection `landing` may read.
    public var longest: Int?

    /// Slot for this settle's caret, for a later `.between`.
    public var keeps: Int?

    /// Where a `.between` span must lie.
    public var within: Range<Int>?

    /// The optional route this settle checks, which a miss ends.
    public var route: Route?

    /// The keys before this settle finish the selection write before them, so it checks that write.
    public var checksWrite = false

    /// The selection the ⌫ before this soft settle deletes, which the field still reads if the key did nothing.
    public var deletes: Range<Int>?

    /// The length the field had before that ⌫, where a settle there would have read one.
    public var lengthBefore: Int?

    /// The selection's length the typing before this settle replaced, which a field that kept it reads on top of `length`.
    public var typedOver: Int?

    /// That selection was an AX write, so the settle judges `typeOver`.
    public var typedOverWrite = false

    /// Runs of field text the model holds as unreachable, either end of which is the same place (LIN-2370).
    public var equivalences: [Equivalence] = []

    /// The exact landing's upper end touches a generated paragraph break and has no `edge` to say which paragraph's it is.
    public var onBreak = false

    /// The arrow that crossed one line boundary just before, where a ProseMirror stop the tree does not show may hold the caret.
    public var stop: StopProbe?

    public struct StopProbe: Equatable, Sendable {
        public let chord: Chord
        /// The model offset of the line a stop it lands on comes before.
        public let line: Int

        public init(chord: Chord, line: Int) {
            self.chord = chord
            self.line = line
        }

        /// The stop `chord` is one more press of, once it lands on one.
        public var learned: Linear.Stop { .learned(rightward: chord == .right) }
    }

    /// Field text no caret reaches, such as a list marker the page draws.
    public struct Equivalence: Equatable, Sendable {
        public let run: Range<Int>
        /// The run follows a generated break, so its lower end is the paragraph before's end too, and joins only where `edge`
        /// means the start side.
        public let afterBreak: Bool

        public init(run: Range<Int>, afterBreak: Bool) {
            self.run = run
            self.afterBreak = afterBreak
        }
    }

    /// The longest field text a misfit lies across: a list marker and its space, as Chromium draws `10. `.
    public static let misfitReach = 6

    /// Demotes `capability` for `unmoved`, a `leavesCaret` key's selection, a `selects` key's caret, or `offTarget` landings.
    public struct Blame: Equatable, Sendable {
        public let capability: Capability
        public let unmoved: [Range<Int>]
        public let leavesCaret: Bool
        /// A ⇧ key planned to select: a caret after it is its failure, whatever the field's lines.
        public let selects: Bool
        /// A landing anywhere but the prediction is the key's too, where the field's lines are the model's.
        public let offTarget: Bool
        /// Failures left unblamed on purpose, logged as neutral evidence.
        public let exemptions: [Exemption]

        public init(
            capability: Capability, unmoved: [Range<Int>], leavesCaret: Bool = false, selects: Bool = false,
            offTarget: Bool = false, exemptions: [Exemption] = []
        ) {
            self.capability = capability
            self.unmoved = unmoved
            self.leavesCaret = leavesCaret
            self.selects = selects
            self.offTarget = offTarget
            self.exemptions = exemptions
        }
    }

    /// A failure left unblamed: staying at `unmoved`, landing elsewhere with `offTarget`, or any with `all`.
    public struct Exemption: Equatable, Sendable {
        public enum Reason: Equatable, Sendable {
            /// One Chromium paragraph can be several `AXValue` lines (a mention chip).
            case paragraphLines
            /// `AXValue` can leave an empty paragraph out, so a key from one can seem to do nothing.
            case emptyParagraph
            /// Raw reads in web content cannot tell a key that did nothing (LIN-1564).
            case webContent
        }

        public let reason: Reason
        public let unmoved: [Range<Int>]
        public let offTarget: Bool
        public let all: Bool

        public init(_ reason: Reason, unmoved: [Range<Int>] = [], offTarget: Bool = false, all: Bool = false) {
            self.reason = reason
            self.unmoved = unmoved
            self.offTarget = offTarget
            self.all = all
        }
    }

    public init(selection: Range<Int>? = nil, length: Int? = nil, edge: Edge? = nil, selectedText: String? = nil) {
        self.init(landing: selection.map(Landing.exact), length: length, edge: edge, selectedText: selectedText)
    }

    public init(
        landing: Landing?, length: Int? = nil, edge: Edge? = nil, blame: Blame? = nil, selectedText: String? = nil
    ) {
        self.landing = landing
        self.length = length
        self.edge = edge
        self.blame = blame
        self.selectedText = selectedText
    }

    public var selection: Range<Int>? {
        guard case .exact(let range)? = landing else { return nil }
        return range
    }

    /// Arguments are what the field answered; `nil` is a non-answer and satisfies nothing.
    public func matches(
        selection observed: Range<Int>?, length observedLength: Int?, selectedText observedText: String? = nil
    ) -> Bool {
        if let landing {
            guard let observed, lands(landing, observed) else { return false }
        }
        if let longest, (observed?.count ?? 0) > longest { return false }
        if let length, observedLength != length { return false }
        if let selectedText, !Self.sameText(selectedText, observedText) { return false }
        return true
    }

    /// Whether one read meets this; `side` is the upper end's, which only a marker read gives.
    public func converged(
        selection observed: Range<Int>?, length observedLength: Int?, selectedText observedText: String?,
        side: ParagraphBreaks.Side?
    ) -> Bool {
        guard matches(selection: observed, length: observedLength, selectedText: observedText) else { return false }
        guard let edge else { return true }
        return side.map { ($0 == .end) == (edge == .paragraphEnd) } ?? false
    }

    /// `landing` meets `observed` compared as the places the model holds them to be: crossing only a held run is no progress.
    private func lands(_ landing: Landing, _ observed: Range<Int>) -> Bool {
        guard !equivalences.isEmpty else { return landing.matches(observed) }
        // `converged` checks the side a read gives against `edge`.
        let start = edge == .paragraphStart
        let lower = place(observed.lowerBound, onStart: observed.isEmpty && start)
        let upper = observed.isEmpty ? lower : place(observed.upperBound, onStart: start)
        func wanted(_ offset: Int) -> Int { place(offset, onStart: start) }
        // A caret read at a held run's lower end after a break is that paragraph's end or the run's: it passes only as both.
        func passesAsEither(_ meets: (Int) -> Bool) -> Bool {
            observed.isEmpty && ([lower] + upperAlias(of: observed.lowerBound)).allSatisfy(meets)
        }
        switch landing {
        case .exact(let range):
            guard !landing.matches(observed) else { return true }
            guard range.isEmpty == observed.isEmpty else { return false }
            let wantedLower = range.isEmpty ? wanted(range.lowerBound) : place(range.lowerBound, onStart: false)
            return lower == wantedLower && upper == (range.isEmpty ? wantedLower : wanted(range.upperBound))
        case .caretAfter(let offset, let strict):
            return passesAsEither { strict ? $0 > wanted(offset) : $0 >= wanted(offset) }
        case .caretBefore(let offset, let strict):
            return passesAsEither { strict ? $0 < wanted(offset) : $0 <= wanted(offset) }
        case .caretWithin(let range):
            return passesAsEither { (wanted(range.lowerBound)...wanted(range.upperBound)).contains($0) }
        case .between:
            return false
        }
    }

    /// The run's upper end, where `offset` is an after-break run's lower end and so may be read for it.
    private func upperAlias(of offset: Int) -> [Int] {
        equivalences.filter { $0.afterBreak && $0.run.lowerBound == offset }.map(\.run.upperBound)
    }

    /// The place `offset` is: a held run's upper end for any caret across it, but its lower end after a break only on its start side.
    private func place(_ offset: Int, onStart: Bool) -> Int {
        guard let held = equivalences.first(where: { ($0.run.lowerBound...$0.run.upperBound).contains(offset) }) else {
            return offset
        }
        return offset > held.run.lowerBound || !held.afterBreak || onStart ? held.run.upperBound : offset
    }

    /// The field text, none of it held, between each end of a failed settle's read and the exact landing it predicted, which
    /// would pass were that text unreachable: empty unless all else converges there (LIN-2370).
    public func misfit(
        selection observed: Range<Int>?, length observedLength: Int?, selectedText observedText: String?,
        side: ParagraphBreaks.Side?
    ) -> [Range<Int>] {
        guard case .exact(let predicted)? = landing, let observed, observed.isEmpty == predicted.isEmpty else { return [] }
        let ends = predicted.isEmpty
            ? [(predicted.lowerBound, observed.lowerBound)]
            : [(predicted.lowerBound, observed.lowerBound), (predicted.upperBound, observed.upperBound)]
        var across: [Range<Int>] = []
        for (place, read) in ends where read != place {
            // Before the prediction only at the field's start: elsewhere the end may be on the paragraph before's end.
            guard place < read || read == 0 && place > 0, abs(read - place) <= Self.misfitReach else { return [] }
            across.append(min(read, place)..<max(read, place))
        }
        let upperMoved = observed.upperBound != predicted.upperBound
        // A prediction on a break may be the paragraph before's end, unless `edge` says the start.
        guard !across.isEmpty, !upperMoved || edge.map({ $0 == .paragraphStart }) ?? !onBreak,
              !across.contains(where: { gap in equivalences.contains { $0.run.overlaps(gap) } }) else { return [] }
        // Past its marker, an empty item's caret is its paragraph's end too.
        let read = edge == .paragraphStart && predicted.upperBound < observed.upperBound && side == .end ? .start(skipping: 0) : side
        var text = observedText
        if !predicted.isEmpty, let expected = selectedText {
            // A selection's text is checked less its lower end's gap; past its upper end, it holds text no prediction has.
            let dropped = observed.lowerBound - predicted.lowerBound
            guard !upperMoved, dropped > 0 else { return [] }
            text = Self.sameText(String(decoding: expected.utf16.dropFirst(dropped), as: UTF16.self), observedText) ? expected : nil
        }
        guard converged(selection: predicted, length: observedLength, selectedText: text, side: read) else { return [] }
        return across
    }

    /// Met by a field showing only its page's generated text, which holds none wherever its caret reads (LIN-1930).
    public var metByEmptyField: Bool {
        length == 0 && converged(selection: 0..<0, length: 0, selectedText: "", side: nil)
    }

    /// The settle verdict the executor and the Sim share: `converged`, but a field showing only generated text holds none (LIN-1930),
    /// nor does a rich-text field whose `value`, read only there, is the `<br>` of its one empty paragraph (LIN-3329).
    public func passes(
        selection observed: Range<Int>?, length observedLength: Int?, selectedText observedText: String?,
        side: ParagraphBreaks.Side?, answered: Bool, generated: Bool, value: (() -> String?)?, showsOnlyGeneratedText: () -> Bool
    ) -> Bool {
        var met = converged(selection: observed, length: observedLength, selectedText: observedText, side: side)
        if !met, observedLength == 1, metByEmptyField, let value,
           converged(selection: observed, length: 0, selectedText: observedText, side: side) {
            met = value() == "\n"
        }
        let looks = met ? generated && !metByEmptyField : answered && metByEmptyField
        return looks && showsOnlyGeneratedText() ? metByEmptyField : met
    }

    /// Whether a soft settle after a ⌫ reads the selection it `deletes`, at `lengthBefore` where both are known.
    public func ignored(selection observed: Range<Int>?, length observedLength: Int?) -> Bool {
        guard let deletes, !deletes.isEmpty, observed == deletes else { return false }
        return lengthBefore == nil || observedLength == nil || observedLength == lengthBefore
    }

    /// Whether a settle after typing over `typedOver` reads the field longer by it: the typed text went in beside the selection.
    public func kept(length observedLength: Int?) -> Bool {
        guard let typedOver, typedOver > 0, let length, let observedLength else { return false }
        return observedLength - length >= typedOver
    }

    /// Chromium's `AXSelectedText` has a U+FFFC per text-less element, which `AXValue` leaves out.
    static func sameText(_ expected: String, _ observed: String?) -> Bool {
        guard let observed else { return false }
        return observed == expected
            || !expected.utf16.contains(0xFFFC) && FieldReads.withoutAttachments(observed) == expected
    }

    public func rangeHeld(selection observed: Range<Int>?, length observedLength: Int?) -> Bool {
        var offsetsOnly = Expectation(landing: landing, length: length, edge: edge, blame: blame)
        offsetsOnly.longest = longest
        offsetsOnly.equivalences = equivalences
        return offsetsOnly.matches(selection: observed, length: observedLength)
    }

    /// `.between` made exact from kept carets; a key left at either end is blamed.
    public func resolving(_ kept: [Int: Int]) -> Expectation {
        guard case .between(let from, let to)? = landing, let lower = kept[from], let upper = kept[to], lower <= upper,
              within.map({ $0.lowerBound <= lower && upper <= $0.upperBound }) ?? true else {
            return self
        }
        let widened = blame.map {
            Blame(capability: $0.capability, unmoved: $0.unmoved + [lower..<lower, upper..<upper], leavesCaret: $0.leavesCaret,
                  selects: $0.selects, exemptions: $0.exemptions)
        }
        var resolved = Expectation(landing: .exact(lower..<upper), length: length, edge: edge, blame: widened, selectedText: selectedText)
        resolved.longest = longest
        resolved.keeps = keeps
        resolved.within = within
        resolved.route = route
        resolved.checksWrite = checksWrite
        resolved.deletes = deletes
        resolved.lengthBefore = lengthBefore
        resolved.equivalences = equivalences
        resolved.onBreak = onBreak
        return resolved
    }
}

// MARK: - Recorder

extension Expectation {
    /// `sel=4..9 len=15`, then `text=(5)` — a length, never the text. Also renders an observation, which is the
    /// same shape.
    var traceFields: String { traceFields(text: false) }

    func traceFields(text recording: Bool) -> String {
        let selection = landing.map(\.traceName) ?? "nil"
        var fields = "sel=\(selection) len=\(length.map(String.init) ?? "nil")"
        fields += selectedText.map { recording ? " text=\"\($0)\"" : " text=(\($0.utf16.count))" } ?? ""
        if let edge {
            fields += edge == .paragraphStart ? " edge=start" : " edge=end"
        }
        if let longest { fields += " max=\(longest)" }
        if let keeps { fields += " keep=\(keeps)" }
        if let within { fields += " in=\(within.lowerBound)..\(within.upperBound)" }
        if let route { fields += " route=\(route.rawValue)" }
        return fields
    }
}

extension Landing {
    var traceName: String {
        switch self {
        case .exact(let range): return "\(range.lowerBound)..\(range.upperBound)"
        case .caretAfter(let offset, let strict): return (strict ? ">" : ">=") + "\(offset)"
        case .caretBefore(let offset, let strict): return (strict ? "<" : "<=") + "\(offset)"
        case .caretWithin(let range): return "\(range.lowerBound)...\(range.upperBound)"
        case .between(let from, let to): return "k\(from)..k\(to)"
        }
    }
}

extension PhysicalStep {
    /// Its letter in the plan alphabet — see the README; `P3` is one press posting three times.
    var traceCode: String {
        switch self {
        case .setSelection: return "W"
        case .replaceSelection: return "R"
        case .press(_, let count): return count > 1 ? "P\(count)" : "P"
        case .typeText: return "T"
        case .clipboardCut: return "X"
        case .clipboardCopy: return "Y"
        case .clipboardInsert: return "V"
        case .captureSelectedText: return "G"
        case .settle: return "!"
        case .softSettle: return "?"
        case .commit: return "C"
        case .bell: return "B"
        }
    }
}
