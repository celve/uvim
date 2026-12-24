import CoreGraphics

/// Windows on a made-up screen: each lists where it is drawn, and a click lands on the front one drawn there.
private struct Desk {
    var windows: [(window: WindowStack.Window, drawn: [CGRect])]
    final class Count { var hits = 0 }
    let count = Count()

    func hits(limit: Int = 100) -> HitTests { HitTests(limit: limit, isExpired: { false }, window: hit) }

    private func hit(_ point: CGPoint) -> Int {
        count.hits += 1
        return windows.first { $0.drawn.contains { $0.contains(point) } }?.window.number ?? 0
    }

    var stack: WindowStack { WindowStack(windows: windows.map(\.window)) }
}

private func window(_ number: Int, _ frame: CGRect, pid: Int32 = 1, drawn: [CGRect]? = nil) -> (WindowStack.Window, [CGRect]) {
    (WindowStack.Window(number: number, pid: pid, frame: frame), drawn ?? [frame])
}

func testWindowStack() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let target = CGRect(x: 100, y: 100, width: 800, height: 600)
    let alert = CGRect(x: 300, y: 200, width: 410, height: 300), panel = CGRect(x: 150, y: 150, width: 100, height: 100)
    let pill = CGRect(x: 700, y: 110, width: 100, height: 40)
    let desk = Desk(windows: [
        window(1, screen, drawn: [pill]),
        window(2, alert, drawn: [alert.insetBy(dx: 75, dy: 75)]),
        window(3, CGRect(x: 120, y: 300, width: 100, height: 100), drawn: []),
        window(4, panel),
        window(5, CGRect(x: 800, y: 600, width: 200, height: 200), pid: 9),
        window(6, target, pid: 7),
        window(7, target, pid: 7),
        window(8, screen),
    ])
    precondition(desk.stack.position(of: 7, frame: target.insetBy(dx: 0.5, dy: 0.5)) == 5, "the front window of a process and frame is taken")
    precondition(desk.stack.position(of: 1, frame: target) == nil, "another process's window is not the target")

    let covers = desk.stack.covers(above: 5, except: 9, hits: desk.hits())
    precondition(covers.clear.map(\.number) == [1, 3], "a window that lets a click through is no cover")
    precondition(covers.solid.count == 2 && covers.solid[1] == Occluder(frame: panel, isSameApp: false), "our own window and those below do not count")
    let drawn = alert.insetBy(dx: 75, dy: 75)
    precondition(covers.solid[0].frame.contains(drawn) && drawn.insetBy(dx: -2, dy: -2).contains(covers.solid[0].frame), "an alert's clear margin covers nothing")
    precondition(desk.count.hits == 1 + 13 + 1 + 5, "an alert's margin is found at the first guess")

    let odd = CGRect(x: 340, y: 210, width: 200, height: 280)
    let uneven = Desk(windows: [window(1, alert, drawn: [odd]), window(2, target, pid: 7)])
    let found = uneven.stack.covers(above: 1, except: 9, hits: uneven.hits()).solid[0].frame
    precondition(found.contains(odd) && odd.insetBy(dx: -2, dy: -2).contains(found), "margins of any width are found: \(found)")
    precondition(uneven.stack.covers(above: 1, except: 9, hits: uneven.hits(limit: 0)).solid.map(\.frame) == [alert], "an untested window covers its frame")

    let front = CGRect(x: 200, y: 300, width: 200, height: 200), behind = CGRect(x: 250, y: 250, width: 250, height: 300)
    let tall = CGRect(x: 880, y: 0, width: 400, height: 900)
    let piled = Desk(windows: [
        window(1, front), window(2, behind), window(3, front.insetBy(dx: 20, dy: 20)),
        window(4, tall, drawn: [CGRect(x: 880, y: 0, width: 60, height: 900)]), window(5, target, pid: 7),
    ])
    let pile = piled.stack.covers(above: 4, except: 9, hits: piled.hits())
    precondition(pile.solid.prefix(2).map(\.frame) == [front, behind], "a window is tested where the one in front leaves it showing, and keeps its edges")
    precondition(pile.solid.count == 3 && pile.clear.isEmpty, "a hidden window is left out, and one past the target is tested over it")
    precondition(abs(pile.solid[2].frame.maxX - 940) <= 2, "a window is cut to what it draws")

    let app = Desk(windows: [window(1, front, pid: 7), window(2, target, pid: 7)])
    precondition(app.stack.covers(above: 1, except: 9, hits: app.hits()).solid.map(\.isSameApp) == [true], "the app's own windows are marked")
}

func testClearWindows() {
    let full = FixtureScan("controls").scan
    let first = full.clickables[0].hitPoint
    let clear = [WindowStack.Window(number: 1, pid: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900))]
    func settled(limit: Int = 1_000, expiresAfter: Int = 1_000, window: @escaping (CGPoint) -> Int) -> Scan<String> {
        var scan = full, asked = 0
        scan.settle(under: clear, hits: HitTests(limit: limit, isExpired: { asked >= expiresAfter }, window: { asked += 1; return window($0) }))
        return scan
    }
    let count = full.clickables.count, all = count + full.scrollAreas.count
    let through = settled { _ in 2 }
    precondition(through.clickables == full.clickables && through.stats == full.stats, "a click that passes through a window keeps the target")

    let drawn = settled { $0 == first ? 1 : 2 }
    precondition(drawn.clickables == Array(full.clickables.dropFirst()), "a target under a clear window's drawn part goes")
    precondition(drawn.stats.stop == .complete && drawn.stats.unchecked == 0, "a scan with every target tested is complete")

    let page = FixtureScan("popover", occluders: []).scan
    var covered = page
    covered.settle(under: clear, hits: HitTests(limit: 100, isExpired: { false }, window: { $0 == page.scrollAreas[0].hitPoint ? 1 : 2 }))
    precondition(page.scrollAreas.count == 1 && covered.scrollAreas.isEmpty, "a scroll area under a clear window's drawn part goes")
    var beside = full
    let elsewhere = [WindowStack.Window(number: 1, pid: 1, frame: CGRect(x: 0, y: 0, width: 10, height: 10))]
    beside.settle(under: elsewhere, hits: HitTests(limit: 0, isExpired: { false }, window: { _ in 2 }))
    precondition(beside.stats == full.stats, "a target beside a clear window is not tested")

    let last = full.clickables[count - 1].hitPoint
    for (scan, stop) in [(settled(limit: 1) { $0 == last ? 1 : 2 }, Scan<String>.Stop.hitCap), (settled(expiresAfter: 1) { $0 == last ? 1 : 2 }, .budget)] {
        precondition(scan.clickables.count == count && scan.stats.stop == stop, "a scan whose tests ran out is not complete")
        precondition(scan.stats.unchecked == all - 1, "and counts what it could not test")
    }
    var partial = FixtureScan("cycle", limits: ScanLimits(nodes: 4)).scan
    partial.settle(under: clear, hits: HitTests(limit: 0, isExpired: { false }, window: { _ in 2 }))
    precondition(partial.stats.stop == .nodeCap, "the walk's own stop is kept")
    var short = full
    let spent = HitTests(limit: 0, isExpired: { false }, window: { _ in 2 })
    _ = spent.number(at: first)
    short.settle(under: [], hits: spent)
    precondition(short.stats.stop == .hitCap, "tests that ran out on the windows above count too")
}

func testTrace() {
    let scan = FixtureScan("controls").scan
    precondition(scan.trace.hasPrefix("epoch=7 stop=complete targets=\(scan.clickables.count) areas=\(scan.scrollAreas.count) nodes="))
    precondition(scan.trace.contains("above=unknown"), "a scan that could not see the windows above says so")
    for title in scan.clickables.compactMap(\.title) { precondition(!scan.trace.contains(title), "a title is never logged") }
}
