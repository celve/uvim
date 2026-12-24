import CoreGraphics
import Foundation

/// A scan of a fixture, by element name, with the calls it made.
struct FixtureScan {
    let scan: Scan<String>
    private(set) var targets: [String: Clickable] = [:]
    private(set) var scrollAreas: [String: ScrollArea] = [:]
    let calls: Calls

    final class Calls {
        var read: [String] = []
        var actions: Set<String> = []
        var focusable: Set<String> = []
        var count = 0
    }

    /// The deadline passes during the call numbered `stopAfter`.
    init(_ name: String, limits: ScanLimits = ScanLimits(), stopAfter: Int? = nil, occluders: [Occluder]? = nil) {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).json")
        let fixture = try! Fixture(json: Data(contentsOf: file))
        let calls = Calls()
        let source = NodeSource<String>(
            read: { calls.count += 1; calls.read.append($0); return fixture.source.read($0) },
            actions: { calls.count += 1; calls.actions.insert($0); return fixture.source.actions($0) },
            isFocusable: { calls.count += 1; calls.focusable.insert($0); return fixture.source.isFocusable($0) }
        )
        let start = ContinuousClock.now
        scan = TreeWalk.scan(
            from: fixture.root, source: source, screens: fixture.screens, occluders: occluders ?? fixture.occluders, epoch: 7,
            limits: limits, deadline: start + .seconds(1),
            now: { stopAfter.map { calls.count >= $0 } == true ? start + .seconds(1) : start }
        )
        self.calls = calls
        for target in scan.clickables { targets[scan.node(target.id)!] = target }
        for area in scan.scrollAreas { scrollAreas[scan.node(area.id)!] = area }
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
