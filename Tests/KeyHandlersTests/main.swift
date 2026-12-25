import CoreGraphics

let key = KeyEvent(cgType: .keyDown, cgEvent: CGEvent(keyboardEventSource: nil, virtualKey: 3, keyDown: true)!)!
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

    func press(_ now: KeyHandlers.Surroundings = app) -> [String] {
        seen = []
        _ = handlers.dispatch(key) { now }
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

    let again = Bench()
    expect(again.handlers.grab(again.navigation, in: app) { _ in expect(!again.handlers.isGrabbed && again.grab()) })
    again.handlers.lose(.tapReset)
    expect(again.handlers.isGrabbed, "a holder may grab again from its loss")
}

MainActor.assumeIsolated { testKeyHandlers() }
print("Key handler tests passed")
