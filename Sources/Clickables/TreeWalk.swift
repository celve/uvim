import CoreGraphics

public struct ScanLimits: Sendable {
    public var nodes: Int
    /// Deep enough for web pages nested in app layouts, as in WebAreaWalk.
    public var depth: Int

    public init(nodes: Int = 5_000, depth: Int = 64) {
        self.nodes = nodes
        self.depth = depth
    }
}

/// A window in front of the scanned one.
public struct Occluder: Equatable, Sendable {
    let number: Int
    /// The window server's frame, which can reach past what the window draws.
    public let window: CGRect
    /// The parts that hide everything behind them, one for each screen at most.
    public internal(set) var drawn: [CGRect]
    /// Its parts on screens where its middle is clear, though it may draw something beside that.
    public internal(set) var unknown: [CGRect]
    /// The scanned app's own windows may draw its sheets, popovers and menus.
    public let isSameApp: Bool
}

/// Finds a window's visible targets, breadth-first; pure, so `make test-clickables` covers it.
public enum TreeWalk {
    /// Of an element's area, how much of what its clip could show must be visible.
    static let minimumShare: CGFloat = 0.25
    /// How far an overlay's own window may reach past its AX frame: 75 points for an alert on macOS 27, none for a popover or Open sheet.
    static let overlayMargin: CGFloat = 80

    /// `occluders` are the windows above this one, front to back. Its own sheets and popovers may be among them.
    /// `findsSections` adds those of its pages to `Scan.panes`, and the one that is `kept`, last hit at that point.
    public static func scan<Node: Hashable>(
        from window: Node,
        source: NodeSource<Node>,
        screens: [CGRect],
        occluders: [Occluder] = [],
        epoch: UInt64 = 0,
        limits: ScanLimits = ScanLimits(),
        findsSections: Bool = false,
        keeping kept: (node: Node, point: CGPoint)? = nil,
        deadline: ContinuousClock.Instant,
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) -> Scan<Node> {
        let start = now()
        var stats = Scan<Node>.Stats()
        var windowFrame = CGRect.null
        var found: [Candidate<Node>] = []
        var areas: [Candidate<Node>] = []
        var overlays: [Overlay] = []
        var rows: [OutlineRow] = []
        var seen: Set<Node> = [window]
        var inPages: [(place: Int, visit: Visit<Node>, reading: Reading<Node>)] = []
        var isStandard = false, isChromium = false, hasPage = false
        let display = screens.reduce(CGRect.null) { $0.union($1) }
        var pending: ArraySlice = [Visit(node: window, depth: 0, clip: display)]
        // Read first: an overlay covers the rest, so a budget stop should keep its targets.
        var pendingInOverlays: ArraySlice<Visit<Node>> = []

        while var visit = pendingInOverlays.popFirst() ?? pending.popFirst() {
            if now() >= deadline { break }
            if stats.nodes >= limits.nodes { stats.stop = .nodeCap; break }
            let reading = source.read(visit.node)
            stats.nodes += 1
            if stats.nodes == 1 {
                windowFrame = reading.frame ?? .null
                isStandard = reading.subrole == "AXStandardWindow"
            }
            isChromium = isChromium || reading.isChromium
            hasPage = hasPage || reading.role == "AXWebArea"

            // Hosts report empty frames for containers whose children are visible, so one says nothing about where they are.
            let frame = reading.frame.flatMap { $0.isEmpty ? nil : $0 }
            let isNativeRow = reading.role == "AXRow" && !visit.inWebContent
            if isNativeRow, reading.subrole == "AXOutlineRow", let frame, frame.intersects(visit.clip) {
                rows.append(OutlineRow(outline: visit.parent, height: frame.height))
                visit.row = rows.count - 1
            } else if let row = visit.row {
                rows[row].add(role: reading.role, frame: frame)
            }
            var below = visit
            below.depth += 1
            below.parent = stats.nodes
            if ["AXButton", "AXSheet", "AXPopover", "AXMenu", "AXWebArea"].contains(reading.role) { below.row = nil }
            let fills = isNativeRow ? visit.depth : ["AXCell", "AXGroup"].contains(reading.role) ? visit.fills : nil
            below.fills = reading.children.count == 1 ? fills : nil
            // With its clear button too, nothing says which of the two is the magnifier.
            below.searchField = reading.subrole == "AXSearchField" && !visit.inWebContent && reading.children.count == 1 ? frame : nil
            below.inWebContent = visit.inWebContent || reading.role == "AXWebArea"
            below.parentRole = reading.role
            if let frame {
                if !visit.inWebContent, ["AXSheet", "AXPopover", "AXMenu"].contains(reading.role) {
                    // These draw above the window and outside its frame.
                    below.clip = display.intersection(frame)
                    let opener = visit.overlay.flatMap { overlays[$0].front }
                    let own = occluders[..<(opener ?? occluders.endIndex)].nearest(to: frame)
                    overlays.append(Overlay(frame: frame, parent: visit.overlay, front: own ?? opener, hasWindow: own != nil, isSheet: reading.role == "AXSheet"))
                    below.overlay = overlays.count - 1
                } else if ["AXWindow", "AXScrollArea", "AXWebArea"].contains(reading.role) || visit.parentRole == "AXSplitGroup" {
                    below.clip = visit.clip.intersection(frame)
                }
                if !frame.intersects(below.clip) { continue }

                var candidate = Candidate(
                    visit: visit, reading: reading, frame: frame, region: Region(frame.intersection(visit.clip), within: screens)
                )
                candidate.front = visit.overlay.flatMap { overlays[$0].front } ?? occluders.endIndex
                for cover in occluders[..<candidate.front].flatMap(\.drawn) { candidate.region.subtract(cover) }
                if candidate.isVisible {
                    if reading.role == "AXScrollArea" || reading.role == "AXWebArea" {
                        areas.append(candidate)
                        below.scroller = areas.count - 1
                    }
                    if reading.enabled != false, let kind = kind(of: &candidate, source: source, stats: &stats, expired: { now() >= deadline }) {
                        candidate.kind = kind
                        found.append(candidate)
                        below.target = found.count - 1
                    }
                }
            }
            if findsSections, visit.inWebContent { inPages.append((stats.nodes, visit, reading)) }
            // A scroll bar's buttons page and nudge it; the scroll area is the target.
            if reading.role == "AXScrollBar" { continue }
            if below.depth > limits.depth {
                if !reading.children.isEmpty { stats.stop = .depthCap }
                continue
            }
            for child in reading.children where seen.insert(child).inserted {
                below.node = child
                if below.overlay == nil { pending.append(below) } else { pendingInOverlays.append(below) }
            }
        }

        // A call the deadline cut short looks like an element with nothing to say, even on the last one.
        if now() >= deadline { stats.stop = .budget }
        // Chromium calls every window that holds a page standard, and none of its dialogs and bubbles.
        stats.lacksPage = isStandard && isChromium && !hasPage

        // A walk cut short has not read what every row holds.
        let headings = stats.stop == .complete ? OutlineRow.headings(among: rows) : []
        for index in found.indices {
            found[index].cover(with: overlays)
            if let row = found[index].visit.row, headings.contains(row), found[index].kind != .button { found[index].hide() }
        }
        for index in areas.indices {
            areas[index].cover(with: overlays)
            areas[index].visible = areas[index].region.pieces
        }
        let targets = Deduplication.targets(among: found)
        let scrollers = Deduplication.scrollers(among: areas)
        var panes: [Candidate<Node>] = []
        // After all else, so that a stop costs no target.
        if findsSections {
            let inside = Sections(in: areas, seen: inPages, keeping: kept, source: source, expired: { now() >= deadline })
            stats.isKeptBlocked = inside.isKeptBlocked
            let sections = inside.found.map { found in
                var section = found
                section.region = Region(section.frame.intersection(section.visit.clip), within: screens)
                for cover in occluders[..<section.front].flatMap(\.drawn) { section.region.subtract(cover) }
                section.cover(with: overlays)
                section.visible = section.region.pieces
                if let point = section.point { section.region.keep(CGRect(origin: point, size: .zero).insetBy(dx: -4, dy: -4)) }
                return section
            }
            panes = Deduplication.panes(scrollers, sections.filter { $0.isVisible || $0.visit.node == kept?.node })
            if now() >= deadline { stats.stop = .budget }
        }
        stats.elapsed = start.duration(to: now())
        return Scan(window: windowFrame, epoch: epoch, targets: targets, areas: scrollers, panes: panes, stats: stats)
    }

    /// Repeats a `walk` until it finds the page a Chromium window holds, or `pause` says that time is up.
    /// Chromium takes 5 to 160 ms to build a page's tree, and lists the page only when it is whole.
    static func untilPage<Node>(walk: () -> Scan<Node>, pause: () -> Bool) -> Scan<Node> {
        var scan = walk()
        while scan.stats.stop == .complete, scan.stats.lacksPage {
            guard pause() else { scan.stats.stop = .budget; break }
            let next = walk()
            // The budget can cut a walk short of what the last one found.
            if next.stats.stop == .budget, next.clickables.count <= scan.clickables.count { scan.stats.stop = .budget } else { scan = next }
        }
        return scan
    }

    private static func kind<Node>(
        of candidate: inout Candidate<Node>, source: NodeSource<Node>, stats: inout Scan<Node>.Stats, expired: () -> Bool
    ) -> Clickable.Kind? {
        let node = candidate.visit.node
        func ask<Answer>(_ call: (Node) -> Answer) -> Answer? {
            if expired() { return nil }
            stats.extraReads += 1
            return call(node)
        }
        let role = candidate.reading.role
        switch Classifier.verdict(role: role, subrole: candidate.reading.subrole, inWebContent: candidate.visit.inWebContent) {
        case .target(.button):
            if let field = candidate.visit.searchField, candidate.frame.midX < field.midX {
                candidate.isMagnifier = ask(source.actions)?.contains("AXShowMenu") == false
            }
            return .button
        case .target(let kind): return kind
        case .never: return nil
        case .ambiguous:
            guard let actions = ask(source.actions), Classifier.isClickable(
                role: role, inWebContent: candidate.visit.inWebContent, actions: actions, isFocusable: { ask(source.isFocusable) ?? false }
            ) else { return nil }
            return role == "AXRow" || role == "AXCell" ? .row : .generic
        }
    }
}

/// An element waiting to be read, with what its ancestors settled.
struct Visit<Node> {
    var node: Node
    var depth: Int
    var clip: CGRect
    var inWebContent = false
    var parentRole: String?
    /// The parent's place in the order of reading.
    var parent = 0
    /// The native outline row this is or is in, unless inside a button, overlay or page there.
    var row: Int?
    /// The depth of the native row that this is all of, through cells and groups.
    var fills: Int?
    /// The frame of the native search field that holds only this.
    var searchField: CGRect?
    /// Indexes of the nearest overlay, target and scroll or web area above it.
    var overlay: Int?
    var target: Int?
    var scroller: Int?
}

/// A sheet, popover or menu open over the window.
struct Overlay {
    let frame: CGRect
    let parent: Int?
    /// The occluder that draws it or what it opened from, so that only those before it hide its contents; nil for the scanned window.
    let front: Int?
    /// Whether that occluder is its own, and so already hides what is behind it.
    let hasWindow: Bool
    let isSheet: Bool
}

private extension ArraySlice<Occluder> {
    /// The app's window that best fits an overlay's AX frame.
    func nearest(to frame: CGRect) -> Int? {
        func distance(_ index: Int) -> CGFloat {
            let window = self[index].window
            return [window.minX - frame.minX, window.maxX - frame.maxX, window.minY - frame.minY, window.maxY - frame.maxY]
                .map(\.magnitude).max()!
        }
        return indices.filter { self[$0].isSameApp && distance($0) <= TreeWalk.overlayMargin }.min { distance($0) < distance($1) }
    }
}

extension [Overlay] {
    /// An overlay and those it opened from, innermost first.
    func chain(from index: Int?) -> [Int] {
        index.map { [$0] + chain(from: self[$0].parent) } ?? []
    }
}

struct Candidate<Node> {
    let visit: Visit<Node>
    let reading: Reading<Node>
    let frame: CGRect
    var region: Region
    /// The region's pieces before anything inside this is taken out of it; set for a scroll area.
    var visible: [CGRect] = []
    var kind = Clickable.Kind.generic
    /// Whether this is a search field's magnifier that opens no menu, so a click on it goes to the field.
    var isMagnifier = false
    /// The place in the list of the target this gives way to, unless a last test finds that one covered.
    var winner: Int?
    /// How many occluders are in front of the window that draws it.
    var front = 0
    /// Where alone a section is hit that has scrolled out of its pane.
    var point: CGPoint?

    /// Measured against what the clip has room for, since a document can be far taller than its viewport.
    var isVisible: Bool {
        let room = min(frame.width, visit.clip.width) * min(frame.height, visit.clip.height)
        return region.isTargetable && region.area >= room * TreeWalk.minimumShare
    }

    mutating func hide() { region.subtract(frame) }

    /// Takes away what an overlay hides, unless this is inside it or both opened side by side.
    mutating func cover(with overlays: [Overlay]) {
        // A sheet blocks all it opened from but these two buttons, which still take clicks.
        if !["AXMinimizeButton", "AXZoomButton"].contains(reading.subrole), overlays.contains(where: { $0.isSheet && $0.parent == visit.overlay }) {
            return hide()
        }
        for overlay in overlays where !overlay.hasWindow && (visit.overlay == nil || overlays.chain(from: overlay.parent).contains(visit.overlay!)) {
            region.subtract(overlay.frame)
        }
    }
}

extension Scan {
    init(window: CGRect, epoch: UInt64, targets: [Candidate<Node>], areas: [Candidate<Node>], panes: [Candidate<Node>] = [], stats: Stats) {
        func clickable(_ target: Candidate<Node>, at index: Int) -> Clickable {
            Clickable(
                id: ClickableID(epoch: epoch, index: index), frame: target.frame, hitPoint: target.region.hitPoint, kind: target.kind,
                role: target.reading.role ?? "", subrole: target.reading.subrole, title: target.reading.title,
                inWebContent: target.visit.inWebContent
            )
        }
        func scroller(_ area: Candidate<Node>, at index: Int, isSection: Bool = false) -> ScrollArea {
            ScrollArea(
                id: ClickableID(epoch: epoch, index: index), frame: area.frame, visible: area.visible, hitPoint: area.region.hitPoint, isSection: isSection
            )
        }
        let places = targets.indices, sections = panes.dropFirst(areas.count), all = targets + areas + sections
        self.init(
            window: window, epoch: epoch,
            clickables: places.filter { targets[$0].winner == nil }.map { clickable(targets[$0], at: $0) },
            scrollAreas: areas.enumerated().map { scroller($1, at: targets.count + $0) },
            panes: panes.enumerated().map { scroller($1, at: targets.count + $0, isSection: $0 >= areas.count) },
            standIns: Dictionary(uniqueKeysWithValues: places.compactMap { place in
                targets[place].winner.map { ($0, clickable(targets[place], at: place)) }
            }),
            stats: stats, nodes: all.map(\.visit.node), fronts: all.map(\.front)
        )
    }
}
