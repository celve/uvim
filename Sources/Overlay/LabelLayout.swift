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

    /// The bottom left corner of what the screens show of a window, or of the first screen where they show none.
    static func signPlace(_ size: CGSize, window: CGRect?, screens: [CGRect]) -> CGRect {
        let index = window.flatMap { screen(showing: $0, in: screens) }, screen = screens[index ?? 0]
        let shown = index == nil ? screen : window!.intersection(screen)
        return CGRect(x: min(shown.minX, screen.maxX - size.width), y: max(shown.maxY - size.height, screen.minY), width: size.width, height: size.height)
    }

    /// The clear space at a label's sides and at its top and bottom, which another label may cover.
    static let margin = CGSize(width: 4, height: 2)

    /// How far a label may go from its first spot to be readable; farther off it could not be told whose it is.
    static let reach: CGFloat = 48

    /// A place on `screen` for a label of each size, in the order given: the first free one in or beside its target, else the nearest
    /// within reach where no text is covered, else the one of the first that covers least.
    /// Small targets choose first, since large ones have other room.
    static func places(for labels: [(target: CGRect, size: CGSize)], on screen: CGRect) -> [CGRect] {
        var places = [CGRect](repeating: .null, count: labels.count)
        var taken = TakenPlaces(on: screen)
        let order = labels.indices.sorted { (labels[$0].target.area, $0) < (labels[$1].target.area, $1) }
        for index in order {
            let (target, size) = labels[index]
            let own = spots(for: size, on: target.intersection(screen)).map { place(size, at: $0, on: screen) }
            places[index] = own.first { taken.hidden(by: $0) == 0 }
                ?? taken.nearestFree(to: text(own[0]), within: text(screen), closerThan: reach)?.insetBy(dx: -margin.width, dy: -margin.height)
                ?? taken.leastHiding(own)
            taken.add(places[index])
        }
        return places
    }

    /// A place for a mark about all the labels: under their targets, else over them, else in the middle or at a side of the screen.
    static func markPlace(_ size: CGSize, targets: [CGRect], on screen: CGRect, avoiding places: [CGRect]) -> CGRect {
        let all = targets.reduce(CGRect.null) { $0.union($1) }.intersection(screen)
        let x = all.midX - size.width / 2
        var taken = TakenPlaces(on: screen)
        places.forEach { taken.add($0) }
        let rows = stride(from: screen.minY, to: screen.maxY, by: size.height)
        let spots = [CGPoint(x: x, y: all.maxY + 4), CGPoint(x: x, y: all.minY - 4 - size.height)]
            + [screen.midX - size.width / 2, screen.minX, screen.maxX].flatMap { x in rows.map { CGPoint(x: x, y: $0) } }
        return taken.leastHiding(spots.map { place(size, at: $0, on: screen) })
    }

    /// The whole points nearest to `spot` that keep the place on the screen.
    private static func place(_ size: CGSize, at spot: CGPoint, on screen: CGRect) -> CGRect {
        CGRect(
            x: max(screen.minX, min(spot.x.rounded(), screen.maxX - size.width)),
            y: max(screen.minY, min(spot.y.rounded(), screen.maxY - size.height)),
            width: size.width, height: size.height
        )
    }

    private static func text(_ place: CGRect) -> CGRect {
        place.insetBy(dx: margin.width, dy: margin.height)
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

/// The places taken on a screen, at whole points, by the cell each starts in, so that a question about a place asks its neighbours only.
struct TakenPlaces {
    private static let cell = CGSize(width: 40, height: 16)
    private let screen: CGRect
    private let columns: Int, rows: Int
    private var cells: [[CGRect]]
    private var edges: Set<CGFloat> = []
    private var largest = CGSize.zero

    init(on screen: CGRect) {
        self.screen = screen
        columns = Int(screen.width / Self.cell.width) + 1
        rows = Int(screen.height / Self.cell.height) + 1
        cells = Array(repeating: [], count: columns * rows)
    }

    mutating func add(_ place: CGRect) {
        cells[row(place.minY) * columns + column(place.minX)].append(place)
        edges.formUnion([place.minY, place.maxY])
        largest = CGSize(width: max(largest.width, place.width), height: max(largest.height, place.height))
    }

    func hidden(by place: CGRect) -> CGFloat {
        var area: CGFloat = 0
        forEach(over: place) { area += place.intersection($0).area }
        return area
    }

    /// The first of `places` that covers the least of those taken.
    func leastHiding(_ places: [CGRect]) -> CGRect {
        var least = (place: CGRect.null, hidden: CGFloat.infinity)
        for place in places where least.hidden > 0 {
            let hidden = hidden(by: place)
            if hidden < least.hidden { least = (place, hidden) }
        }
        return least.place
    }

    /// The place of the same size nearest to `place` that is within `bounds` and covers none taken.
    func nearestFree(to place: CGRect, within bounds: CGRect, closerThan reach: CGFloat) -> CGRect? {
        var nearest: CGRect?, distance = reach
        for step in stride(from: 0, to: reach, by: 1) where step < distance {
            for y in [place.minY - step, place.minY + step] where y >= bounds.minY && y + place.height <= bounds.maxY {
                // Between edges, a row is no better than the one before it.
                guard step == 0 || edges.contains(y) || edges.contains(y + place.height) else { continue }
                for isLeft in [true, false] {
                    var spot = CGRect(x: place.minX, y: y, width: place.width, height: place.height), next: CGFloat? = spot.minX
                    while let x = next, x >= bounds.minX, x + spot.width <= bounds.maxX, hypot(x - place.minX, step) < distance {
                        spot.origin.x = x
                        next = nil
                        forEach(over: spot) { next = isLeft ? min(next ?? x, $0.minX - spot.width) : max(next ?? x, $0.maxX) }
                        if next == nil { (nearest, distance) = (spot, hypot(x - place.minX, step)) }
                    }
                }
            }
        }
        return nearest
    }

    private func forEach(over place: CGRect, _ body: (CGRect) -> Void) {
        for row in row(place.minY - largest.height)...row(place.maxY) {
            for column in column(place.minX - largest.width)...column(place.maxX) {
                for other in cells[row * columns + column]
                where other.minX < place.maxX && other.maxX > place.minX && other.minY < place.maxY && other.maxY > place.minY { body(other) }
            }
        }
    }

    private func row(_ y: CGFloat) -> Int { max(0, min(Int((y - screen.minY) / Self.cell.height), rows - 1)) }
    private func column(_ x: CGFloat) -> Int { max(0, min(Int((x - screen.minX) / Self.cell.width), columns - 1)) }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
