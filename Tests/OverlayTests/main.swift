import CoreGraphics

let size = CGSize(width: 20, height: 16)
let main = CGRect(x: 0, y: 0, width: 1440, height: 900)

func place(_ target: CGRect, on screen: CGRect = main) -> CGRect {
    LabelLayout.places(for: [(target, size)], on: screen)[0]
}

func overlaps(_ places: [CGRect]) -> Int {
    places.indices.reduce(0) { count, index in
        count + places[..<index].filter { !$0.intersection(places[index]).isEmpty }.count
    }
}

/// Places cover each other's texts only when they overlap by more than the margins around both.
func hiddenTexts(_ places: [CGRect]) -> Int {
    places.indices.reduce(0) { count, index in
        let text = places[index].insetBy(dx: 4, dy: 2)
        return count + places[..<index].filter { !$0.intersection(text).isEmpty }.count
    }
}

func testFlip() {
    // Each screen in AX's coordinates and in AppKit's, around a first screen 900 points high.
    let screens: [(ax: CGRect, appKit: CGRect)] = [
        (main, main),
        (CGRect(x: 200, y: -1080, width: 1920, height: 1080), CGRect(x: 200, y: 900, width: 1920, height: 1080)),
        (CGRect(x: 0, y: 900, width: 1280, height: 720), CGRect(x: 0, y: -720, width: 1280, height: 720)),
        (CGRect(x: -1080, y: -300, width: 1080, height: 1920), CGRect(x: -1080, y: -720, width: 1080, height: 1920)),
        (CGRect(x: 1440, y: 0, width: 2560, height: 1440), CGRect(x: 1440, y: -540, width: 2560, height: 1440)),
    ]
    for (ax, appKit) in screens {
        precondition(LabelLayout.flipped(ax, firstScreenHeight: 900) == appKit)
        precondition(LabelLayout.flipped(appKit, firstScreenHeight: 900) == ax)
    }
    for (index, screen) in screens.enumerated() {
        let target = CGRect(x: screen.ax.midX, y: screen.ax.midY, width: 40, height: 40)
        precondition(LabelLayout.screen(showing: target, in: screens.map(\.ax)) == index)
    }
}

func testScreenOfTarget() {
    let screens = [main, CGRect(x: 1440, y: 0, width: 1920, height: 1080)]
    precondition(LabelLayout.screen(showing: CGRect(x: 1400, y: 10, width: 100, height: 20), in: screens) == 1)
    precondition(LabelLayout.screen(showing: CGRect(x: 1380, y: 10, width: 100, height: 20), in: screens) == 0)
    precondition(LabelLayout.screen(showing: CGRect(x: 500, y: 950, width: 100, height: 20), in: screens) == nil, "below the shorter screen")
    precondition(LabelLayout.screen(showing: .null, in: screens) == nil)
}

func testPlaceInTarget() {
    precondition(place(CGRect(x: 100, y: 100, width: 300, height: 200)) == CGRect(x: 100, y: 100, width: 20, height: 16))
    precondition(place(CGRect(x: 100, y: 100, width: 300, height: 24)) == CGRect(x: 100, y: 104, width: 20, height: 16), "middle of a row")
    precondition(place(CGRect(x: 100, y: 100, width: 10, height: 10)) == CGRect(x: 95, y: 97, width: 20, height: 16), "centred on a small target")
    precondition(place(CGRect(x: 100.4, y: 100.6, width: 300, height: 200)).origin == CGPoint(x: 100, y: 101), "whole points stay sharp")
}

func testClamping() {
    for screen in [main, CGRect(x: -1080, y: -300, width: 1080, height: 1920)] {
        let corners = [
            (CGPoint(x: screen.minX, y: screen.minY), CGPoint(x: screen.minX, y: screen.minY)),
            (CGPoint(x: screen.maxX, y: screen.minY), CGPoint(x: screen.maxX - 20, y: screen.minY)),
            (CGPoint(x: screen.minX, y: screen.maxY), CGPoint(x: screen.minX, y: screen.maxY - 16)),
            (CGPoint(x: screen.maxX, y: screen.maxY), CGPoint(x: screen.maxX - 20, y: screen.maxY - 16)),
        ]
        for (corner, origin) in corners {
            precondition(place(CGRect(x: corner.x - 4, y: corner.y - 4, width: 8, height: 8), on: screen).origin == origin)
        }
    }
    let cut = CGRect(x: 100, y: -20, width: 200, height: 40)
    precondition(place(cut).origin == CGPoint(x: 100, y: 2), "in the middle of the part the screen shows")
}

func testOverlap() {
    let row = CGRect(x: 100, y: 100, width: 300, height: 24), box = CGRect(x: 102, y: 104, width: 16, height: 16)
    let places = LabelLayout.places(for: [(row, size), (box, size)], on: main)
    precondition(places[1] == CGRect(x: 100, y: 104, width: 20, height: 16), "the smaller target keeps its best place")
    precondition(places[0] == CGRect(x: 380, y: 104, width: 20, height: 16), "the row has room elsewhere")

    let grid = (0..<400).map { CGRect(x: 100 + $0 % 20 * 12, y: 100 + $0 / 20 * 12, width: 40, height: 40) }
    let spread = LabelLayout.places(for: grid.map { ($0, size) }, on: main)
    precondition(spread.count == 400 && spread.allSatisfy(main.contains))

    let toolbar = (0..<30).map { CGRect(x: 100 + $0 * 22, y: 100, width: 20, height: 20) }
    precondition(overlaps(LabelLayout.places(for: toolbar.map { ($0, size) }, on: main)) == 0)

    let same = Array(repeating: CGRect(x: 100, y: 100, width: 12, height: 12), count: 5)
    precondition(overlaps(LabelLayout.places(for: same.map { ($0, size) }, on: main)) == 0, "five on one spot spread around it")

    let full = LabelLayout.places(for: same.prefix(2).map { ($0.offsetBy(dx: -81, dy: -100), size) }, on: CGRect(x: 0, y: 0, width: 50, height: 16))
    precondition(full.map(\.minX) == [15, 30], "with no place free, the one that hides least")
}

func testCrowds() {
    let corner = [(0, 0), (5, 0), (0, 5), (5, 5)].map { CGRect(x: $0.0, y: $0.1, width: 5, height: 5) }
    precondition(hiddenTexts(LabelLayout.places(for: corner.map { ($0, size) }, on: main)) == 0, "four in a corner")
    let wide = CGSize(width: 29, height: 16), spot = CGRect(x: 700, y: 400, width: 20, height: 20)
    let icons = (0..<400).map { CGRect(x: 100 + $0 % 20 * 20, y: 100 + $0 / 20 * 20, width: 20, height: 20) }
    for targets in [Array(repeating: spot, count: 12), icons] {
        let places = LabelLayout.places(for: targets.map { ($0, wide) }, on: main)
        precondition(hiddenTexts(places) == 0 && places.allSatisfy { main.contains($0) && $0.size == wide }, "every text can be read while there is room nearby")
    }
    let heap = LabelLayout.places(for: Array(repeating: (spot, wide), count: 60), on: main)
    precondition(hiddenTexts(heap) > 0 && heap.allSatisfy { hypot($0.minX - heap[0].minX, $0.minY - heap[0].minY) < 48 }, "and none leaves its target")

    let beside = [CGRect(x: 100, y: 100, width: 20, height: 20), CGRect(x: 117, y: 100, width: 60, height: 20)]
    precondition(LabelLayout.places(for: beside.map { ($0, size) }, on: main)[1].minX == 157, "a free corner before one that covers a margin")

    let low = CGRect(x: 0, y: 0, width: 100, height: 40), middle = CGRect(x: 46, y: 16, width: 8, height: 8)
    let mixed = LabelLayout.places(for: [15, 70, 15].map { (middle, CGSize(width: $0, height: 16)) }, on: low)
    precondition(hiddenTexts([mixed[0], mixed[2]]) == 0 && hiddenTexts([mixed[1], mixed[2]]) == 0, "a narrow one fits where a wide one did not")
}

func testNearestFree() {
    let bounds = CGRect(x: 0, y: 0, width: 100, height: 60), box = CGSize(width: 10, height: 10)
    func nearest(_ x: CGFloat, _ y: CGFloat, avoiding taken: CGRect, closerThan reach: CGFloat = 100) -> CGPoint? {
        var places = TakenPlaces(on: bounds)
        places.add(taken)
        return places.nearestFree(to: CGRect(origin: CGPoint(x: x, y: y), size: box), within: bounds, closerThan: reach)?.origin
    }
    let middle = CGRect(x: 30, y: 20, width: 40, height: 20)
    precondition(nearest(5, 5, avoiding: middle) == CGPoint(x: 5, y: 5))
    precondition(nearest(24, 25, avoiding: middle) == CGPoint(x: 20, y: 25), "to the left")
    precondition(nearest(66, 25, avoiding: middle) == CGPoint(x: 70, y: 25), "to the right")
    precondition(nearest(45, 14, avoiding: middle) == CGPoint(x: 45, y: 10), "up")
    precondition(nearest(45, 36, avoiding: middle) == CGPoint(x: 45, y: 40), "down")
    precondition(nearest(5, 5, avoiding: bounds) == nil)
    precondition(nearest(24, 25, avoiding: middle, closerThan: 4) == nil && nearest(24, 25, avoiding: middle, closerThan: 5) != nil)
}

func testMark() {
    let mark = CGSize(width: 60, height: 16)
    let targets = [CGRect(x: 100, y: 100, width: 100, height: 20), CGRect(x: 300, y: 400, width: 100, height: 20)]
    precondition(LabelLayout.markPlace(mark, targets: targets, on: main, avoiding: []) == CGRect(x: 220, y: 424, width: 60, height: 16))
    let taken = [CGRect(x: 200, y: 420, width: 50, height: 16)]
    precondition(LabelLayout.markPlace(mark, targets: targets, on: main, avoiding: taken).maxY == 96, "over the targets when a label is under them")
    let bottom = LabelLayout.markPlace(mark, targets: [main], on: main, avoiding: [])
    precondition(bottom == CGRect(x: 690, y: 884, width: 60, height: 16), "kept on the screen")

    let ends = [CGRect(x: 710, y: 0, width: 20, height: 16), CGRect(x: 710, y: 884, width: 20, height: 16)]
    let rows = (0..<400).map { CGRect(x: 20 + $0 % 25 * 56, y: $0 / 25 * 884 / 15, width: 56, height: 16) }
    for targets in [ends, rows] {
        let taken = LabelLayout.places(for: targets.map { ($0, size) }, on: main)
        let place = LabelLayout.markPlace(mark, targets: targets, on: main, avoiding: taken)
        precondition(main.contains(place) && taken.allSatisfy { $0.intersection(place).isEmpty }, "clear of every label")
    }
    let beside = LabelLayout.markPlace(mark, targets: ends, on: main, avoiding: ends)
    precondition(beside == CGRect(x: 690, y: 16, width: 60, height: 16), "else in the middle of the screen")
    let gap = [CGRect(x: 0, y: 0, width: 1380, height: 900), CGRect(x: 1380, y: 0, width: 60, height: 884)]
    precondition(LabelLayout.markPlace(mark, targets: [main], on: main, avoiding: gap) == CGRect(x: 1380, y: 884, width: 60, height: 16), "or at a side")
    precondition(LabelLayout.markPlace(mark, targets: [main], on: main, avoiding: [main]) == bottom, "on the screen with no room left")
}

func testSign() {
    let sign = CGSize(width: 80, height: 20), right = CGRect(x: 1440, y: 100, width: 1000, height: 700)
    func place(_ window: CGRect?) -> CGPoint { LabelLayout.signPlace(sign, window: window, screens: [main, right]).origin }
    precondition(place(CGRect(x: 100, y: 50, width: 800, height: 600)) == CGPoint(x: 100, y: 630), "in the window's corner")
    precondition(place(main) == CGPoint(x: 0, y: 880), "full screen")
    precondition(place(CGRect(x: -300, y: 500, width: 800, height: 600)) == CGPoint(x: 0, y: 880), "a corner off the screen")
    precondition(place(CGRect(x: 1500, y: 200, width: 600, height: 500)) == CGPoint(x: 1500, y: 680), "on the other screen")
    precondition(place(CGRect(x: 2420, y: 200, width: 600, height: 500)) == CGPoint(x: 2360, y: 680), "whole, though little of the window shows")
    for none in [nil, CGRect(x: 5000, y: 0, width: 600, height: 500)] { precondition(place(none) == CGPoint(x: 0, y: 880)) }
}

testFlip()
testSign()
testScreenOfTarget()
testPlaceInTarget()
testClamping()
testOverlap()
testCrowds()
testNearestFree()
testMark()
print("Overlay tests passed")
