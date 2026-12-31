import ApplicationServices
import Clickables
import Core

enum ClickAim {
    /// How far below a target the element at a point may be.
    private static let depth = 12
    /// How long Chromium, which answers from its last hit test, takes to ask the page; 10 ms was enough on every page tried.
    private static let settling = Duration.milliseconds(20)

    /// Where a click reaches the target now, or nil when it is gone, covered or out of reach, and the target's frame now. Off the main thread, since it waits for the app.
    static func aim(at target: Clickable, _ element: AXUIElement, in pid: pid_t) async -> (point: CGPoint?, frame: CGRect) {
        let reader = AXReader(deadline: .now + .milliseconds(250), messagingTimeout: 0.1)
        let now = reader.attributes([kAXPositionAttribute, kAXSizeAttribute], of: element).frame(position: 0, size: 1), frame = now ?? target.frame
        let aim = ClickPoints(on: target, now: now)
        if aim.isCertain { return (aim.points[0], frame) }
        let app = AXUIElementCreateApplication(pid)
        for point in aim.points {
            if target.inWebContent {
                _ = reader.element(at: point, of: app)
                try? await Task.sleep(for: settling)
            }
            var hit = reader.element(at: point, of: app)
            for _ in 0..<depth {
                guard let node = hit, !CFEqual(node, element) else { break }
                hit = reader.attributes([kAXParentAttribute], of: node).element(0)
            }
            if let hit, CFEqual(hit, element) { return (point, frame) }
        }
        return (nil, frame)
    }
}
