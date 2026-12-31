import CoreGraphics

func presses(_ click: PointerClick) -> [PointerClick.Press] { click.presses }
func press(_ type: CGEventType, _ clickState: Int64) -> PointerClick.Press { .init(type: type, clickState: clickState) }

precondition(presses(.left) == [press(.leftMouseDown, 1), press(.leftMouseUp, 1)])
precondition(presses(.right) == [press(.rightMouseDown, 1), press(.rightMouseUp, 1)])
precondition(presses(.command) == presses(.left), "the modifier is a flag on the same two events")
precondition(PointerClick.command.flags == .maskCommand && PointerClick.left.flags.isEmpty)
precondition(presses(.double) == [
    press(.leftMouseDown, 1), press(.leftMouseUp, 1), press(.leftMouseDown, 2), press(.leftMouseUp, 2),
], "an app tells a double click by the second click's count")
precondition(presses(PointerClick(count: 0)) == presses(.left))

let app: pid_t = 10, helper: pid_t = 11, other: pid_t = 12
for click in [PointerClick.left, .right, .double, .command] {
    precondition(click.route(top: app, owners: [app]) == .mouse)
    precondition(click.route(top: helper, owners: [app, helper]) == .mouse, "a sheet another process hosts is still the app's")
}
for top in [other, nil] {
    precondition(PointerClick.left.route(top: top, owners: [app, helper]) == .action("AXPress"))
    precondition(PointerClick.right.route(top: top, owners: [app, helper]) == .action("AXShowMenu"))
    for click in [PointerClick.double, .command, PointerClick(.right, count: 2), PointerClick(.right, flags: .maskShift)] {
        precondition(click.route(top: top, owners: [app, helper]) == .none, "no action does what this click would")
    }
}
precondition(PointerClick.left.route(top: nil, owners: [app], isShown: false) == .action("AXPress"), "a press reaches what a page's own card covers")
precondition(PointerClick.right.route(top: nil, owners: [app], isShown: false) == .none, "a menu would be the card's")

print("Pointer tests passed")
