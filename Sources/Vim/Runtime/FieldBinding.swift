import ApplicationServices
import Core

/// Reads prove the read capabilities; settable flags only claim the writes, which beliefs then correct.
public enum FieldProber {
    /// Three IPCs, not seven: the four read trials and the enclosing field ride
    /// one batch, and the two settable flags use a different API
    /// (`AXUIElementIsAttributeSettable`) that has no multi-attribute form.
    public static func probe(
        _ element: AXUIElement, walk known: WebAreaWalk.Result? = nil
    ) -> (profile: CapabilityProfile, enclosing: AXUIElement?) {
        let reads = AX.attributes([
            kAXValueAttribute,               // 0
            kAXSelectedTextRangeAttribute,   // 1
            kAXNumberOfCharactersAttribute,  // 2
            kAXSelectedTextAttribute,        // 3
            "AXHighestEditableAncestor",     // 4: a browser's outermost editable field around a web field
            kAXRoleAttribute,                // 5
            kAXPositionAttribute,            // 6
            kAXSizeAttribute,                // 7
        ], of: element)
        let length = reads.int(2)
        let value = FieldReads.probeValue(reads.string(0), noValue: reads.error(0) == .noValue, length: length)
        let standIn = StandInField.matches(
            role: reads.string(5), value: value, frame: reads.frame(position: 6, size: 7), displays: AX.displayBounds
        ) {
            let walk = known ?? AX.enclosingWebArea(of: element)
            guard walk.blank != nil else { return false }
            Diag.standIn(walk)
            return true
        }
        let profile = CapabilityProfile.probed(
            text: value != nil, caret: reads.range(1) != nil, length: length != nil,
            selectedText: reads.string(3) != nil, standIn: standIn,
            settable: { (AX.rangeSettable(element), AX.isInsertable(element)) }
        )
        // Chromium names a field with nothing editable around it as itself, and WebKit names nothing.
        let enclosing = standIn ? nil : reads.element(4).flatMap { CFEqual($0, element) ? nil : $0 }
        return (profile, enclosing)
    }

    /// Config and beliefs key on the field's surface, not its app: a browser's search box and a page `<input>` differ.
    public static func resolve(
        _ element: AXUIElement, surface: Surface, versions: Versions, walk: WebAreaWalk.Result? = nil
    ) -> (profile: CapabilityProfile, report: CapabilityReport, beliefs: ResolvedBeliefs, enclosing: AXUIElement?) {
        let probed = probe(element, walk: walk)
        let current = Beliefs.shared.current()
        if let problem = current.problem { Diag.beliefsFile(problem) }
        let contents = current.contents
        let config = CapabilityConfig.resolveAll(
            surface, capabilities: Capability.allCases.map(\.rawValue), overrides: contents.overrides
        )
        let choices = Dictionary(uniqueKeysWithValues: Capability.allCases.map { capability -> (Capability, ConfigChoice) in
            let resolution = config[capability.rawValue] ?? .auto
            let override = resolution.override.map { $0 == .on ? ConfigChoice.Override.on : .off }
            return (capability, ConfigChoice(override: override, seededOff: resolution.isSeededOff))
        })
        let beliefs = contents.store.resolve(
            rungs: surface.rungs, rung: surface.roleRung, versions: versions, start: surface.adapter.startingOffsets,
            children: Snapshotter.hasParagraphs(element), userPinsOffsets: choices[.readCaret]?.override != nil,
            editor: surface.editor != nil
        )
        let resolved = CapabilityResolver.resolve(
            probed: probed.profile, enclosed: probed.enclosing != nil, keysOnly: keysOnly(element, editor: surface.editor),
            config: choices, beliefs: beliefs
        )
        return (resolved.profile, resolved.report, beliefs, probed.enclosing)
    }

    /// Two more round trips, in Notion's fields alone: the field's classes and its parent's.
    private static func keysOnly(_ element: AXUIElement, editor: String?) -> Bool {
        guard editor == "notion" else { return false }
        let reads = AX.attributes(["AXDOMClassList", kAXParentAttribute], of: element)
        let parentClasses = reads.element(1).flatMap { AX.attributes(["AXDOMClassList"], of: $0).strings(0) }
        return EditorFacts.keysOnly(editor: editor, classes: reads.strings(0) ?? [], parentClasses: parentClasses ?? [])
    }

    /// The engage verdict for one element, from a single AX round trip.
    /// `role` rides along for the learner's binding identity.
    public struct FieldGate {
        public let isTextual: Bool
        public let isSecure: Bool
        public let isEnabled: Bool
        public let role: String?
        /// The field's own name, when it has one — the narrowest rung capability
        /// config can be keyed at. Rides the gate's existing round trip.
        public let identifier: String?
        /// Web content, so worth the parent walk that finds its origin. Rides
        /// the same round trip; native fields skip the walk entirely.
        public let isWebElement: Bool
        /// The field's engine, whose adapter every later read of the field goes through.
        public let engine: Surface.Engine
        /// Read from the same round trip's DOM classes, once per bind.
        public let editor: String?
        /// False in uvim's own windows, but for the practice field.
        public let isAllowed: Bool
        public var engageable: Bool { isTextual && !isSecure && isEnabled && isAllowed }
    }

    /// Whether uvim should engage at all. Conservative on purpose: only
    /// concrete text roles — engaging in a web area or list view would eat
    /// navigation keys the app owns. Secure fields are caught by role OR
    /// subrole: `NSSecureTextField` keeps role `AXTextField` and reveals
    /// itself only in the subrole.
    public static func gate(_ element: AXUIElement) -> FieldGate {
        let attributes = AX.gateAttributes(of: element)
        let textual = attributes.role.map(TypingTarget.textRoles.contains) ?? false
        let secure = attributes.role == "AXSecureTextField"
            || attributes.subrole == "AXSecureTextField"
        return FieldGate(
            isTextual: textual,
            isSecure: secure,
            isEnabled: attributes.enabled,
            role: attributes.role,
            identifier: attributes.identifier,
            isWebElement: attributes.isWebElement,
            engine: attributes.isChromium ? .chromium : attributes.isWebElement ? .webkit : .appkit,
            editor: Surface.editor(classes: attributes.classes),
            isAllowed: OwnWindow.engages(
                pid: AX.ownerPID(of: element), own: ProcessInfo.processInfo.processIdentifier, identifier: attributes.identifier
            )
        )
    }
}

/// Reads the volatile half of a `FieldSnapshot`, fresh per command.
public enum Snapshotter {
    public struct Reading {
        public let snapshot: FieldSnapshot
        public let observed: Learning.Observation
        /// Markers read under `value` for evidence alone; `markers` says whether they answered.
        public let sampled: Bool
        public let markers: Bool
        public let reads: FieldReads
        /// This text's document walk, to hand back next time; nil where none applies.
        public let document: FieldDocument.Memo?
        /// `AXValue` as read, which a later read compares with to tell the field changed.
        public let value: String?
        /// The `AXValue` units left out as text the page generates (LIN-1930).
        public let generated: Int
    }

    public static func snapshot(
        of element: AXUIElement,
        capabilities: CapabilityProfile,
        anchor: Int?,
        cursor: Range<Int>?,
        adapter: any EngineAdapter = AppKitAdapter(),
        model: ReadModel = ReadModel(answer: .value),
        sampling: OffsetsSampling = OffsetsSampling(),
        known: FieldDocument.Memo? = nil,
        facts: EditorFacts = []
    ) -> Reading {
        func stable(_ known: FieldDocument.Memo?) -> Reading {
            var reading = read(of: element, capabilities: capabilities, anchor: anchor, cursor: cursor, adapter: adapter,
                               model: model, sampling: sampling, known: known, facts: facts)
            for _ in 0..<2 {
                // Linear draws and removes carets beside code spans while a read runs, which leaves its parts disagreeing.
                guard reading.snapshot.breaks != nil, AX.value(of: element) != reading.value else { break }
                reading = read(of: element, capabilities: capabilities, anchor: anchor, cursor: cursor, adapter: adapter,
                               model: model, sampling: sampling, known: known, facts: facts)
            }
            return reading
        }
        return settled(stable(known), in: element) { stable($0.document ?? known) }
    }

    private static func read(
        of element: AXUIElement,
        capabilities: CapabilityProfile,
        anchor: Int?,
        cursor: Range<Int>?,
        adapter: any EngineAdapter,
        model: ReadModel,
        sampling: OffsetsSampling,
        known: FieldDocument.Memo?,
        facts: EditorFacts
    ) -> Reading {
        let roots = adapter.roots(of: element)
        let blocks = roots.flatMap { $0.isEmpty ? nil : $0.count } ?? AX.childCount(of: element)
        let (current, source) = model.reading(start: adapter.startingOffsets, children: blocks.map { $0 > 0 } ?? true)
        // Observation keeps running under `untrusted`, whose withheld caret is still read.
        let caret = capabilities.has(.readCaret) || model.learned == .untrusted
        // Under `value` only a sample fetches the marker range, once the batch shows it can tell.
        let readsMarkers = caret && current != .value
        // One IPC for the volatile half; capabilities gate which slots are used, not fetched.
        var names = [
            kAXValueAttribute,               // 0
            kAXSelectedTextRangeAttribute,   // 1
            kAXNumberOfCharactersAttribute,  // 2
            "AXDOMIdentifier",               // 3: present, even empty, only in web content (see `GateAttributes`)
            kAXSelectedTextAttribute,        // 4
        ]
        if readsMarkers { names.append(kAXSelectedTextMarkerRangeAttribute) }   // 5
        let classes = names.count
        if adapter.readsFieldClasses { names.append("AXDOMClassList") }
        let reads = AX.attributes(names, of: element)
        let value = reads.string(0)
        let plain = reads.range(1).map { $0.location..<($0.location + $0.length) }
        // A placeholder, or any text the page generates, is none of the field's while it is all the field shows (LIN-1930).
        let generated = value?.isEmpty == false
            && roots.map { adapter.showsOnlyGeneratedText(element, roots: $0, value: value) } == true
        let sampled = !generated && caret && current == .value && source.observes && sampling.samples(text: value, plain: plain)
        var marked = !generated && (readsMarkers || sampled)
            ? markedSelection(of: element, selected: reads.textMarkerRange(5)) : nil
        // A marker past the field's end, where reading the drawn caret's place failed, is no read.
        if let range = marked?.range, range.upperBound > (reads.int(2) ?? .max),
           range.upperBound > (AX.markerText(of: element).map { FieldReads.withoutAttachments($0).utf16.count } ?? .max) {
            marked = nil
        }
        let side = marked.map { sides(of: $0, adapter: adapter) }
        let raw = FieldReads(text: value, plain: plain, selectedText: reads.string(4))
        var snapshotReads = generated
            ? FieldSnapshot.Reads(
                generatedOnly: raw, length: reads.int(2), webContent: reads.string(3) != nil, blocks: blocks, markers: readsMarkers
            )
            : FieldSnapshot.Reads(
                field: raw, length: reads.int(2), webContent: reads.string(3) != nil, blocks: blocks, marked: marked?.range
            )
        let classList = adapter.readsFieldClasses ? reads.strings(classes) ?? [] : []
        snapshotReads.proseMirror = Surface.editor(classes: classList) == "prosemirror"
        snapshotReads.editor = EditorFacts(classes: classList).union(facts)
        // A quote's or open section's children decide stops too, and one changing kind keeps the roots (LIN-1780).
        func witness(_ found: UnreachableLines.Found?) -> Int? {
            roots.flatMap { roots in
                UnreachableLines.witness(
                    roots: roots, containers: found?.containers ?? [], children: { AX.children(of: $0) }, identity: { CFHash($0) }
                )
            }
        }
        // Only where stops are read do the blocks' kinds decide discovery; elsewhere the memo holds as it did.
        if snapshotReads.proseMirror { snapshotReads.roots = witness(known?.document.found) }
        var memo = known
        func take(_ need: FieldSnapshot.Need) {
            switch need {
            case .side(let end):
                snapshotReads.sides.updateValue(side?(end), forKey: end)
            case .emptyParagraph:
                snapshotReads.inEmptyParagraph = marked?.inEmptyParagraph ?? false
            case .document(let request, let why):
                let walked = FieldDocumentReads.walk(in: element, request, adapter: adapter)
                // The build checks the memo against these reads, which the next snapshot takes by the walk's containers.
                if snapshotReads.proseMirror { snapshotReads.roots = witness(walked.document.found) }
                memo = FieldDocument.Memo(
                    request: request, blocks: blocks, roots: snapshotReads.roots, document: walked.document, reads: walked.reads,
                    origin: .walked(why)
                )
            }
        }
        if let marked {
            let text = MarkerReads.takesText(value) ? AX.markerText(of: element) : nil
            let aligned = FieldSnapshot.Step.run(taking: take) {
                MarkerReads.aligning(value: value, range: marked.range, text: text, sides: snapshotReads.sides)
            }
            snapshotReads.field.markers = aligned.reads
            snapshotReads.markerText = aligned.text
        }
        let observed = Learning.observe(snapshotReads.field, before: current, source: source, newEngine: model.newEngine)
        let built = FieldSnapshot.Step.run(taking: take) {
            FieldSnapshot.build(
                snapshotReads, capabilities: capabilities, answer: observed.after, anchor: anchor, cursor: cursor, memo: memo
            )
        }
        return Reading(
            snapshot: built.snapshot, observed: observed, sampled: sampled, markers: marked != nil, reads: snapshotReads.field,
            document: built.memo, value: value,
            generated: generated ? value?.utf16.count ?? 0 : 0
        )
    }

    /// Chromium's `<textarea>` and `<input>` have no children; a failed count takes the marker read.
    static func hasParagraphs(_ element: AXUIElement) -> Bool {
        AX.childCount(of: element).map { $0 > 0 } ?? true
    }

    /// Each end's side, read once per end, and once for a caret, whose ends share a marker.
    private static func sides(
        of marked: AX.MarkedSelection, adapter: any EngineAdapter
    ) -> (ParagraphBreaks.End) -> ParagraphBreaks.Side? {
        var read: [ParagraphBreaks.End: ParagraphBreaks.Side?] = [:]
        return { end in
            let key = marked.isCollapsed ? .lower : end
            if let known = read[key] { return known }
            let side = paragraphSide(of: marked, upper: end == .upper, adapter: adapter)
            read[key] = side
            return side
        }
    }

    /// Where typing at a boundary end would land; nil when a read fails.
    static func paragraphSide(of marked: AX.MarkedSelection, upper: Bool, adapter: any EngineAdapter) -> ParagraphBreaks.Side? {
        if let drawn = drawnCaret(onMarkerOf: marked, upper: upper, adapter: adapter) { return DrawnCaret.side(drawn.place) }
        switch marked.side(upper: upper) {
        case .end?: return .end
        case nil: return nil
        case let side?:
            switch marked.opening(upper: upper, editable: side == .between) {
            case .text?: return .start(skipping: 0)
            case .listMarker(let length)?: return .start(skipping: length)
            case .uneditable?: return .end
            case nil: return nil
            }
        }
    }
}
