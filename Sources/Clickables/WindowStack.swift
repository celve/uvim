import CoreGraphics

/// One scan's questions of which window behind another a click at a point would land on, up to a number of them and a deadline.
final class HitTests {
    enum Shortage { case budget, cap }

    private var left: Int
    private let isExpired: () -> Bool
    private let window: (CGPoint, Int) -> Int
    /// Why the first question that went unanswered did.
    private(set) var shortage: Shortage?

    init(limit: Int, isExpired: @escaping () -> Bool, window: @escaping (CGPoint, Int) -> Int) {
        left = limit
        self.isExpired = isExpired
        self.window = window
    }

    /// `front` is the number of a window to look behind, or 0 for none.
    func number(at point: CGPoint, behind front: Int = 0) -> Int? {
        if isExpired() { shortage = shortage ?? .budget; return nil }
        if left == 0 { shortage = shortage ?? .cap; return nil }
        left -= 1
        return window(point, front)
    }
}

/// The windows on screen, front to back.
struct WindowStack: Equatable {
    struct Window: Equatable {
        let number: Int
        let pid: Int32
        let frame: CGRect

        func isLike(_ frame: CGRect, of pid: Int32) -> Bool {
            pid == self.pid && self.frame.insetBy(dx: -1, dy: -1).contains(frame) && frame.insetBy(dx: -1, dy: -1).contains(self.frame)
        }
    }

    let windows: [Window]

    /// AX does not name its window's number, so the frontmost one of that process and frame is taken.
    func position(of pid: Int32, frame: CGRect) -> Int? { windows.firstIndex { $0.isLike(frame, of: pid) } }

    /// The number of the only window of that process and frame.
    func number(of pid: Int32, frame: CGRect) -> Int? {
        let alike = windows.filter { $0.isLike(frame, of: pid) }
        return alike.count == 1 ? alike[0].number : nil
    }

    /// The windows that reach into `frame`, or all when it is nil, but those of `own`.
    func near(_ frame: CGRect?, except own: Int32) -> WindowStack {
        WindowStack(windows: windows.filter { $0.pid != own && frame.map($0.frame.intersects) != false })
    }

    /// The windows that may hide part of the one at `position` or of its app's windows over it, front to back.
    /// One whose tests ran out counts as drawn all over.
    func occluders(above position: Int, except own: Int32, screens: [CGRect], hits: HitTests) -> [Occluder] {
        let target = windows[position]
        // A popover reaches past its window.
        let scanned = windows[...position].filter { $0.pid == target.pid }.map(\.frame)
        var found: [Occluder] = []
        for (index, window) in windows[..<position].enumerated() {
            guard window.pid != own, scanned.contains(where: { $0.intersects(window.frame) }) else { continue }
            // Apart for each screen, since nothing answers for a point off them.
            let shown = Region(window.frame, within: screens)
            var showing = shown
            for drawn in found.flatMap(\.drawn) { showing.subtract(drawn) }
            if showing.pieces.isEmpty { continue }
            // Asked behind the window in front of it, so what covers this one does not change the answer.
            let front = index == 0 ? 0 : windows[index - 1].number
            var occluder = Occluder(number: window.number, window: window.frame, drawn: [], unknown: [], isSameApp: window.pid == target.pid)
            for piece in shown.pieces {
                if let drawn = piece.drawnPart(isDrawn: { hits.number(at: $0, behind: front) ?? window.number == window.number }) {
                    occluder.drawn.append(drawn)
                } else {
                    occluder.unknown.append(piece)
                }
            }
            found.append(occluder)
        }
        return found
    }
}

private extension CGRect {
    /// This part of a window without the clear margins some have, by tests along its middle lines; nil when its middle is clear.
    func drawnPart(isDrawn: (CGPoint) -> Bool) -> CGRect? {
        guard isDrawn(middle) else { return nil }
        // An alert's on macOS 27; the four sides mostly match, so each tries the last one's first.
        var margin: CGFloat = 75
        func edge(_ start: CGFloat, _ end: CGFloat, _ at: (CGFloat) -> CGPoint) -> CGFloat {
            let inward: CGFloat = end < start ? 1 : -1
            if isDrawn(at(end + inward)) { return end }
            var (drawn, clear) = (start, end + inward)
            let guess = end + inward * margin
            if (guess - end).magnitude + 1 < (start - end).magnitude {
                if isDrawn(at(guess + inward)) { drawn = guess + inward } else { clear = guess + inward }
                if drawn != start, !isDrawn(at(guess - inward)) { clear = guess - inward }
            }
            while (clear - drawn).magnitude > 2 {
                let middle = (drawn + clear) / 2
                if isDrawn(at(middle)) { drawn = middle } else { clear = middle }
            }
            margin = ((drawn + clear) / 2 - end).magnitude
            return clear
        }
        let left = edge(midX, minX) { CGPoint(x: $0, y: midY) }, right = edge(midX, maxX) { CGPoint(x: $0, y: midY) }
        let top = edge(midY, minY) { CGPoint(x: midX, y: $0) }, bottom = edge(midY, maxY) { CGPoint(x: midX, y: $0) }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

extension Scan {
    /// Keeps the number of each window above, front to back, and of the scanned one. Where that is nil, `confirm` tells it from an element there and its point.
    /// False when that left something found in a window without a number.
    mutating func identify(_ numbers: [Int?], confirm: (Node, CGPoint) -> Int?) -> Bool {
        let points = clickables.map { ($0.id.index, $0.hitPoint) } + (scrollAreas + panes).map { ($0.id.index, $0.hitPoint) }
        let told = numbers.enumerated().map { front, number in
            number ?? points.first { fronts[$0.0] == front }.flatMap { confirm(nodes[$0.0], $0.1) }
        }
        windows = told.map { $0.map { [$0] } ?? [] }
        return points.allSatisfy { told[fronts[$0.0]] != nil }
    }

    /// Drops what sits under something drawn by a window with a clear middle, unless what gave way to it does not, and says when tests ran out before or here.
    mutating func settle(under occluders: [Occluder], hits: HitTests) {
        var unchecked = 0
        let fronts = fronts
        func isCovered(_ id: ClickableID, _ point: CGPoint) -> Bool {
            let above = occluders[..<fronts[id.index]].filter { $0.unknown.contains { $0.contains(point) } }
            if above.isEmpty { return false }
            guard let number = hits.number(at: point) else { unchecked += 1; return false }
            return above.contains { $0.number == number }
        }
        clickables = clickables.compactMap { target in
            if !isCovered(target.id, target.hitPoint) { return target }
            return standIns[target.id.index].flatMap { isCovered($0.id, $0.hitPoint) ? nil : $0 }
        }.sorted { $0.id.index < $1.id.index }
        scrollAreas.removeAll { isCovered($0.id, $0.hitPoint) }
        panes.removeAll { isCovered($0.id, $0.hitPoint) }
        stats.unchecked = unchecked
        if stats.stop == .complete, let shortage = hits.shortage { stats.stop = shortage == .budget ? .budget : .hitCap }
    }
}
