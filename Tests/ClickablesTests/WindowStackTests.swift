import CoreGraphics

/// Windows on a made-up screen, front to back: each lists where it is drawn, and a click lands on the first one drawn there.
private struct Desk {
    static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    var windows: [(window: WindowStack.Window, drawn: [CGRect])]
    var screens = [Desk.screen]
    final class Count { var hits = 0 }
    let count = Count()

    func hits(limit: Int = 100, expiresAfter: Int = .max) -> HitTests {
        HitTests(limit: limit, isExpired: { count.hits >= expiresAfter }) { point, front in
            count.hits += 1
            let behind = windows.firstIndex { $0.window.number == front }.map { $0 + 1 } ?? 0
            guard screens.contains(where: { $0.contains(point) }) else { return 0 }
            return windows[behind...].first { $0.drawn.contains { $0.contains(point) } }?.window.number ?? 0
        }
    }

    /// The windows above the one numbered `target`.
    func occluders(above target: Int, hits: HitTests? = nil) -> [Occluder] {
        WindowStack(windows: windows.map(\.window)).occluders(
            above: windows.firstIndex { $0.window.number == target }!, except: 9, screens: screens, hits: hits ?? self.hits()
        )
    }

    /// A scan of a fixture in the window numbered `target`, as the live scanner runs it.
    func scan(_ name: String, target: Int, hits: HitTests? = nil) -> (targets: Set<String>, areas: Set<String>, stats: Scan<String>.Stats) {
        let scan = settled(name, target: target, hits: hits)
        return (Set(scan.clickables.map { scan.node($0.id)! }), Set(scan.scrollAreas.map { scan.node($0.id)! }), scan.stats)
    }
}

private extension Desk {
    func settled(_ name: String, target: Int, hits: HitTests? = nil) -> Scan<String> {
        let hits = hits ?? self.hits()
        let occluders = occluders(above: target, hits: hits)
        var scan = FixtureScan(name, occluders: occluders).scan
        scan.settle(under: occluders, hits: hits)
        return scan
    }
}

private func window(_ number: Int, _ frame: CGRect, pid: Int32 = 1, drawn: [CGRect]? = nil) -> (WindowStack.Window, [CGRect]) {
    (WindowStack.Window(number: number, pid: pid, frame: frame), drawn ?? [frame])
}

private func isNear(_ found: [CGRect], _ drawn: CGRect) -> Bool {
    found.count == 1 && found[0].contains(drawn) && drawn.insetBy(dx: -2, dy: -2).contains(found[0])
}

func testWindowStack() {
    let target = CGRect(x: 100, y: 100, width: 800, height: 600)
    let alert = CGRect(x: 300, y: 200, width: 410, height: 300), body = alert.insetBy(dx: 75, dy: 75)
    let panel = CGRect(x: 150, y: 150, width: 100, height: 100)
    let desk = Desk(windows: [
        window(1, Desk.screen, drawn: [CGRect(x: 700, y: 110, width: 100, height: 40)]),
        window(2, alert, drawn: [body]),
        window(3, panel),
        window(4, panel.insetBy(dx: 10, dy: 10)),
        window(5, CGRect(x: 800, y: 600, width: 200, height: 200), pid: 9),
        window(6, CGRect(x: 1000, y: 100, width: 100, height: 100)),
        window(7, target, pid: 7),
        window(8, target, pid: 7),
        window(9, Desk.screen),
    ])
    let stack = WindowStack(windows: desk.windows.map(\.window))
    precondition(stack.position(of: 7, frame: target.insetBy(dx: 0.5, dy: 0.5)) == 6, "the front window of a process and frame is taken")
    precondition(stack.position(of: 1, frame: target) == nil, "another process's window is not the target")
    precondition(stack.number(of: 1, frame: panel) == 3 && stack.number(of: 7, frame: target) == nil, "one of two windows alike is not told by its frame")
    precondition(stack.near(panel, except: 1).windows.map(\.number) == [7, 8], "windows elsewhere, and those left out, are not near")
    precondition(stack.near(nil, except: 1).windows.map(\.number) == [5, 7, 8], "every window counts where the scanned one's place is unknown")

    let above = desk.occluders(above: 7)
    precondition(above.map(\.number) == [1, 2, 3], "hidden windows, our own, those beside the target and those below it do not count")
    precondition(above[0].drawn.isEmpty && above[0].unknown == [Desk.screen], "a window with a clear middle does not hide what is behind it")
    precondition(isNear(above[1].drawn, body) && above[1].window == alert, "an alert's clear margin hides nothing")
    precondition(above[2].drawn == [panel], "a plain window hides its frame")
    precondition(desk.count.hits == 1 + 13 + 5, "an alert's margin is found at the first guess")

    let odd = CGRect(x: 340, y: 210, width: 200, height: 280)
    let uneven = Desk(windows: [window(1, alert, drawn: [odd]), window(2, target)])
    precondition(isNear(uneven.occluders(above: 2)[0].drawn, odd), "margins of any width are found")
    precondition(uneven.occluders(above: 2, hits: uneven.hits(limit: 0))[0].drawn == [alert], "an untested window hides its frame")

    let obscured = Desk(windows: [window(1, body.insetBy(dx: 40, dy: 40)), window(2, alert, drawn: [body]), window(3, target)])
    precondition(isNear(obscured.occluders(above: 3)[1].drawn, body), "a window is measured as if nothing covered it")

    let edge = CGRect(x: 1300, y: 100, width: 400, height: 300)
    let past = Desk(windows: [window(1, edge), window(2, Desk.screen)])
    precondition(past.occluders(above: 2)[0].drawn == [CGRect(x: 1300, y: 100, width: 140, height: 300)], "a window is measured where the screen shows it")

    let popover = CGRect(x: 850, y: 300, width: 200, height: 100)
    let reaching = Desk(windows: [window(1, CGRect(x: 950, y: 300, width: 200, height: 100)), window(2, popover, pid: 7), window(3, target, pid: 7)])
    precondition(reaching.occluders(above: 3).map(\.isSameApp) == [false, true], "a window over a popover that reaches past its window counts")
}

func testAlertUnderOtherWindows() {
    let alert = window(2, CGRect(x: 200, y: 200, width: 400, height: 300), pid: 7, drawn: [CGRect(x: 275, y: 275, width: 250, height: 150)])
    let target = window(3, CGRect(x: 0, y: 0, width: 1000, height: 800), pid: 7)
    func scan(_ others: (WindowStack.Window, [CGRect])...) -> (targets: Set<String>, areas: Set<String>, stats: Scan<String>.Stats) {
        Desk(windows: others + [alert, target]).scan("alert", target: 3)
    }
    func panel(_ x: CGFloat) -> (WindowStack.Window, [CGRect]) { window(1, CGRect(x: x, y: 100, width: 400, height: 500)) }

    let all: Set = ["alert button", "under the margin"]
    for (x, targets, areas) in [(610, all, 1), (550, all, 1), (430, all, 1), (320, all, 0), (270, ["under the margin"], 0), (200, [], 0)] as [(CGFloat, Set<String>, Int)] {
        let found = scan(panel(x))
        precondition(found.targets == targets && found.areas.count == areas && found.stats.stop == .complete, "a panel from \(x) hides what it is over: \(found)")
    }
    let button = CGRect(x: 285, y: 325, width: 30, height: 30)
    precondition(scan(window(1, Desk.screen, drawn: [button])).targets == ["under the margin"], "a clear window hides an alert's button where it draws")
    precondition(scan(window(1, Desk.screen, drawn: [])).targets == all, "and nothing where it does not")

    let hollow = window(2, alert.0.frame, pid: 7, drawn: [button])
    let untested = Desk(windows: [alert, target]), clear = Desk(windows: [hollow, target])
    precondition(clear.scan("alert", target: 3).targets.contains("alert button"), "an alert's own window never hides its button, even with a clear middle")
    let short = untested.scan("alert", target: 3, hits: untested.hits(limit: 0))
    precondition(short.targets.contains("alert button") && short.stats.stop == .hitCap, "nor when it could not be tested")
}

func testStandIns() {
    let target = window(2, CGRect(x: 0, y: 0, width: 800, height: 600), pid: 7)
    let label = CGRect(x: 10, y: 100, width: 74, height: 32), row = CGRect(x: 84, y: 100, width: 156, height: 32)
    let field = CGRect(x: 332, y: 350, width: 200, height: 32), magnifier = CGRect(x: 300, y: 350, width: 32, height: 32)
    let cases: [(drawn: [CGRect], listed: Set<String>)] = [
        ([], ["label", "empty search"]), ([row, magnifier], ["label", "empty search"]),
        ([label, field], ["labelled row", "magnifier"]), ([label, row, field, magnifier], []),
    ]
    for (drawn, listed) in cases {
        let found = Desk(windows: [window(1, Desk.screen, drawn: drawn), target]).scan("labels", target: 2)
        let names: Set = ["label", "labelled row", "labelled cell", "empty search", "magnifier"]
        precondition(found.targets.intersection(names) == listed && found.stats.stop == .complete, "under \(drawn): \(found.targets.intersection(names))")
    }
    let scan = Desk(windows: [window(1, Desk.screen, drawn: [label]), target]).settled("labels", target: 2)
    let order = scan.clickables.map { scan.node($0.id)! }
    precondition(order.firstIndex(of: "labelled row")! < order.firstIndex(of: "named row")!, "a row that comes back keeps its place")
}

func testDisplays() {
    let left = Desk.screen, target = window(2, CGRect(x: 1440, y: 400, width: 800, height: 600), pid: 7)
    let cover = CGRect(x: 1300, y: 0, width: 240, height: 600)
    for (top, height) in [(400, 200), (0, 600), (-300, 600)] as [(CGFloat, CGFloat)] {
        let right = CGRect(x: 1440, y: top, width: 1440, height: 1000)
        let desk = Desk(windows: [window(1, cover), target], screens: [left, right])
        let parts = [CGRect(x: 1300, y: 0, width: 140, height: 600), CGRect(x: 1440, y: max(top, 0), width: 100, height: height)]
        precondition(desk.occluders(above: 2)[0].drawn == parts, "a window across two displays is measured on each: \(desk.occluders(above: 2)[0].drawn)")
        let found = desk.scan("second-display", target: 2)
        precondition(found.targets == ["far button"] && found.areas.isEmpty && found.stats.stop == .complete, "and hides what it covers on both")
    }
    let button = CGRect(x: 1460, y: 450, width: 50, height: 30), screens = [left, CGRect(x: 1440, y: 400, width: 1440, height: 900)]
    let partly = Desk(windows: [window(1, cover, drawn: [CGRect(x: 1300, y: 0, width: 140, height: 600), button]), target], screens: screens)
    let above = partly.occluders(above: 2)[0]
    precondition(above.drawn.count == 1 && above.unknown == [CGRect(x: 1440, y: 400, width: 100, height: 200)], "one can be solid on one display and clear on the other")
    let found = partly.scan("second-display", target: 2)
    precondition(found.targets == ["far button"] && found.areas == ["scroll"], "and is tested point by point on that one")
}

func testShortTests() {
    let screen = Desk.screen, target = window(2, CGRect(x: 0, y: 0, width: 1000, height: 800), pid: 7)
    func desk(drawn: [CGRect]) -> Desk { Desk(windows: [window(1, screen, drawn: drawn), target]) }
    let all: Set = ["beside the popover", "far button", "popover button", "menu item"]
    let far = CGRect(x: 900, y: 700, width: 50, height: 30), scroll = CGRect(x: 310, y: 340, width: 120, height: 50)

    let tested = desk(drawn: [far, scroll]).scan("popover", target: 2)
    precondition(tested.targets == all.subtracting(["far button"]) && tested.areas.isEmpty, "what sits under a clear window's drawn part goes")
    precondition(tested.stats.stop == .complete && tested.stats.unchecked == 0, "a scan with every target tested is complete")

    for (limit, expiresAfter, stop) in [(2, Int.max, Scan<String>.Stop.hitCap), (100, 2, .budget)] {
        let short = desk(drawn: [far, scroll])
        let found = short.scan("popover", target: 2, hits: short.hits(limit: limit, expiresAfter: expiresAfter))
        precondition(found.stats.stop == stop && found.stats.unchecked == all.count, "a scan whose tests ran out says so, and counts what it could not test")
    }

    let small = Desk(windows: [window(1, CGRect(x: 0, y: 0, width: 10, height: 10), drawn: []), target])
    _ = small.scan("popover", target: 2)
    precondition(small.count.hits == 1, "a target beside a clear window is not tested")

    var partial = FixtureScan("cycle", limits: ScanLimits(nodes: 4)).scan
    let spent = HitTests(limit: 0, isExpired: { false }, window: { _, _ in 0 })
    _ = spent.number(at: .zero)
    partial.settle(under: [], hits: spent)
    precondition(partial.stats.stop == .nodeCap, "the walk's own stop is kept")
}

func testTrace() {
    let scan = FixtureScan("controls").scan
    precondition(scan.trace.hasPrefix("epoch=7 stop=complete targets=\(scan.clickables.count) areas=\(scan.scrollAreas.count) nodes="))
    precondition(scan.trace.contains("above=unknown"), "a scan that could not see the windows above says so")
    for title in scan.clickables.compactMap(\.title) { precondition(!scan.trace.contains(title), "a title is never logged") }
}
