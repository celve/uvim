import CoreGraphics

/// What a native outline's row holds. AX calls a heading or spacer a row like any other, so only its look tells.
struct OutlineRow {
    let outline: Int
    let height: CGFloat
    /// Where its text and its buttons start.
    private(set) var text: CGFloat?
    private(set) var button: CGFloat?
    /// An icon, a disclosure triangle or anything else that marks an item.
    private(set) var hasMore = false

    init(outline: Int, height: CGFloat) {
        self.outline = outline
        self.height = height
    }

    mutating func add(role: String?, frame: CGRect?) {
        switch (role, frame) {
        case ("AXCell", _), ("AXGroup", _): break
        case ("AXStaticText", let frame?), ("AXHeading", let frame?): text = min(text ?? .infinity, frame.minX)
        case ("AXButton", let frame?): button = min(button ?? .infinity, frame.minX)
        default: hasMore = true
        }
    }

    /// Indexes of the headings and spacers: rows shorter than an outline's items that hold nothing, or text that starts before the label of each taller item.
    static func headings(among rows: [OutlineRow]) -> Set<Int> {
        var items: [Int: [OutlineRow]] = [:]
        var headings: Set<Int> = []
        for (index, row) in rows.enumerated().sorted(by: { $0.element.height > $1.element.height }) {
            let taller = items[row.outline, default: []].filter { $0.height > row.height }
            let isBefore = row.text.map { text in taller.allSatisfy { ($0.text ?? $0.button).map { $0 > text } ?? false } } ?? (row.button == nil)
            if !taller.isEmpty, !row.hasMore, isBefore { headings.insert(index) } else { items[row.outline, default: []].append(row) }
        }
        return headings
    }
}
