import AppKit
import Core

/// The window server's answers, which take no permission and wait on no app.
enum ScreenWindows {
    /// Empty when the list is refused, as it is outside a login session.
    static func stack() -> WindowStack {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return WindowStack(windows: list.compactMap { info in
            guard let number = info[kCGWindowNumber as String] as? Int, let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return WindowStack.Window(number: number, pid: pid, frame: frame)
        })
    }

    /// Nil when `stack` does not hold the window.
    static func occluders(above frame: CGRect, of pid: pid_t, in stack: WindowStack = stack(), screens: [CGRect], hits: HitTests) -> [Occluder]? {
        stack.position(of: pid, frame: frame).map { stack.occluders(above: $0, except: getpid(), screens: screens, hits: hits) }
    }

    /// The window at `point`, if the app says that it is the one `element` is in.
    static func number(of element: AXUIElement, at point: CGPoint, in pid: pid_t) -> Int? {
        let reader = AXReader(deadline: .now + .milliseconds(50), messagingTimeout: 0.05)
        func window(_ element: AXUIElement) -> AXUIElement? { reader.attributes([kAXWindowAttribute], of: element).element(0) }
        guard let own = window(element), let hit = reader.element(at: point, of: AXUIElementCreateApplication(pid)),
              CFEqual(window(hit) ?? hit, own) else { return nil }
        return number(at: point, behind: 0)
    }

    /// The first window behind `front` that a click at `point` would land on: one that ignores the mouse or is clear there does not count.
    static func number(at point: CGPoint, behind front: Int) -> Int {
        // AppKit measures up from the bottom of the display with the menu bar.
        let flipped = NSPoint(x: point.x, y: CGDisplayBounds(CGMainDisplayID()).height - point.y)
        return windowNumber(flipped, front)
    }

    /// Marked for the main thread with the rest of NSWindow, but it only asks the window server.
    private static let windowNumber = unsafeBitCast(
        NSWindow.windowNumber(at:belowWindowWithWindowNumber:) as @MainActor (NSPoint, Int) -> Int, to: ((NSPoint, Int) -> Int).self
    )
}
