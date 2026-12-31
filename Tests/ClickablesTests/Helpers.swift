import CoreGraphics
import Foundation

/// A scan of a fixture, by element name, with the calls it made.
struct FixtureScan {
    let scan: Scan<String>
    private(set) var targets: [String: Clickable] = [:]
    private(set) var scrollAreas: [String: ScrollArea] = [:]
    private(set) var panes: [String: ScrollArea] = [:]
    let calls: Calls

    final class Calls {
        var read: [String] = []
        var actions: Set<String> = []
        var focusable: Set<String> = []
        var searches: [String] = []
        var counted: [String] = []
        var count = 0
    }

    /// A Chromium page as a live scan meets it, searched unless it says otherwise.
    struct Page {
        /// No element lists a press, as until something asks Chromium for its full tree.
        var isBasic = true
        /// Its window does not list it yet.
        var isBuilding = false
        /// The read the deadline passes in says nothing.
        var timesOut = false
        /// All it holds, if not everything.
        var only: [String]?
        var isSearched = true
        var isAnswered = true
        /// What is said of how many results an element holds, given the truth.
        var count: (String, Int) -> Int? = { $1 }
    }

    /// The deadline passes during the call numbered `stopAfter`.
    init(_ name: String, limits: ScanLimits = ScanLimits(), stopAfter: Int? = nil, occluders: [Occluder]? = nil, page: Page? = nil,
         findsSections: Bool = false, keeping kept: String? = nil, hitAt point: CGPoint = .zero, changed: (inout [String: Fixture.Element]) -> Void = { _ in }) {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).json")
        var whole = try! Fixture(json: Data(contentsOf: file))
        changed(&whole.elements)
        let fixture = page.map(whole.showing) ?? whole
        let calls = Calls()
        var source = NodeSource<String>(
            read: {
                calls.count += 1; calls.read.append($0)
                return page?.timesOut == true && calls.count == stopAfter ? Reading(role: nil) : fixture.source.read($0)
            },
            actions: { calls.count += 1; calls.actions.insert($0); return fixture.source.actions($0) },
            isFocusable: { calls.count += 1; calls.focusable.insert($0); return fixture.source.isFocusable($0) }
        )
        if let page, page.isSearched {
            source = source.searchingPages(
                { calls.searches.append($0); return page.isAnswered ? Array(fixture.search(from: $0).dropFirst()) : nil },
                count: { calls.counted.append($0); return page.count($0, fixture.search(from: $0).count) }
            )
        }
        source.parent = { calls.count += 1; return fixture.source.parent($0) }
        source.lists = { calls.searches.append("lists in \($0)"); return fixture.search(from: $0, for: ["AXList"]) }
        let start = ContinuousClock.now
        scan = TreeWalk.scan(
            from: fixture.root, source: source, screens: fixture.screens, occluders: occluders ?? fixture.occluders, epoch: 7,
            limits: limits, findsSections: findsSections, keeping: kept.map { ($0, point) }, deadline: start + .seconds(1),
            now: { stopAfter.map { calls.count >= $0 } == true ? start + .seconds(1) : start }
        )
        self.calls = calls
        for target in scan.clickables { targets[scan.node(target.id)!] = target }
        for area in scan.scrollAreas { scrollAreas[scan.node(area.id)!] = area }
        for pane in scan.panes { panes[scan.node(pane.id)!] = pane }
    }

    func expect(_ names: Set<String>, _ rule: String) {
        let found = Set(targets.keys)
        precondition(found.isSuperset(of: names), "\(rule): missing \(names.subtracting(found).sorted())")
    }

    func reject(_ names: Set<String>, _ rule: String) {
        let found = names.intersection(targets.keys)
        precondition(found.isEmpty && names.isSubset(of: calls.read), "\(rule): found \(found.sorted()), or never read one")
    }

    func hit(_ name: String, _ x: CGFloat, _ y: CGFloat, _ rule: String) {
        let point = targets[name]?.hitPoint ?? scrollAreas[name]?.hitPoint
        precondition(point == CGPoint(x: x, y: y), "\(rule): \(name) is hit at \(String(describing: point))")
    }
}

private extension Fixture {
    func showing(_ page: FixtureScan.Page) -> Fixture {
        var fixture = self
        for (name, element) in elements {
            if page.isBasic, element.isChromium == true { fixture.elements[name]!.actions?.removeAll { $0 == "AXPress" } }
            if page.isBuilding { fixture.elements[name]!.children?.removeAll { elements[$0]!.role == "AXWebArea" } }
        }
        if let only = page.only { fixture.elements["page"]!.children = only }
        return fixture
    }

    static let targetRoles = ["AXLink", "AXButton", "AXPopUpButton", "AXTextField", "AXTextArea", "AXWebArea", "AXImage", "AXHeading", "AXTable"]

    /// What Chromium's search finds from an element down, itself included when it matches, if it shows: one of these roles, or for all targets what takes focus too.
    func search(from name: String, for roles: [String] = Self.targetRoles, within page: CGRect? = nil) -> [String] {
        let element = elements[name]!, page = page ?? (elements["page"] ?? element).frame!
        let takesFocus = element.focusable == true || element.subrole == "AXOutlineRow"
        let matches = roles.contains(element.role ?? "") || roles == Self.targetRoles && takesFocus
        return (matches && element.frame!.intersects(page) ? [name] : []) + (element.children ?? []).flatMap { search(from: $0, for: roles, within: page) }
    }
}
