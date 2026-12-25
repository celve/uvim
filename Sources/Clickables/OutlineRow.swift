import CoreGraphics

/// What a native outline's row holds. AX calls a heading or spacer a row like any other, so only its look tells.
struct OutlineRow {
    /// Headings are 19 points tall at every sidebar size, and items 24, 32 or 40.
    static let heightGap: CGFloat = 4
    /// The room an item's icon takes before its text.
    static let indent: CGFloat = 16

    let outline: Int
    let height: CGFloat
    /// Where its text and its buttons start.
    private(set) var text: CGFloat?
    private(set) var button: CGFloat?
    private(set) var hasHeading = false
    /// An icon, a disclosure triangle or anything else that marks an item.
    private(set) var hasMore = false

    init(outline: Int, height: CGFloat) {
        self.outline = outline
        self.height = height
    }

    mutating func add(role: String?, frame: CGRect?) {
        switch (role, frame) {
        case ("AXCell", _), ("AXGroup", _): break
        case ("AXStaticText", let frame?), ("AXHeading", let frame?):
            text = min(text ?? .infinity, frame.minX)
            hasHeading = hasHeading || role == "AXHeading"
        case ("AXButton", let frame?): button = min(button ?? .infinity, frame.minX)
        default: hasMore = true
        }
    }

    /// Whether this, among an outline's taller items, holds nothing or only text that starts well before their labels.
    private func isHeading(under taller: ArraySlice<OutlineRow>) -> Bool {
        guard !taller.isEmpty, !hasMore, taller.allSatisfy({ $0.height >= height + Self.heightGap }) else { return false }
        guard let text else { return button == nil }
        return taller.allSatisfy { item in
            (item.text ?? item.button).map { hasHeading ? $0 > text : $0 >= text + Self.indent } ?? false
        }
    }

    /// Indexes of the headings and spacers.
    static func headings(among rows: [OutlineRow]) -> Set<Int> {
        var items: [Int: [OutlineRow]] = [:]
        var headings: Set<Int> = []
        for (index, row) in rows.enumerated().sorted(by: { $0.element.height > $1.element.height }) {
            let taller = items[row.outline, default: []].prefix { $0.height > row.height }
            if row.isHeading(under: taller) { headings.insert(index) } else { items[row.outline, default: []].append(row) }
        }
        return headings
    }
}
