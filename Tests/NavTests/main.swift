import CoreGraphics

typealias Effect = NavReducer.Effect

func targets(_ count: Int, epoch: UInt64 = 1, kind: Clickable.Kind = .button, title: String? = nil) -> [Clickable] {
    (0..<count).map {
        Clickable(id: ClickableID(epoch: epoch, index: $0),
                  frame: CGRect(x: $0 * 10, y: 0, width: 9, height: 9), hitPoint: .zero,
                  kind: kind, role: "AXButton", subrole: nil, title: title, inWebContent: false)
    }
}

for (count, length, shortCount) in [(0, 1, 0), (1, 1, 1), (9, 1, 9), (10, 1, 8),
                                     (81, 2, 81), (82, 2, 80), (2000, 3, 570)] {
    let names = Hint.labels(count: count).sorted()
    precondition(names.count == count)
    precondition(names.filter { $0.count == length }.count == shortCount)
    for name in names {
        precondition((length...length + 1).contains(name.count))
        precondition(name.allSatisfy { "asdfghjkl".contains($0) })
    }
    for (a, b) in zip(names, names.dropFirst()) { precondition(!b.hasPrefix(a)) }
}

let batch = targets(500)
let refreshed = targets(500, epoch: 2).reversed()
let clock = ContinuousClock()
var first = [Hint]()
var second = [Hint]()
let initial = (0..<5).map { _ in clock.measure { first = Hint.assign(batch) } }.min()!
let refresh = (0..<5).map { _ in clock.measure { second = Hint.assign(Array(refreshed), keeping: first) } }.min()!
precondition(first.count == 500 && second.count == 500)
for (a, b) in zip(first, second) {
    precondition(a.text == b.text && a.target.frame == b.target.frame && b.target.id.epoch == 2)
}
print("500 targets, initial \(initial), rescan \(refresh)")
precondition(initial < .milliseconds(5) && refresh < .milliseconds(5))

let one = targets(1)
let enter: [Effect] = [.takeKeys, .scan(1)]
let leave: [Effect] = [.hide, .releaseKeys]
let escape = "\u{1b}"
/// As the event tap reads ⌫, which is not as AppKit does.
let backspace = KeyEvent(cgType: .keyDown, cgEvent: CGEvent(keyboardEventSource: nil, virtualKey: 51, keyDown: true)!)!.characters
let clicks: [(String, Mods, NavReducer.Click)] = [
    ("f", [], .left), ("F", .shift, .command), ("D", .shift, .double),
    ("r", [], .right)
]
for (text, mods, action) in clicks {
    var nav = NavReducer()
    precondition(nav.key(text, mods: mods, editable: true) == nil)
    precondition(nav.key(text, mods: mods) == enter)
    precondition(nav.key(text, mods: mods, isRepeat: true) == [])
    precondition(nav.key("a", mods: .command) == nil)
    precondition(nav.scanned(1, targets: one) == [.show(Hint.assign(one))])
    precondition(nav.key("a") == leave + [.click(one[0], action)])
    precondition(nav.state == .idle)
}

var nav = NavReducer()
let scrolls: [(String, NavReducer.Scroll)] = [
    ("j", .down), ("k", .up), ("h", .left), ("l", .right),
    ("d", .halfDown), ("u", .halfUp), ("G", .bottom)
]
for (key, direction) in scrolls {
    let mods: Mods = key == "G" ? .shift : []
    precondition(nav.key(key, mods: mods, editable: true) == nil)
    precondition(nav.key(key, mods: mods) == [.scroll(direction)])
}
for mods: Mods in [.command, .control, .option, .fn, .shift, [.command, .shift], [.command, .shift, .option]] {
    precondition(nav.key("j", mods: mods) == nil)
    precondition(nav.key(" ", mods: mods) == nil)
}
precondition(nav.key("g", editable: true) == nil)
precondition(nav.key("g") == [] && nav.state == .pendingG)
precondition(nav.key("g", isRepeat: true) == [])
precondition(nav.key("g") == [.scroll(.top)])
precondition(nav.key("g") == [] && nav.key("j") == [.scroll(.down)])
precondition(nav.key("g") == [] && nav.key("x") == nil && nav.state == .idle)
precondition(nav.key("g") == [] && nav.key(escape) == [] && nav.state == .idle)

precondition(nav.key("f") == enter)
precondition(nav.key(escape) == [.releaseKeys])
precondition(nav.scanned(1, targets: one) == [])
precondition(nav.key("f") == [.takeKeys, .scan(2)])
precondition(nav.scanned(1, targets: one) == [])
precondition(nav.scanned(2, targets: []) == [.releaseKeys])
precondition(nav.key("f") == [.takeKeys, .scan(3)])
let ten = targets(10)
let old = Hint.assign(ten)
precondition(nav.scanned(3, targets: ten) == [.show(old)])
precondition(nav.key("l") == [.narrow("l")])
precondition(nav.key(backspace) == [.narrow("")])
precondition(nav.key("l") == [.narrow("l")])
let more = targets(11, epoch: 2)
let expanded = Hint.assign(more.reversed(), keeping: old)
precondition(expanded.dropLast().map(\.target.frame) == ten.map(\.frame))
precondition(nav.scanned(3, targets: more.reversed()) == [.show(expanded), .narrow("l")])
precondition(nav.key("a") == leave + [.click(more[8], .left)])

for key in [escape, "x", "a"] {
    var run = NavReducer()
    precondition(run.key("f") == enter)
    precondition(run.scanned(1, targets: ten) == [.show(old)])
    precondition(run.key("l") == [.narrow("l")])
    let updated = targets(10, epoch: 3)
    let hints = Hint.assign(updated)
    precondition(run.scanned(1, targets: updated.reversed()) == [.show(hints), .narrow("l")])
    let click: [Effect] = key == "a" ? [.click(updated[8], .left)] : []
    precondition(run.key(key) == leave + click)
    precondition(run.state == .idle)
}
var labels = NavReducer()
precondition(labels.key("f") == enter)
precondition(labels.key("A", mods: .shift) == [])
precondition(labels.key("a") == [])
precondition(labels.scanned(1, targets: ten) == [.show(old)])
precondition(labels.key("l", editable: true) == [.narrow("l")])
precondition(labels.scanned(1, targets: more.reversed()) == [.show(expanded), .narrow("l")])
precondition(labels.key("a", editable: true) == leave + [.click(more[8], .left)])

for changed in [targets(9), targets(10, kind: .link), targets(10, title: "New")] {
    var run = NavReducer()
    precondition(run.key("f") == enter)
    precondition(run.scanned(1, targets: ten) == [.show(old)])
    precondition(run.key("f", isRepeat: true) == [])
    precondition(run.key("l") == [.narrow("l")])
    precondition(run.scanned(1, targets: changed) == leave)
}

var keys = NavReducer()
precondition(keys.key("g") == [] && keys.key("a", mods: .command) == nil && keys.state == .idle)
precondition(keys.key("F") == enter && keys.state == .waiting(.left))
precondition(keys.scanned(1, targets: ten) == [.show(old)])
precondition(keys.key("A", mods: .shift) == leave)
precondition(keys.key("r") == [.takeKeys, .scan(2)])
precondition(keys.scanned(2, targets: ten) == [.show(old)])
precondition(keys.scanned(1, targets: []) == [] && keys.state == .showing(.right, old, ""))
precondition(keys.scanned(2, targets: []) == leave)

let partial = Hint.assign(targets(25))
let full = Hint.assign(targets(200), keeping: partial)
for hint in partial where hint.text.count == 2 {
    precondition(full.contains(hint))
}

let seventeen = Hint.assign(targets(17))
let eighteen = Hint.assign(targets(18), keeping: seventeen)
var growth = NavReducer()
precondition(growth.key("f") == enter)
precondition(growth.scanned(1, targets: targets(17)) == [.show(seventeen)])
precondition(growth.key("l") == [.narrow("l")])
precondition(growth.scanned(1, targets: targets(18)) == [.show(eighteen), .narrow("l")])
precondition(seventeen.filter(eighteen.contains).count == 16)
precondition(growth.key("d") == leave + [.click(targets(17)[10], .left)])

var shrink = NavReducer()
precondition(shrink.key("j", isRepeat: true) == [.scroll(.down)])
precondition(shrink.key("f") == enter)
precondition(shrink.scanned(1, targets: targets(17)) == [.show(seventeen)])
precondition(shrink.key("f", isRepeat: true) == [])
precondition(shrink.key("l", editable: true) == [.narrow("l")])
let reduced = Hint.assign(ten, keeping: seventeen)
precondition(shrink.scanned(1, targets: ten) == [.show(reduced), .narrow("l")])
precondition(shrink.key("d", editable: true) == leave)
let page = Hint.assign(targets(16))
let loaded = Hint.assign(targets(67), keeping: page)
precondition(page.filter(loaded.contains).count == 9)
precondition(Hint.assign(targets(67).reversed(), keeping: loaded) == loaded)
precondition(!NavReducer().isActive)
var busy = NavReducer()
precondition(busy.key("g") == [] && !busy.isActive)
precondition(busy.key("f") == enter && busy.isActive)
precondition(busy.scanned(1, targets: one) == [.show(Hint.assign(one))] && busy.isActive)

// The navigation state, by the shortcut as a keyboard sends it.
func press(_ key: Int, _ flags: CGEventFlags, isRepeat: Bool = false) -> KeyEvent {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: true)!
    event.flags = flags
    event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
    return KeyEvent(cgType: .keyDown, cgEvent: event)!
}
extension NavReducer {
    /// As the controller hands a key over.
    mutating func key(_ event: KeyEvent) -> [Effect]? {
        key(event.characters, mods: event.mods, editable: true, isRepeat: event.isRepeat, enters: NavReducer.enters(event))
    }
}
let backslash = press(42, .maskControl)
func navigating() -> NavReducer {
    var nav = NavReducer()
    precondition(nav.key(backslash) == [.takeKeys, .navigating(true)] && nav.isNavigating && nav.isActive, "one press, from a text field")
    return nav
}
// ⌃← and ⌃→ give ⌃\'s and ⌃]'s characters, and ⌘⇧Space is the app's.
let arrows: CGEventFlags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
for other in [press(123, arrows), press(124, arrows), press(42, [.maskControl, .maskShift]), press(42, [.maskControl, .maskCommand]),
              press(42, [.maskControl, .maskAlternate]), press(42, []), press(33, .maskControl), press(49, [.maskCommand, .maskShift])] {
    var nav = NavReducer()
    precondition(nav.key(other) == nil && !nav.isActive, "key \(other.keyCode) starts nothing")
}
var state = navigating()
for (key, direction) in scrolls {
    precondition(state.key(key, mods: key == "G" ? .shift : [], editable: true) == [.scroll(direction)])
}
precondition(state.key("g", editable: true) == [] && state.key("g", editable: true) == [.scroll(.top)])
for (index, (text, mods, action)) in clicks.enumerated() {
    let scan = index + 1
    precondition(state.key(text, mods: mods, editable: true) == [.scan(scan)])
    precondition(state.scanned(scan, targets: one) == [.show(Hint.assign(one))])
    precondition(state.key("a", editable: true) == [.hide, .click(one[0], action)] && state.isNavigating, "a click goes on")
}
// What is no command reaches no field; ⌘ and ⌃ with an arrow are the app's and the system's.
let others: [(String, Mods)] = [
    ("x", []), ("X", .shift), ("\r", []), ("\t", []), (backspace, []), ("å", .option), ("\u{0b}", .control), ("\u{1d}", .fn), ("\u{1d}", .control)
]
for (text, mods) in others {
    precondition(state.key(text, mods: mods, editable: true) == [.beep])
    precondition(state.key(text, mods: mods, editable: true, isRepeat: true).map { $0.isEmpty || $0 == [.beep] } == true)
}
precondition(state.key("c", mods: .command) == nil && state.key(press(49, [.maskCommand, .maskShift])) == nil && state.isNavigating)
precondition(state.key(press(123, arrows)) == nil && state.key(press(124, arrows)) == nil && state.isNavigating)
precondition(state.key(backslash) == [] && state.key(press(42, .maskControl, isRepeat: true)) == [] && state.isNavigating)
// Esc puts labels away first, and an empty or late scan ends only them.
precondition(state.key("f") == [.scan(5)] && state.key(escape) == [.hide] && state.isNavigating)
precondition(state.scanned(5, targets: one) == [])
precondition(state.key("f") == [.scan(6)] && state.scanned(6, targets: []) == [.hide] && state.isNavigating)
precondition(state.key("f") == [.scan(7)] && state.key(backslash) == [.hide, .navigating(true)] && state.isNavigating)
precondition(state.key("f") == [.scan(8)] && state.scanned(8, targets: ten) == [.show(old)])
precondition(state.key("a", mods: .option) == [.hide, .beep] && state.isNavigating)
precondition(state.cancel() == [] && state.isNavigating)
for key in [escape, "i"] {
    var run = navigating()
    precondition(run.key("g") == [] && run.key(key, isRepeat: true) == [] && run.isNavigating)
    let insert: [Effect] = key == "i" ? [.insert] : []
    precondition(run.key(key, editable: true) == [.navigating(false), .releaseKeys] + insert && !run.isActive)
    precondition(run.key(key, editable: true) == nil, "the next one is typed")
}
for typed in ["", "l"] {
    var run = navigating()
    precondition(run.key("f") == [.scan(1)] && run.scanned(1, targets: ten) == [.show(old)])
    if !typed.isEmpty { precondition(run.key(typed) == [.narrow(typed)]) }
    precondition(run.key("i", isRepeat: true) == [] && run.isNavigating)
    precondition(run.key("i") == [.hide, .navigating(false), .releaseKeys, .insert] && !run.isActive, "i leaves from under labels too")
}
var scanning = navigating()
precondition(scanning.key("f") == [.scan(1)] && scanning.key("i") == [.hide, .navigating(false), .releaseKeys, .insert])

let field = targets(1, kind: .field)
var toField = navigating()
precondition(toField.key("f") == [.scan(1)] && toField.scanned(1, targets: field) == [.show(Hint.assign(field))])
precondition(toField.key("a") == [.hide, .navigating(false), .releaseKeys, .click(field[0], .left)] && !toField.isActive)
var lost = navigating()
precondition(lost.key("f") == [.scan(1)] && lost.leave() == [.hide, .navigating(false), .releaseKeys] && !lost.isActive)
precondition(lost.leave() == [])

// Over a letter's labels, or while they are looked for, it puts them away and starts the state; held down, it does not.
for isShown in [false, true] {
    var run = NavReducer()
    precondition(run.key("f") == enter)
    if isShown { precondition(run.scanned(1, targets: ten) == [.show(old)]) }
    precondition(run.key(press(42, .maskControl, isRepeat: true)) == [] && !run.isNavigating)
    precondition(run.key(press(49, [.maskCommand, .maskShift])) == nil, "⌘⇧Space goes to the app")
    precondition(run.key(backslash) == [.hide, .navigating(true)] && run.isNavigating)
}

// Scroll areas: a sidebar, a page, and a box in the page.
func area(_ visible: CGRect, of frame: CGRect? = nil) -> ScrollArea {
    ScrollArea(id: ClickableID(epoch: 1, index: 0), frame: frame ?? visible, visible: [visible], hitPoint: CGPoint(x: visible.midX, y: visible.minY + 100))
}
let sidebar = area(CGRect(x: 0, y: 0, width: 200, height: 800))
let document = area(CGRect(x: 200, y: 50, width: 800, height: 750), of: CGRect(x: 200, y: 50, width: 800, height: 9000))
let box = area(CGRect(x: 300, y: 100, width: 300, height: 200))
let inBox = CGPoint(x: 310, y: 110), inPage = CGPoint(x: 900, y: 700), beyond = CGPoint(x: 900, y: 900)
for areas in [[sidebar, document, box], [box, document, sidebar]] {
    precondition(ScrollSpot(among: areas, pointer: inBox).map { $0.point == inBox && $0.height == 200 } == true)
    precondition(ScrollSpot(among: areas, pointer: inPage).map { $0.point == inPage && $0.height == 750 } == true)
    for pointer in [nil, beyond] {
        precondition(ScrollSpot(among: areas, pointer: pointer).map { $0.point == document.hitPoint && $0.height == 750 } == true)
    }
}
precondition(ScrollSpot(among: [], pointer: inBox) == nil)
// As in the scanner's fixture clips.json: the outer area hides the lower half of the inner one.
let outer = area(CGRect(x: 120, y: 120, width: 300, height: 200))
let inner = area(CGRect(x: 140, y: 220, width: 200, height: 100), of: CGRect(x: 140, y: 220, width: 200, height: 200))
let hidden = area(CGRect(x: 0, y: 0, width: 100, height: 100), of: CGRect(x: 0, y: 0, width: 5000, height: 5000))
precondition(ScrollSpot(among: [outer, inner, hidden], pointer: CGPoint(x: 200, y: 350))?.point == outer.hitPoint)

// Where a click goes: a native target's point while it stays in place; on a page, only what the app confirms.
func link(_ frame: CGRect, _ kind: Clickable.Kind = .link, isWeb: Bool = true) -> Clickable {
    Clickable(id: ClickableID(epoch: 1, index: 0), frame: frame, hitPoint: CGPoint(x: frame.midX, y: frame.midY),
              kind: kind, role: "AXLink", subrole: nil, title: nil, inWebContent: isWeb)
}
let line = CGRect(x: 100, y: 100, width: 80, height: 18), lines = CGRect(x: 100, y: 100, width: 300, height: 40)
for target in [link(line, .button), link(lines, .button), link(lines, isWeb: false)] {
    let aim = ClickPoints(on: target, now: target.frame), gone = ClickPoints(on: target, now: nil)
    precondition(aim.isCertain == !target.inWebContent && aim.points == [target.hitPoint])
    precondition(!gone.isCertain && gone.points == aim.points)
}
for frame in [line, lines] {
    let aim = ClickPoints(on: link(frame), now: frame)
    precondition(!aim.isCertain && aim.points.count == 3 && aim.points.allSatisfy(frame.contains))
    precondition(aim.points[1].y > frame.midY && aim.points[2].y < frame.midY)
}
let moved = ClickPoints(on: link(line, isWeb: false), now: line.offsetBy(dx: 0, dy: 60))
precondition(!moved.isCertain && moved.points == [CGPoint(x: line.midX, y: line.midY + 60)])

let picked = ScrollSpot(among: [document, box], pointer: inBox, chosen: document)
precondition(picked?.point == document.hitPoint && picked?.height == 750, "the chosen page takes precedence over its child")
precondition(ScrollSpot(among: [sidebar, document], pointer: inPage, chosen: sidebar)?.point == sidebar.hitPoint)
precondition(ScrollSpot(among: [sidebar, document], pointer: nil, chosen: sidebar) { _, _ in false } == nil)

var picker = NavReducer()
precondition(picker.key("s", editable: true) == nil)
precondition(picker.key("s") == enter, "s must grab the keys and start scanning")
precondition(picker.key(escape) == [.releaseKeys])
precondition(picker.key("s", isRepeat: true) == [])
precondition(picker.key("s") == [.takeKeys, .scan(2)])
precondition(picker.scanned(1, targets: [], panes: 1) == [])
precondition(picker.scanned(2, targets: one, panes: 0) == [.releaseKeys, .beep])
precondition(picker.key("s") == [.takeKeys, .scan(3)])
precondition(picker.scanned(3, targets: [], panes: 1) == [.releaseKeys, .choose(0)])
precondition(picker.key("s") == [.takeKeys, .scan(4)])
precondition(picker.scanned(4, targets: [], panes: 2) == [.showPanes(["a", "s"])])
precondition(picker.key("s") == leave + [.choose(1)] && !picker.isActive)
precondition(picker.key(backslash) == [.takeKeys, .navigating(true)])
for (i, key) in [escape, "z", "l", "i"].enumerated() {
    let token = 5 + i
    precondition(picker.key("s", editable: true) == [.scan(token)] && picker.pickingPane)
    precondition(picker.scanned(token, targets: [], panes: 10) == [.showPanes(Hint.labels(count: 10))])
    precondition(picker.key("l") == [.narrow("l")] && picker.key(backspace) == [.narrow("")])
    if key == "l" {
        precondition(picker.key("l") == [.narrow("l")] && picker.key("s") == [.hide, .choose(9)])
    } else if key == "i" {
        precondition(picker.key(key) == [.hide, .navigating(false), .releaseKeys, .insert] && !picker.isActive)
    } else {
        precondition(picker.key(key) == [.hide] && picker.isNavigating)
    }
}
var partialScan = NavReducer()
precondition(partialScan.key("s") == enter)
precondition(partialScan.scanned(1, targets: [], panes: 1, partial: true) == [.showPanes(["a"])])
precondition(partialScan.key("a") == leave + [.choose(0)])

precondition(outer.isClear(of: []) && outer.isClear(of: [CGRect(x: outer.hitPoint.x + 61, y: 0, width: 400, height: 900)]))
precondition(!outer.isClear(of: [CGRect(x: outer.hitPoint.x + 20, y: 0, width: 400, height: 900)]), "a frame that moves may have come to the point")
precondition(!outer.isClear(of: [CGRect(origin: outer.hitPoint, size: CGSize(width: 9, height: 9))]), "a frame has come to the point")
precondition(!outer.isClear(of: [nil]), "a frame that did not answer may be at the point")

// A gesture keeps what it began on, and all that it cannot take waits for its end; a gesture waits for the frames that a jump has moved.
let start = ContinuousClock.now
func after(_ ms: Int) -> ContinuousClock.Instant { start + .milliseconds(ms) }
var pace = ScrollPace()
precondition(pace.wait(for: .bottom, at: start) == nil)
pace.went(.halfDown, at: start)
precondition(pace.wait(for: .up, at: after(30)) == nil && pace.wait(for: .down, at: after(230)) == nil, "keys of one gesture")
precondition(pace.wait(for: .right, at: after(30)) == after(250), "a gesture keeps to its axis")
precondition(pace.wait(for: .bottom, at: after(30)) == after(250), "a jump in a gesture")
pace.ended(at: after(210))
precondition(pace.wait(for: .down, at: after(215)) == after(260), "a gesture right after another")
precondition(pace.wait(for: .top, at: after(215)) == after(260) && pace.wait(for: .down, at: after(260)) == nil)
pace.went(.top, at: start)
precondition(pace.wait(for: .bottom, at: start) == nil)
precondition(pace.wait(for: .down, at: after(5)) == after(200), "a gesture right after a jump")
precondition(pace.wait(for: .down, at: after(200)) == nil)
var waiting: [NavReducer.Scroll] = [.bottom]
for scroll in [.down, .right, .top, .halfDown] as [NavReducer.Scroll] { waiting.queue(scroll) }
precondition(waiting == [.right, .top, .halfDown], "the last jump wins")
print("Navigation tests passed")
