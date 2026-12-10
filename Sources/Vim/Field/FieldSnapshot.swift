/// The field as the physical planner sees it, in UTF-16 offsets; it gates reads on presence, writes on `capabilities`.
public struct FieldSnapshot: Equatable, Sendable {
    public let capabilities: CapabilityProfile

    public let text: String?

    public let selection: Range<Int>?

    public let length: Int?

    /// The Visual anchor, from `VimState`: the one input the field itself cannot answer.
    public let anchor: Int?

    /// The drawn block cursor, only while it is still the selection; otherwise the selection is the user's.
    public let cursor: Range<Int>?

    /// Web content, where a native key that seems to do nothing may have had nowhere to go (LIN-1559).
    public let webContent: Bool

    /// Non-nil when the field selects in text content; `selection` is already converted.
    public let breaks: ParagraphBreaks?

    /// The caret is in an empty paragraph `text` has no line for, so its read is a neighbour's.
    public let caretInEmptyParagraph: Bool

    /// `AXValue` leaves out some of the field's elements, such as an icon, a widget or an `<hr>`.
    public let textlessLeaves: Bool

    /// How much longer `text` is than `AXValue`, for the empty paragraphs put back as lines (LIN-1612).
    public let valueGap: Int

    /// `text` holds empty paragraphs discovery found, whose lines `AXValue` shows by Chromium's own rule.
    public let holdsEmptyParagraphs: Bool

    /// How many `AXValue` units `text` leaves out for lines no caret reaches (LIN-1652).
    public let foldedLength: Int

    /// `text` holds a chip, beside which Linear gives the caret an `AXValue` line of its own when it gets there.
    public let holdsChips: Bool

    /// The field shows Linear's caret drawn at a code span's edge, whose `AXValue` lines leave with the caret (LIN-1683).
    public let holdsDrawnCaret: Bool

    /// The plain offset of the `<br>` after a caret drawn at a paragraph's end, which `breaks` count as gone.
    public let drawnBreak: Int?

    /// The editor facts the field's own classes give, beside those the walk reads into `breaks`.
    public let editor: EditorFacts

    /// A read or walk the field model needed failed, so `text` and `selection` are less folded or restored than a full read's.
    public let incomplete: Bool

    public init(
        capabilities: CapabilityProfile = CapabilityProfile(),
        text: String? = nil,
        selection: Range<Int>? = nil,
        length: Int? = nil,
        anchor: Int? = nil,
        cursor: Range<Int>? = nil,
        webContent: Bool = false,
        breaks: ParagraphBreaks? = nil,
        caretInEmptyParagraph: Bool = false,
        textlessLeaves: Bool = false,
        valueGap: Int = 0,
        holdsEmptyParagraphs: Bool = false,
        foldedLength: Int = 0,
        holdsChips: Bool = false,
        holdsDrawnCaret: Bool = false,
        drawnBreak: Int? = nil,
        editor: EditorFacts = [],
        incomplete: Bool = false
    ) {
        self.capabilities = capabilities
        self.text = text
        self.selection = selection
        self.length = length ?? text.map { $0.utf16.count }
        self.anchor = anchor
        self.cursor = cursor
        self.webContent = webContent
        self.breaks = breaks
        self.caretInEmptyParagraph = caretInEmptyParagraph
        self.textlessLeaves = textlessLeaves
        self.valueGap = valueGap
        self.holdsEmptyParagraphs = holdsEmptyParagraphs
        self.foldedLength = foldedLength
        self.holdsChips = holdsChips
        self.holdsDrawnCaret = holdsDrawnCaret
        self.drawnBreak = drawnBreak
        self.editor = editor
        self.incomplete = incomplete
    }

    public var caret: Int? {
        selection.flatMap { $0.isEmpty ? $0.lowerBound : nil }
    }
}

public extension FieldSnapshot {
    /// One snapshot's reads: the runtime's over AX, the Sim's from its fake field.
    struct Reads: Equatable, Sendable {
        public var field: FieldReads
        /// `AXNumberOfCharacters`.
        public var length: Int?
        public var webContent: Bool
        /// The child count, which the memo is keyed on.
        public var blocks: Int?
        /// The root blocks' identities, hashed, which the unreachable lines' memo is keyed on too.
        public var roots: Int?
        /// The editor is ProseMirror's, whose roots are read for Linear's stops (LIN-1726).
        public var proseMirror = false
        /// The editor facts the field's DOM classes give.
        public var editor: EditorFacts = []
        /// The marker selection, in plain marker offsets.
        public var marked: Range<Int>?
        /// The raw marker text, U+FFFCs included; nil where `AXValue` has no line.
        public var markerText: String?
        public var inEmptyParagraph: Bool?
        /// A missing end is unread; a nil side is a failed read.
        public var sides: [ParagraphBreaks.End: ParagraphBreaks.Side?]

        public init(
            field: FieldReads, length: Int? = nil, webContent: Bool = false, blocks: Int? = nil, marked: Range<Int>? = nil,
            markerText: String? = nil, inEmptyParagraph: Bool? = nil, sides: [ParagraphBreaks.End: ParagraphBreaks.Side?] = [:]
        ) {
            self.field = field
            self.length = length
            self.webContent = webContent
            self.blocks = blocks
            self.marked = marked
            self.markerText = markerText
            self.inEmptyParagraph = inEmptyParagraph
            self.sides = sides
        }
    }

    /// A read costly enough that a step asks for it instead of getting it up front.
    enum Need: Equatable, Sendable {
        case side(ParagraphBreaks.End)
        case emptyParagraph
        /// The document walk for `request`, answered by passing its memo; `why` the last one was not carried.
        case document(FieldDocument.Request, why: Discovery.Rewalk)
    }

    /// A step's result, or the read it needs first.
    enum Step<Value> {
        case done(Value)
        case needs(Need)

        public static func run(taking take: (Need) -> Void, _ step: () -> Step) -> Value {
            while true {
                switch step() {
                case .done(let value): return value
                case .needs(let need): take(need)
                }
            }
        }
    }

    /// Everything after the learner; `memo` is the last document walk, returned held, carried or walked again.
    static func build(
        _ reads: Reads, capabilities: CapabilityProfile, answer: OffsetsAnswer, anchor: Int?, cursor: Range<Int>?,
        memo known: FieldDocument.Memo?
    ) -> Step<(snapshot: FieldSnapshot, memo: FieldDocument.Memo?)> {
        var field = reads.field
        if answer == .textContent, reads.marked != nil, field.markers?.breaks != nil {
            guard let inEmptyParagraph = reads.inEmptyParagraph else { return .needs(.emptyParagraph) }
            field.markers?.emptyParagraph = inEmptyParagraph
        }
        var interpreted = field.interpreted(under: answer)
        if !capabilities.has(.readCaret) {
            interpreted = (nil, answer == .textContent ? ParagraphBreaks() : nil, false, false)
        }
        var text = capabilities.has(.readText) ? field.text : nil
        var selection = interpreted.selection
        var breaks = interpreted.breaks
        var emptyParagraph = interpreted.emptyParagraph
        // Markers that would not align, or marker text a marker-shaped line needs and lacks, leave `AXValue`'s own lines.
        var incomplete = answer == .textContent && capabilities.has(.readCaret) && text != nil
            && (field.markers?.breaks == nil || reads.markerText == nil && MarkerReads.takesText(field.text))
        var gap = 0
        var holdsEmptyParagraphs = false
        var memo: FieldDocument.Memo?
        if answer == .textContent, let value = text, let aligned = breaks, let marked = reads.marked, let raw = reads.markerText {
            let request = FieldDocument.Request(
                value: value, markers: raw, aligned: aligned, caret: marked.isEmpty ? marked.lowerBound : nil,
                proseMirror: reads.proseMirror, folds: capabilities.has(.readCaret)
            )
            if !request.isIdle {
                switch known?.carried(request, blocks: reads.blocks, roots: reads.roots) ?? .failure(.first) {
                case .failure(let why): return .needs(.document(request, why: why))
                case .success(let kept): memo = kept
                }
            }
            if let found = memo?.document.emptyParagraphs,
               let restored = EmptyParagraphs.restore(
                   value: value, fieldText: FieldReads.withoutAttachments(raw), aligned: aligned, found: found
               ) {
                switch valueRange(marked, in: restored.breaks, sides: reads.sides) {
                case .needs(let need):
                    return .needs(need)
                case .done(let resolved?) where resolved.upperBound <= restored.text.utf16.count:
                    text = restored.text
                    breaks = restored.breaks
                    selection = resolved
                    gap = restored.gap
                    holdsEmptyParagraphs = !found.isEmpty
                    // A caret on an empty line is in a paragraph the model already holds.
                    emptyParagraph = emptyParagraph && !onEmptyLine(resolved, in: restored.text)
                case .done:
                    incomplete = true
                }
            } else if memo != nil {
                incomplete = true
            }
        }
        var textlessLeaves = interpreted.textlessLeaves
        var foldedLength = 0
        var holdsChips = false
        var holdsDrawnCaret = false
        var drawnBreak: Int?
        if answer == .textContent, capabilities.has(.readCaret), let model = text, let current = breaks, let marked = reads.marked,
           let raw = reads.markerText {
            if let memo, memo.document.found == nil { incomplete = true }
            let found = memo?.document.found ?? UnreachableLines.Found(markers: [], chips: [])
            let folded = UnreachableLines.fold(text: model, breaks: current, raw: raw, found: found, editor: reads.editor)
            if folded.folded > 0 || !folded.breaks.hidden.isEmpty {
                var read = marked
                var sides = reads.sides
                if let b = folded.drawnBreak {
                    // Reads count the `<br>`: at it, the caret is its line's end, and just past it, the next line's start.
                    func withoutBreak(_ offset: Int, _ end: ParagraphBreaks.End) -> Int {
                        if offset == b { sides[end] = .end }
                        if offset == b + 1 { sides[end] = .start(skipping: 0) }
                        return offset > b ? offset - 1 : offset
                    }
                    read = withoutBreak(marked.lowerBound, .lower)..<withoutBreak(marked.upperBound, .upper)
                }
                switch valueRange(read, in: folded.breaks, sides: sides) {
                case .needs(let need):
                    return .needs(need)
                case .done(let resolved?) where resolved.upperBound <= folded.text.utf16.count:
                    text = folded.text
                    breaks = folded.breaks
                    selection = resolved
                    foldedLength = folded.folded
                    holdsChips = !found.chips.isEmpty
                    holdsDrawnCaret = !found.carets.isEmpty
                    drawnBreak = folded.drawnBreak
                    // A drawn caret is no element a retyped break could take with it.
                    textlessLeaves = textlessLeaves && raw.utf16.filter { $0 == 0xFFFC }.count > found.carets.count
                    // A marker on the drawn caret reads as an empty block.
                    let drawn = marked.isEmpty && found.carets.contains { $0.offset == marked.lowerBound }
                    emptyParagraph = emptyParagraph && !drawn && !onEmptyLine(resolved, in: folded.text)
                case .done:
                    incomplete = true
                }
            } else {
                // Nothing to fold, but the walk's editor facts still choose the field's navigation.
                breaks = ParagraphBreaks(offsets: current.offsets, hidden: current.hidden, editor: found.editor)
            }
        }
        let stampedCursor = (cursor != nil && !cursor!.isEmpty && cursor == selection) ? cursor : nil
        let snapshot = FieldSnapshot(
            capabilities: capabilities,
            text: text,
            // Past the text's end a selection is no read at all, and planning from it would trap.
            selection: selection.flatMap { $0.upperBound <= (text?.utf16.count ?? .max) ? $0 : nil },
            length: capabilities.has(.readLength) ? reads.length : nil,
            anchor: anchor,
            cursor: stampedCursor,
            webContent: reads.webContent,
            breaks: breaks,
            caretInEmptyParagraph: emptyParagraph,
            textlessLeaves: textlessLeaves,
            valueGap: gap,
            holdsEmptyParagraphs: holdsEmptyParagraphs,
            foldedLength: foldedLength,
            holdsChips: holdsChips,
            holdsDrawnCaret: holdsDrawnCaret,
            drawnBreak: drawnBreak,
            editor: reads.editor,
            incomplete: incomplete
        )
        return .done((snapshot, memo))
    }

    private static func onEmptyLine(_ selection: Range<Int>, in text: String) -> Bool {
        let model = TextModel(text)
        return selection.isEmpty && model.lineStart(of: selection.lowerBound) == model.lineBreak(of: selection.lowerBound)
    }

    /// `breaks.valueRange` over the sides read so far, or the side it needs next.
    static func valueRange(
        _ field: Range<Int>, in breaks: ParagraphBreaks, sides: [ParagraphBreaks.End: ParagraphBreaks.Side?]
    ) -> Step<Range<Int>?> {
        var missing: ParagraphBreaks.End?
        let range = breaks.valueRange(field) { end in
            guard let side = sides[end] else {
                missing = missing ?? end
                return nil
            }
            return side
        }
        return missing.map { .needs(.side($0)) } ?? .done(range)
    }
}
