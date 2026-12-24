import CoreGraphics

/// Windows on a made-up screen: each lists where it is drawn, and a click lands on the front one drawn there.
private struct Desk {
    var windows: [(window: WindowStack.Window, drawn: [CGRect])]
    final class Count { var hits = 0 }
    let count = Count()

    func hit(_ point: CGPoint) -> Int? {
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

    let covers = desk.stack.covers(above: 5, except: 9, hit: desk.hit)
    precondition(covers.clear.map(\.number) == [1, 3], "a window that lets a click through is no cover")
    precondition(covers.solid.count == 2 && covers.solid[1] == panel, "our own window and those below do not count")
    let drawn = alert.insetBy(dx: 75, dy: 75)
    precondition(covers.solid[0].contains(drawn) && drawn.insetBy(dx: -2, dy: -2).contains(covers.solid[0]), "an alert's clear margin covers nothing")
    precondition(desk.count.hits == 1 + 13 + 1 + 5, "an alert's margin is found at the first guess")

    let odd = CGRect(x: 340, y: 210, width: 200, height: 280)
    let uneven = Desk(windows: [window(1, alert, drawn: [odd]), window(2, target, pid: 7)])
    let found = uneven.stack.covers(above: 1, except: 9, hit: uneven.hit).solid[0]
    precondition(found.contains(odd) && odd.insetBy(dx: -2, dy: -2).contains(found), "margins of any width are found: \(found)")
    precondition(uneven.stack.covers(above: 1, except: 9, hit: { _ in nil }).solid == [alert], "an untested window covers its frame")

    let front = CGRect(x: 200, y: 300, width: 200, height: 200), behind = CGRect(x: 250, y: 250, width: 250, height: 300)
    let tall = CGRect(x: 880, y: 0, width: 400, height: 900)
    let piled = Desk(windows: [
        window(1, front), window(2, behind), window(3, front.insetBy(dx: 20, dy: 20)),
        window(4, tall, drawn: [CGRect(x: 880, y: 0, width: 60, height: 900)]), window(5, target, pid: 7),
    ])
    let pile = piled.stack.covers(above: 4, except: 9, hit: piled.hit)
    precondition(pile.solid.prefix(2) == [front, behind], "a window is tested where the one in front leaves it showing, and keeps its edges")
    precondition(pile.solid.count == 3 && pile.clear.isEmpty, "a hidden window is left out, and one past the target is tested over it")
    precondition(abs(pile.solid[2].maxX - 940) <= 2, "a window is cut to what it draws")

    var scan = FixtureScan("controls").scan
    let first = scan.clickables[0].hitPoint
    let clear = [WindowStack.Window(number: 1, pid: 1, frame: screen)]
    let count = scan.clickables.count
    scan.remove(under: clear) { _ in 2 }
    precondition(scan.clickables.count == count, "a click that passes through a window keeps the target")
    scan.remove(under: clear) { $0 == first ? 1 : 2 }
    precondition(scan.clickables.count == count - 1 && scan.clickables[0].hitPoint != first, "a target under a clear window's drawn part goes")
    scan.remove(under: clear) { _ in nil }
    precondition(scan.clickables.count == count - 1, "an untested target stays")
}

func testTrace() {
    let scan = FixtureScan("controls").scan
    precondition(scan.trace.hasPrefix("epoch=7 stop=complete targets=\(scan.clickables.count) areas=\(scan.scrollAreas.count) nodes="))
    precondition(scan.trace.contains("above=unknown"), "a scan that could not see the windows above says so")
    for title in scan.clickables.compactMap(\.title) { precondition(!scan.trace.contains(title), "a title is never logged") }
}
