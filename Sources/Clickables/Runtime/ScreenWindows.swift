import AppKit

/// The window server's answers, which take no permission and wait on no app.
enum ScreenWindows {
    /// Nil when the list is refused, as it is outside a login session, or does not hold the window.
    static func covers(above frame: CGRect, of pid: pid_t, hit: (CGPoint) -> Int?) -> WindowStack.Covers? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let stack = WindowStack(windows: list.compactMap { info in
            guard let number = info[kCGWindowNumber as String] as? Int, let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return WindowStack.Window(number: number, pid: pid, frame: frame)
        })
        return stack.position(of: pid, frame: frame).map { stack.covers(above: $0, except: getpid(), hit: hit) }
    }

    /// The window a click at `point` lands on: one that ignores the mouse or is clear there does not count.
    static func number(at point: CGPoint) -> Int {
        // AppKit measures up from the bottom of the display with the menu bar.
        let flipped = NSPoint(x: point.x, y: CGDisplayBounds(CGMainDisplayID()).height - point.y)
        return windowNumber(flipped, 0)
    }

    /// Marked for the main thread with the rest of NSWindow, but it only asks the window server.
    private static let windowNumber = unsafeBitCast(
        NSWindow.windowNumber(at:belowWindowWithWindowNumber:) as @MainActor (NSPoint, Int) -> Int, to: ((NSPoint, Int) -> Int).self
    )
}
