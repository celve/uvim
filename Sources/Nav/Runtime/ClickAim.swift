import ApplicationServices
import Clickables
import Core

enum ClickAim {
    /// How far below a target the element at a point may be.
    private static let depth = 12
    /// How long Chromium, which answers from its last hit test, takes to ask the page; 10 ms was enough on every page tried.
    private static let settling = Duration.milliseconds(20)

    /// Where a click reaches the target now, or nil when it is gone, covered or out of reach. Off the main thread, since it waits for the app.
    static func point(on target: Clickable, _ element: AXUIElement, in pid: pid_t) async -> CGPoint? {
        let reader = AXReader(deadline: .now + .milliseconds(250), messagingTimeout: 0.1)
        let aim = ClickPoints(on: target, now: reader.attributes([kAXPositionAttribute, kAXSizeAttribute], of: element).frame(position: 0, size: 1))
        if aim.isCertain { return aim.points[0] }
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
            if let hit, CFEqual(hit, element) { return point }
        }
        return nil
    }
}
