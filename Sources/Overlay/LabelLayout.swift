import CoreGraphics

/// A short text to show on a target, in global screen coordinates with a top-left origin, as AX reports them.
public struct OverlayLabel: Equatable, Sendable {
    public let text: String
    public let target: CGRect

    public init(text: String, target: CGRect) {
        self.text = text
        self.target = target
    }
}

/// Where labels go, in the coordinates of their targets.
enum LabelLayout {
    /// Between AX's coordinates and AppKit's, which go up from the bottom of the first screen, whatever screen the rectangle is on.
    static func flipped(_ rect: CGRect, firstScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: firstScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The screen that shows most of the target; nil when none shows any of it.
    static func screen(showing target: CGRect, in screens: [CGRect]) -> Int? {
        let shown = screens.map { $0.intersection(target).area }
        guard let most = shown.max(), most > 0 else { return nil }
        return shown.firstIndex(of: most)
    }

    /// A place on `screen` for a label of each size, in the order given. Small targets choose first, since large ones have other room.
    static func places(for labels: [(target: CGRect, size: CGSize)], on screen: CGRect) -> [CGRect] {
        var places = [CGRect](repeating: .null, count: labels.count)
        var taken: [CGRect] = []
        let order = labels.indices.sorted { (labels[$0].target.area, $0) < (labels[$1].target.area, $1) }
        for index in order {
            let (target, size) = labels[index]
            places[index] = place(size, at: spots(for: size, on: target.intersection(screen)), on: screen, avoiding: taken)
            taken.append(places[index])
        }
        return places
    }

    /// A place for a mark about all the labels: under their targets, else over them, else the nearest that hides no label.
    static func markPlace(_ size: CGSize, targets: [CGRect], on screen: CGRect, avoiding taken: [CGRect]) -> CGRect {
        let all = targets.reduce(CGRect.null) { $0.union($1) }.intersection(screen)
        let x = all.midX - size.width / 2
        let best = place(size, at: [CGPoint(x: x, y: all.maxY + 4), CGPoint(x: x, y: all.minY - 4 - size.height)], on: screen, avoiding: taken)
        return hidden(by: best, of: taken) == 0 ? best : nearestFree(size, to: best.origin, on: screen, avoiding: taken) ?? best
    }

    /// Where something `size` large fits closest to `spot`, trying each row and column that starts or ends at a place taken.
    private static func nearestFree(_ size: CGSize, to spot: CGPoint, on screen: CGRect, avoiding taken: [CGRect]) -> CGRect? {
        var nearest: (place: CGRect, distance: CGFloat)?
        for y in [spot.y, screen.minY] + taken.flatMap({ [$0.maxY, $0.minY - size.height] }) {
            let row = CGRect(x: screen.minX, y: y, width: screen.width, height: size.height)
            guard screen.contains(row), abs(y - spot.y) < nearest?.distance ?? .infinity else { continue }
            let beside = taken.filter { $0.intersection(row).area > 0 }
            for x in [spot.x, screen.minX] + beside.flatMap({ [$0.maxX, $0.minX - size.width] }) {
                let place = CGRect(origin: CGPoint(x: x, y: y), size: size), distance = hypot(x - spot.x, y - spot.y)
                if distance < nearest?.distance ?? .infinity, row.contains(place), hidden(by: place, of: beside) == 0 { nearest = (place, distance) }
            }
        }
        return nearest?.place
    }

    private static func hidden(by place: CGRect, of taken: [CGRect]) -> CGFloat {
        taken.reduce(0) { $0 + place.intersection($1).area }
    }

    /// The first spot free of the places taken once it is moved onto the screen, else the one that hides least of them.
    private static func place(_ size: CGSize, at spots: [CGPoint], on screen: CGRect, avoiding taken: [CGRect]) -> CGRect {
        var best = (place: CGRect.null, hidden: CGFloat.infinity)
        for spot in spots {
            let place = CGRect(
                x: max(screen.minX, min(spot.x.rounded(), screen.maxX - size.width)),
                y: max(screen.minY, min(spot.y.rounded(), screen.maxY - size.height)),
                width: size.width, height: size.height
            )
            let hidden = hidden(by: place, of: taken)
            if hidden < best.hidden { best = (place, hidden) }
            if hidden == 0 { break }
        }
        return best.place
    }

    /// Inside the target from its top left, then just outside it.
    private static func spots(for size: CGSize, on target: CGRect) -> [CGPoint] {
        let middle = CGPoint(x: target.midX - size.width / 2, y: target.midY - size.height / 2)
        let (right, bottom) = (target.maxX - size.width, target.maxY - size.height)
        let xs = right < target.minX ? [middle.x] : [target.minX, right, middle.x]
        // Along a target too short for two rows of labels, one in the middle reads better.
        let ys = target.height < size.height * 2 ? [middle.y] : [target.minY, bottom, middle.y]
        // Clear of a label in the middle of a target smaller than it.
        let around = target.union(CGRect(origin: middle, size: size))
        return ys.flatMap { y in xs.map { CGPoint(x: $0, y: y) } } + [
            CGPoint(x: xs[0], y: around.maxY), CGPoint(x: xs[0], y: around.minY - size.height),
            CGPoint(x: around.maxX, y: middle.y), CGPoint(x: around.minX - size.width, y: middle.y),
        ]
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
