import AppKit

/// The window server's answers, which take no permission and wait on no app.
enum ScreenWindows {
    /// What may hide the window with this frame, and the numbers it may have. Nil when the list is refused, as it is outside a login session, or does not hold the window.
    static func occluders(above frame: CGRect, of pid: pid_t, screens: [CGRect], hits: HitTests) -> (above: [Occluder], own: [Int])? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let stack = WindowStack(windows: list.compactMap { info in
            guard let number = info[kCGWindowNumber as String] as? Int, let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return WindowStack.Window(number: number, pid: pid, frame: frame)
        })
        return stack.position(of: pid, frame: frame).map {
            (stack.occluders(above: $0, except: getpid(), screens: screens, hits: hits), stack.twins(of: $0))
        }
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
