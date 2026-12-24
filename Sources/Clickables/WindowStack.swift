import CoreGraphics

/// The windows on screen, front to back.
struct WindowStack {
    struct Window: Equatable {
        let number: Int
        let pid: Int32
        let frame: CGRect
    }

    /// The windows above another one that a click can land on.
    struct Covers {
        var solid: [CGRect] = []
        /// Let a click through where they were tested, though they may draw something elsewhere.
        var clear: [Window] = []
    }

    let windows: [Window]

    /// AX does not name its window's number, so the frontmost one of that process and frame is taken.
    func position(of pid: Int32, frame: CGRect) -> Int? {
        windows.firstIndex { $0.pid == pid && $0.frame.insetBy(dx: -1, dy: -1).contains(frame) && frame.insetBy(dx: -1, dy: -1).contains($0.frame) }
    }

    /// `hit` returns the number of the window a click at a point lands on, or nil once it may not be asked again.
    func covers(above position: Int, except own: Int32, hit: (CGPoint) -> Int?) -> Covers {
        let target = windows[position].frame
        var covers = Covers()
        for window in windows[..<position] where window.pid != own {
            let over = window.frame.intersection(target)
            // A popover reaches past its window, so one beside the window counts too.
            let whole = over.isEmpty ? window.frame : over
            var part = Region(whole, within: [whole])
            for cover in covers.solid { part.subtract(cover) }
            if part.pieces.isEmpty { continue }
            let tested = part.hitPoint
            if hit(tested) ?? window.number == window.number {
                let solid = covers.solid
                covers.solid.append(over.isEmpty ? window.frame : window.frame.drawnPart(around: tested) { point in
                    solid.contains { $0.contains(point) } || hit(point) ?? window.number == window.number
                })
            } else {
                covers.clear.append(window)
            }
        }
        return covers
    }
}

private extension CGRect {
    /// This window frame without the clear margins some windows have, by tests along the lines through a drawn point.
    func drawnPart(around point: CGPoint, isDrawn: (CGPoint) -> Bool) -> CGRect {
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
        let left = edge(point.x, minX) { CGPoint(x: $0, y: point.y) }, right = edge(point.x, maxX) { CGPoint(x: $0, y: point.y) }
        let top = edge(point.y, minY) { CGPoint(x: point.x, y: $0) }, bottom = edge(point.y, maxY) { CGPoint(x: point.x, y: $0) }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

extension Scan {
    /// Drops what sits under the drawn part of a window that lets clicks through elsewhere.
    mutating func remove(under clear: [WindowStack.Window], hit: (CGPoint) -> Int?) {
        func isCovered(_ point: CGPoint) -> Bool {
            let above = clear.filter { $0.frame.contains(point) }
            return !above.isEmpty && hit(point).map { number in above.contains { $0.number == number } } ?? false
        }
        clickables.removeAll { isCovered($0.hitPoint) }
        scrollAreas.removeAll { isCovered($0.hitPoint) }
    }
}
