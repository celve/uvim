import ApplicationServices

/// A mouse click, and what can stand in for it where the mouse cannot reach.
public struct PointerClick: Equatable, Sendable {
    public enum Button: Sendable { case left, right }

    public let button: Button
    public let count: Int
    public let flags: CGEventFlags

    public init(_ button: Button = .left, count: Int = 1, flags: CGEventFlags = []) {
        self.button = button
        self.count = max(1, count)
        self.flags = flags
    }

    public static let left = PointerClick()
    public static let right = PointerClick(.right)
    public static let double = PointerClick(count: 2)
    public static let command = PointerClick(flags: .maskCommand)

    struct Press: Equatable {
        let type: CGEventType
        let clickState: Int64
    }

    /// Both events of a mouse's nth click carry n.
    var presses: [Press] {
        let (down, up): (CGEventType, CGEventType) = button == .left ? (.leftMouseDown, .leftMouseUp) : (.rightMouseDown, .rightMouseUp)
        return (1...Int64(count)).flatMap { [Press(type: down, clickState: $0), Press(type: up, clickState: $0)] }
    }

    enum Route: Equatable {
        case mouse
        case action(String)
        case none
    }

    /// `top` is the process whose window is frontmost at the point, nil when none is there; `owners` are those the target may belong to.
    /// `isShown` is false when its own window has something else at its place, whose menu WebKit would show for the target's.
    func route(top: pid_t?, owners: Set<pid_t>, isShown: Bool = true) -> Route {
        if let top, owners.contains(top) { return .mouse }
        guard count == 1, flags.isEmpty, button == .left || isShown else { return .none }
        return .action(button == .left ? kAXPressAction : kAXShowMenuAction)
    }
}
