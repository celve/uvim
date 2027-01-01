import CoreGraphics

func keyEvent(_ code: CGKeyCode, repeats: Bool = false, at time: UInt64 = 0) -> KeyEvent {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
    event.setIntegerValueField(.keyboardEventAutorepeat, value: repeats ? 1 : 0)
    event.timestamp = time
    return KeyEvent(cgType: .keyDown, cgEvent: event)!
}

let key = keyEvent(3)
/// `precondition` cannot read the main actor's state in its autoclosure.
func expect(_ holds: Bool, _ what: String = "", line: UInt = #line) { precondition(holds, what, line: line) }

let app = KeyHandlers.Surroundings(app: 1)

/// An editor and a navigation handler on one hub, and what each saw.
@MainActor final class Bench {
    let handlers = KeyHandlers()
    var seen: [String] = []
    var losses: [KeyHandlers.GrabLoss] = []
    var consumes = true
    var duringKey: () -> Void = {}
    var editor: KeyHandlers.Token!, navigation: KeyHandlers.Token!

    init() {
        navigation = handlers.register(.trigger) { [unowned self] _ in seen.append("navigation"); duringKey(); return consumes ? .take : .pass }
        editor = handlers.register(.editor) { [unowned self] _ in seen.append("editor"); return .pass }
    }

    func grab(_ now: KeyHandlers.Surroundings = app) -> Bool { handlers.grab(navigation, in: now) { [unowned self] in losses.append($0) } }

    func press(_ now: KeyHandlers.Surroundings = app, _ event: KeyEvent = key) -> [String] {
        seen = []
        _ = handlers.dispatch(event) { now }
        return seen
    }
}

let everyone = ["editor", "navigation"]

@MainActor func testKeyHandlers() {
    let order = Bench()
    expect(order.press() == everyone, "by priority, whatever order they registered in")
    expect(order.handlers.dispatch(key) { app }, "one vote consumes")
    expect(order.grab() && order.press() == ["navigation"], "the holder alone sees keys")
    order.consumes = false
    expect(!order.handlers.dispatch(key) { app }, "the holder's vote decides whether the app gets the key")
    expect(!order.handlers.grab(order.editor, in: app) { _ in }, "one holder at a time")
    expect(order.press() == ["navigation"] && order.grab(), "a refused grab changes nothing, and the holder may ask again")
    order.handlers.release(order.editor)
    expect(order.press() == ["navigation"], "only the holder releases")
    order.handlers.release(order.navigation)
    expect(order.press() == everyone && order.losses.isEmpty, "a release the holder asked for is no loss")

    let gone = Bench()
    expect(gone.grab())
    gone.handlers.unregister(gone.navigation)
    expect(!gone.handlers.isGrabbed && gone.press() == ["editor"], "an unregistered holder keeps nothing")
    expect(!gone.grab(), "nor can it grab again")

    let switched = Bench()
    expect(switched.grab() && switched.press(.init(app: 2)) == everyone, "the first key in another app is everyone's")
    expect(switched.losses == [.appChanged] && switched.press() == everyone, "coming back does not restore it")

    let secured = Bench()
    expect(!secured.grab(.init(app: 1, secureInput: true)), "no grab under secure input")
    expect(secured.grab())
    secured.handlers.recheck(app)
    expect(secured.handlers.isGrabbed, "a check with nothing changed keeps it")
    secured.handlers.recheck(.init(app: 1, secureInput: true))
    expect(secured.losses == [.secureInput] && secured.press() == everyone, "secure input ends it with no key")

    let reset = Bench()
    expect(reset.grab())
    reset.handlers.lose(.tapReset)
    reset.handlers.lose(.tapReset)
    expect(reset.losses == [.tapReset] && reset.press() == everyone, "the holder hears of a loss once")

    let inside = Bench()
    inside.duringKey = { expect(inside.grab()) }
    expect(inside.press() == everyone, "a grab taken by a handler starts at the next key")
    inside.duringKey = { inside.handlers.release(inside.navigation) }
    expect(inside.press() == ["navigation"], "the key that ends a grab is still the holder's alone")
    inside.duringKey = { inside.handlers.unregister(inside.navigation) }
    expect(inside.press() == everyone && inside.press() == ["editor"])

    let first = Bench()
    var ending: KeyHandlers.Token!
    ending = first.handlers.register(.editor) { _ in first.handlers.release(ending); return .take }
    expect(first.handlers.grab(ending, in: app) { _ in } && first.press().isEmpty, "nor do later handlers see it")

    let held = Bench()
    expect(held.press() == everyone && held.press(app, keyEvent(3, repeats: true)) == everyone, "with no grab a consumed key repeats as ever")
    held.duringKey = { held.handlers.release(held.navigation) }
    expect(held.grab() && held.press() == ["navigation"])
    held.consumes = false
    expect(held.handlers.dispatch(keyEvent(3, repeats: true)) { app } && held.press(app, keyEvent(3, repeats: true)).isEmpty,
           "a key still down when it ended the grab repeats for nobody")
    expect(held.press(app, keyEvent(4, repeats: true)) == everyone, "another key's repeats are everyone's")
    expect(held.press(app, keyEvent(3, repeats: true)) == everyone, "and end the wait for the first")
    held.consumes = true
    expect(held.grab() && held.press() == ["navigation"] && held.press() == everyone, "pressed anew, the key is everyone's")
    held.consumes = false
    expect(held.grab() && held.press() == ["navigation"] && held.press(app, keyEvent(3, repeats: true)) == everyone,
           "a key the holder let through goes on repeating")

    let again = Bench()
    expect(again.handlers.grab(again.navigation, in: app) { _ in expect(!again.handlers.isGrabbed && again.grab()) })
    again.handlers.lose(.tapReset)
    expect(again.handlers.isGrabbed, "a holder may grab again from its loss")
}

/// A handler that may hold keys, another beside it, and what the app, the other taps and the holder each got, in order.
@MainActor final class Holder: KeyKeeper {
    let handlers = KeyHandlers()
    var happened: [String] = []
    var keyboardOwner: pid_t? = 7
    var canKeep = true
    var uptime: UInt64 = 1_000
    /// What the press tap goes by, and the time the clock has to run.
    var isKeeping = false
    var wait: UInt64?
    var answer: (KeyEvent) -> KeyVerdict = { .hold(for: 7, until: $0.time + 200) }
    var other = KeyVerdict.pass
    var editor: KeyHandlers.Token!, second: KeyHandlers.Token!

    init() {
        handlers.keeper = self
        editor = handlers.register(.editor, onGiveBack: { [unowned self] in
            expect(handlers.held(by: editor) == nil)
            happened.append("heard \($0.key.keyCode)")
        }, { [unowned self] in happened.append("saw \($0.keyCode)"); return answer($0) })
        second = handlers.register(.trigger, onGiveBack: { [unowned self] _ in happened.append("second heard") }, { [unowned self] _ in
            happened.append("second")
            return other
        })
    }

    func keep(_ key: HeldKey, for wait: UInt64) -> Bool {
        isKeeping = canKeep
        self.wait = wait
        return canKeep
    }

    func settle(_ key: HeldKey, _ route: GiveBack?) {
        isKeeping = false
        if let route { happened.append("\(key.key.keyCode) \(route == .inOrder ? "at the tap" : "to \(key.pid)")") }
    }

    var held: Int? { handlers.held(by: editor)?.key.keyCode }

    /// What a key made happen, `app` last where the app gets the key itself.
    func press(_ code: CGKeyCode) -> [String] {
        happened = []
        let isKept = handlers.dispatch(keyEvent(code, at: 1_000)) { app }
        return happened + (isKept ? [] : ["app"])
    }

    func after(_ body: () -> Void) -> [String] {
        happened = []
        body()
        return happened
    }
}

@MainActor func testHold() {
    func holding() -> Holder {
        let hub = Holder()
        expect(hub.press(38) == ["saw 38", "second"] && hub.held == 38 && hub.isKeeping, "the app does not get it, and each handler saw it once")
        expect(hub.handlers.held(by: hub.second) == nil, "it is its holder's alone")
        return hub
    }

    let settles = holding()
    settles.answer = { _ in settles.handlers.giveBack(settles.editor); settles.happened.append("returns"); return .pass }
    expect(settles.press(0) == ["saw 0", "38 at the tap", "heard 38", "returns", "second", "app"], "before the next key, heard of at once")
    expect(settles.held == nil && !settles.isKeeping && settles.press(0) == ["saw 0", "returns", "second", "app"], "and once")

    let drops = holding()
    drops.answer = { _ in drops.handlers.drop(drops.editor); return .take }
    expect(drops.press(40) == ["saw 40", "second"] && drops.held == nil && !drops.isKeeping, "no app gets a dropped key, and nobody hears")

    let forgets = holding()
    forgets.answer = { _ in .pass }
    expect(forgets.press(0) == ["saw 0", "second", "38 at the tap", "heard 38", "app"], "the hub settles what its holder does not")
    let taken = holding()
    taken.answer = { _ in .take }
    expect(taken.press(0) == ["saw 0", "second", "38 at the tap", "heard 38"], "before a key uvim keeps too")
    let grabbed = holding()
    expect(grabbed.handlers.grab(grabbed.second, in: app) { _ in } && grabbed.press(0) == ["second", "38 at the tap", "heard 38", "app"],
           "where a grab keeps the key from its holder too")

    let again = holding()
    expect(again.press(39) == ["saw 39", "second", "38 at the tap", "heard 38"] && again.held == 39 && again.isKeeping,
           "a second hold gives the first back before it")

    let late = holding()
    expect(late.after(late.handlers.giveBackHeld) == ["38 to 7", "heard 38"], "time up, a mouse press and a tap reset: no key is in hand")
    expect(late.after(late.handlers.giveBackHeld) == [] && late.held == nil, "a late one does nothing")
    let dropped = holding()
    dropped.handlers.drop(dropped.editor)
    expect(dropped.after(dropped.handlers.giveBackHeld) == [] && dropped.after { dropped.handlers.giveBack(dropped.editor) } == [])
    let leaves = holding()
    expect(leaves.after { leaves.handlers.unregister(leaves.editor) } == ["38 to 7", "heard 38"] && leaves.press(0) == ["second", "app"])

    for (owner, route, place) in [(7, .inOrder, "at the tap"), (8, .inOrder, "to 7"), (nil, .inOrder, "to 7"), (7, .direct, "to 7")] as [(pid_t?, GiveBack, String)] {
        let routed = holding()
        routed.keyboardOwner = owner
        routed.answer = { _ in routed.handlers.giveBack(routed.editor, route); return .pass }
        expect(routed.press(0) == ["saw 0", "38 \(place)", "heard 38", "second", "app"], "owner \(String(describing: owner)), \(route)")
    }
    let outside = holding()
    expect(outside.after { outside.handlers.giveBack(outside.editor) } == ["38 to 7", "heard 38"], "with no key in hand, to its own app")
    let others = holding()
    expect(others.after { others.handlers.giveBack(others.second); others.handlers.drop(others.second) } == [] && others.held == 38,
           "only its holder settles it")

    for (age, wait) in [(0, 200), (21, 179), (180, 20), (200, 0), (225, 0)] as [(UInt64, UInt64)] {
        let aged = Holder()
        aged.uptime += age
        expect(aged.press(38) == ["saw 38", "second"] && aged.wait == wait, "a key \(age) old is held for what is left, not \(aged.wait ?? 0)")
        expect(aged.after(aged.handlers.giveBackHeld) == ["38 to 7", "heard 38"], "and then given back once, as its holder hears")
    }

    let outvoted = Holder()
    outvoted.other = .take
    expect(outvoted.press(38) == ["saw 38", "second"] && outvoted.held == nil && !outvoted.isKeeping, "a take beats a hold")
    let both = Holder()
    both.other = .hold(for: 9, until: 1)
    expect(both.press(38) == ["saw 38", "second"] && both.held == 38 && both.handlers.held(by: both.editor)?.pid == 7, "the higher priority's hold counts")
    let cannot = Holder()
    cannot.canKeep = false
    expect(cannot.press(38) == ["saw 38", "second", "app"] && cannot.held == nil, "a key it cannot keep is the app's")
}

/// As another layout sends it: `j` from the key with code 8.
func testHeldEvents() {
    let source = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: true)!
    source.keyboardSetUnicodeString(stringLength: 1, unicodeString: [0x6A])
    source.timestamp = 1_234_567
    precondition(KeyEvent(cgType: .keyDown, cgEvent: source)?.time == 1_234_567)
    for (isDown, kinds) in [(true, [CGEventType.keyDown]), (false, [.keyDown, .keyUp])] {
        let events = HeldKey.events(source.copy()!, isDown: isDown)
        precondition(events.map(\.type) == kinds, "a key-up only for a key already let go")
        for event in events {
            let key = KeyEvent(cgType: event.type, cgEvent: event)!
            precondition(key.keyCode == 8 && key.characters == "j" && key.mods.isEmpty && !key.isRepeat, "as it came")
        }
    }
}

MainActor.assumeIsolated {
    testKeyHandlers()
    testHold()
}
testHeldEvents()
print("Key handler tests passed")
