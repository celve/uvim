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
            if hit(part.hitPoint) ?? window.number == window.number {
                covers.solid.append(window.frame)
            } else {
                covers.clear.append(window)
            }
        }
        return covers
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
