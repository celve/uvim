import CoreGraphics

func press(_ code: CGKeyCode, repeats: Bool = false) -> KeyEvent {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!
    event.setIntegerValueField(.keyboardEventAutorepeat, value: repeats ? 1 : 0)
    return KeyEvent(cgType: .keyDown, cgEvent: event)!
}

let key = press(3)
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
        navigation = handlers.register(.trigger) { [unowned self] _ in seen.append("navigation"); duringKey(); return consumes }
        editor = handlers.register(.editor) { [unowned self] _ in seen.append("editor"); return false }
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
    ending = first.handlers.register(.editor) { _ in first.handlers.release(ending); return true }
    expect(first.handlers.grab(ending, in: app) { _ in } && first.press().isEmpty, "nor do later handlers see it")

    let held = Bench()
    expect(held.press() == everyone && held.press(app, press(3, repeats: true)) == everyone, "with no grab a consumed key repeats as ever")
    held.duringKey = { held.handlers.release(held.navigation) }
    expect(held.grab() && held.press() == ["navigation"])
    held.consumes = false
    expect(held.handlers.dispatch(press(3, repeats: true)) { app } && held.press(app, press(3, repeats: true)).isEmpty,
           "a key still down when it ended the grab repeats for nobody")
    expect(held.press(app, press(4, repeats: true)) == everyone, "another key's repeats are everyone's")
    expect(held.press(app, press(3, repeats: true)) == everyone, "and end the wait for the first")
    held.consumes = true
    expect(held.grab() && held.press() == ["navigation"] && held.press() == everyone, "pressed anew, the key is everyone's")
    held.consumes = false
    expect(held.grab() && held.press() == ["navigation"] && held.press(app, press(3, repeats: true)) == everyone,
           "a key the holder let through goes on repeating")

    let again = Bench()
    expect(again.handlers.grab(again.navigation, in: app) { _ in expect(!again.handlers.isGrabbed && again.grab()) })
    again.handlers.lose(.tapReset)
    expect(again.handlers.isGrabbed, "a holder may grab again from its loss")
}

/// As another layout sends it: `j` from the key with code 8.
func testHeldKey() {
    let source = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: true)!
    source.keyboardSetUnicodeString(stringLength: 1, unicodeString: [0x6A])
    source.timestamp = 1_234_567
    precondition(KeyEvent(cgType: .keyDown, cgEvent: source)?.time == 1_234_567)
    let held = HeldKey(down: source.copy()!, pid: 1)
    for (isDown, kinds) in [(true, [CGEventType.keyDown]), (false, [.keyDown, .keyUp])] {
        let events = held.events(isDown: isDown)
        precondition(events.map(\.type) == kinds, "a key-up only for a key already let go")
        for event in events {
            let key = KeyEvent(cgType: event.type, cgEvent: event)!
            precondition(key.keyCode == 8 && key.characters == "j" && key.mods.isEmpty && !key.isRepeat, "as it came")
        }
    }
}

MainActor.assumeIsolated { testKeyHandlers() }
testHeldKey()
print("Key handler tests passed")
