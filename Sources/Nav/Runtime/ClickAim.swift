import ApplicationServices
import Clickables
import Core

enum ClickAim {
    /// How far below a target the element at a point may be.
    private static let depth = 12

    /// Where a click reaches the target now, or nil when it has moved out of reach. Off the main thread, since it waits for the app.
    static func point(on target: Clickable, _ element: AXUIElement, in pid: pid_t) async -> CGPoint? {
        let reader = AXReader(deadline: .now + .milliseconds(150), messagingTimeout: 0.1)
        let aim = ClickPoints(on: target, now: reader.attributes([kAXPositionAttribute, kAXSizeAttribute], of: element).frame(position: 0, size: 1))
        if aim.isCertain { return aim.points[0] }
        let app = AXUIElementCreateApplication(pid)
        let reached = aim.points.first { point in
            var hit = reader.element(at: point, of: app)
            for _ in 0..<depth {
                guard let node = hit, !CFEqual(node, element) else { break }
                hit = reader.attributes([kAXParentAttribute], of: node).element(0)
            }
            return hit.map { CFEqual($0, element) } ?? false
        }
        return reached ?? (aim.isInPlace ? aim.points[0] : nil)
    }
}
