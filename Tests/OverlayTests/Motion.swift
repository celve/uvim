import AppKit

private let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
private let texts = ["as", "ad", "f"]

/// The real overlay on a screen of its own; its panel is the window it made last.
@MainActor
private struct Stage {
    let overlay: LabelOverlay
    let panel: LabelPanel

    init(reducesMotion: @escaping () -> Bool = { false }) {
        overlay = LabelOverlay(screens: { [screen] }, reducesMotion: reducesMotion)
        panel = NSApp.windows.compactMap { $0 as? LabelPanel }.last!
    }

    var outlines: [CALayer] { panel.contentView!.layer!.sublayers![0].sublayers ?? [] }
    var labels: [CALayer] { panel.contentView!.layer!.sublayers![1].sublayers ?? [] }
    var fades: [CABasicAnimation?] { labels.map(\.fade) }

    func choose() {
        show(texts)
        overlay.hide(choosing: Self.target(0))
        overlay.flash(Self.target(0))
        precondition(outlines.count == 1)
    }

    static func target(_ index: Int) -> CGRect { CGRect(x: 100, y: 100 + 40 * (index % 20), width: 200, height: 20) }

    func show(_ texts: [String], typed: String = "", isPartial: Bool = false) {
        overlay.show(texts.enumerated().map { OverlayLabel(text: $1, target: Self.target($0)) }, typed: typed, isPartial: isPartial)
    }
}

private extension CALayer {
    var fade: CABasicAnimation? { animation(forKey: "fade") as? CABasicAnimation }
}

private func isFade(_ fade: CABasicAnimation?, from start: ClosedRange<Float>, to end: Float, _ seconds: Double, curve: [Float] = [0, 0, 1, 1]) -> Bool {
    guard let fade, let from = fade.fromValue as? Float, let to = fade.toValue as? Float, let timing = fade.timingFunction else { return false }
    let points = (1...2).flatMap { index in
        var point: [Float] = [0, 0]
        timing.getControlPoint(at: index, values: &point)
        return point
    }
    return fade.keyPath == "opacity" && fade.fillMode == .backwards && start.contains(from) && to == end && fade.duration == seconds && points == curve
}

/// Lets the overlay's own clean-up run, and stops as soon as it has.
@MainActor
private func wait(until isDone: () -> Bool) {
    let deadline = Date(timeIntervalSinceNow: 5)
    while !isDone() {
        precondition(Date() < deadline, "the clean-up never came")
        autoreleasepool { _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.005)) }
    }
}

@MainActor
private func testAppear() {
    let stage = Stage()
    stage.show(texts, isPartial: true)
    precondition(stage.panel.isVisible && stage.labels.count == 4)
    precondition(stage.fades.allSatisfy { isFade($0, from: 0.3...0.3, to: 1, 0.06) }, "the mark too")
    let up = Array(stage.labels.prefix(3))
    stage.show(texts + ["g"])
    precondition(zip(up, stage.labels).allSatisfy { $0 === $1 } && stage.fades.allSatisfy { $0 != nil }, "a fade under way goes on")
    precondition(isFade(stage.fades[3], from: 0.3...0.3, to: 1, 0.06))
    stage.show(texts + ["g", "ah", "j"], typed: "a")
    precondition(stage.labels.map(\.opacity) == [1, 1, 0, 0, 1, 0])
    precondition(stage.fades.map { $0 != nil } == [true, true, false, false, true, false], "what does not match never shows")
    stage.show(["ad", "as"])
    precondition(!stage.labels.contains { $0 === up[0] || $0 === up[1] } && stage.fades.allSatisfy { isFade($0, from: 0.3...0.3, to: 1, 0.06) }, "the same text on another target is new")
    stage.overlay.drop()
}

@MainActor
private func testNarrow() {
    let stage = Stage()
    stage.show(texts)
    stage.overlay.narrow(to: "a")
    precondition(stage.labels.map(\.opacity) == [1, 1, 0], "typed while they still fade in")
    precondition(isFade(stage.fades[2], from: 0.3...1, to: 0, 0.04))
    stage.overlay.narrow(to: "")
    precondition(stage.labels.map(\.opacity) == [1, 1, 1] && isFade(stage.fades[2], from: 0.3...0.3, to: 1, 0.06))
    stage.overlay.drop()
}

@MainActor
private func testPutAway() {
    let stage = Stage()
    stage.show(texts)
    stage.overlay.narrow(to: "a")
    stage.overlay.hide(choosing: Stage.target(0))
    precondition(stage.panel.isVisible && stage.labels.map(\.opacity) == [0, 0, 0])
    precondition(stage.fades[0] == nil && isFade(stage.fades[1], from: 0.3...1, to: 0, 0.04), "the chosen one at once")
    wait { !stage.panel.isVisible }
    precondition(stage.labels.isEmpty)

    stage.show(texts)
    weak let old = stage.labels[0]
    stage.overlay.hide()
    stage.show(["k"])
    wait { old == nil }
    precondition(stage.panel.isVisible && stage.labels.map(\.opacity) == [1], "new labels outlast the old ones' fade")
    stage.overlay.drop()
    precondition(!stage.panel.isVisible && stage.labels.isEmpty)
}

@MainActor
private func testFlash() {
    for reduces in [false, true] {
        let pane = Stage(reducesMotion: { reduces })
        pane.overlay.flash(Stage.target(0), standalone: true)
        precondition(pane.labels.isEmpty && pane.outlines.count == (reduces ? 0 : 1))
        pane.overlay.drop()
    }
    let stage = Stage()
    stage.show(texts)
    stage.overlay.hide(choosing: Stage.target(1))
    stage.overlay.flash(Stage.target(1))
    precondition(stage.outlines.count == 1 && stage.outlines[0].opacity == 0 && stage.panel.ignoresMouseEvents)
    precondition(isFade(stage.outlines[0].fade, from: 1...1, to: 0, 0.12, curve: [0.4, 0, 1, 1]))
    let ring = (stage.outlines[0] as! CAShapeLayer).path!.boundingBox
    precondition(ring == CGRect(x: 99, y: 739, width: 202, height: 22), "the middle of a line from the target's edge to 2 outside it")
    stage.overlay.drop(keepsFlash: true)
    precondition(stage.panel.isVisible && stage.outlines.count == 1 && stage.labels.isEmpty)
    wait { !stage.panel.isVisible }
    precondition(stage.outlines.isEmpty)

    stage.choose()
    stage.overlay.drop()
    precondition(!stage.panel.isVisible && stage.outlines.isEmpty)

    stage.choose()
    weak let old = stage.outlines[0]
    stage.show(["k"])
    precondition(stage.outlines.isEmpty, "new labels end a flash")
    wait { old == nil }
    precondition(stage.panel.isVisible && stage.labels.count == 1, "and outlast it")
    stage.overlay.flash(Stage.target(0))
    precondition(stage.outlines.isEmpty, "a click that comes late marks nothing under other labels")
    stage.overlay.hide()
    stage.overlay.flash(Stage.target(0))
    precondition(stage.outlines.isEmpty, "nor once those are put away")
    stage.overlay.drop()

    stage.show(texts)
    stage.overlay.hide(choosing: Stage.target(0))
    stage.overlay.flash(CGRect(x: 5000, y: 0, width: 10, height: 10))
    precondition(stage.outlines.isEmpty, "on no screen")
    stage.overlay.drop()
}

/// Under Reduce Motion, and with too many labels, everything comes and goes at once.
@MainActor
private func testStill() {
    precondition(LabelMotion.moves(count: 200, reducesMotion: false))
    for (reduces, count) in [(true, 3), (false, 201)] {
        let stage = Stage(reducesMotion: { reduces }), many = (0..<count).map { "\($0 % 2 == 0 ? "a" : "b")\($0)" }
        stage.show(many)
        precondition(stage.labels.count == count && stage.fades.allSatisfy { $0 == nil })
        stage.overlay.narrow(to: "b")
        precondition(stage.labels.prefix(2).map(\.opacity) == [0, 1] && stage.fades.allSatisfy { $0 == nil })
        stage.overlay.narrow(to: "")
        precondition(stage.labels[0].opacity == 1 && stage.fades.allSatisfy { $0 == nil })
        stage.overlay.hide(choosing: Stage.target(0))
        precondition(!stage.panel.isVisible && stage.labels.isEmpty)
        stage.overlay.flash(Stage.target(0))
        precondition(!stage.panel.isVisible && stage.outlines.isEmpty)
    }

    let many = (0..<201).map { "a\($0)" }
    var reduces = false
    let stages = [Stage(), Stage(reducesMotion: { reduces })]
    for (stage, next) in zip(stages, [many, ["k"]]) {
        reduces = false
        stage.choose()
        reduces = true
        stage.show(next)
        precondition(stage.outlines.isEmpty && stage.fades.allSatisfy { $0 == nil }, "a flash under way ends too")
        stage.overlay.drop()
        reduces = false
        stage.show(texts)
        reduces = true
        stage.show(texts + next)
        precondition(stage.fades.allSatisfy { $0 == nil }, "and fades under way")
        stage.overlay.drop()
    }
}

@MainActor
func testMotion() {
    _ = NSApplication.shared
    testAppear()
    testNarrow()
    testPutAway()
    testFlash()
    testStill()
}
