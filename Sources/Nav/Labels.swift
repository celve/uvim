import CoreGraphics
#if canImport(Clickables)
import Clickables
#endif

struct Hint: Equatable {
    let text: String
    let target: Clickable

    // Scan IDs expire, even for a control that hasn't moved.
    private struct Position: Hashable {
        let frame: CGRect
        let role: String
        let subrole: String?
        let title: String?
        let kind: Clickable.Kind

        init(_ target: Clickable) {
            frame = target.frame
            role = target.role
            subrole = target.subrole
            title = target.title
            kind = target.kind
        }
    }

    func matches(_ other: Hint) -> Bool {
        text == other.text && Position(target) == Position(other.target)
    }

    static func assign(_ targets: [Clickable], keeping old: [Hint] = []) -> [Hint] {
        let names = labels(count: targets.count, keeping: old)
        if old.isEmpty { return zip(names, targets).map(Hint.init) }

        let available = Set(names)
        var previous = Dictionary(grouping: old.reversed().filter { available.contains($0.text) },
                                  by: { Position($0.target) })
        var reserved = [String: Clickable]()
        var unused = [Clickable]()
        for target in targets {
            if let hint = previous[Position(target)]?.popLast() {
                reserved[hint.text] = target
            } else {
                unused.append(target)
            }
        }
        var rest = unused.makeIterator()
        return names.map { Hint(text: $0, target: reserved[$0] ?? rest.next()!) }
    }

    static func labels(count: Int, keeping old: [Hint] = []) -> [String] {
        let letters = "asdfghjkl".map(String.init)
        if count <= letters.count { return Array(letters.prefix(count)) }
        var level = letters
        while level.count * letters.count < count {
            level = level.flatMap { prefix in letters.map { prefix + $0 } }
        }
        // Each split buys up to eight more leaves. Keep every short leaf we can.
        let short = level.count - (count - level.count + 7) / 8
        if !old.isEmpty {
            let used = Set(old.map(\.text))
            let split = Dictionary(grouping: old, by: { String($0.text.dropLast()) })
            let free = level.filter { !used.contains($0) }
            level = level.filter { used.contains($0) } + free.sorted {
                (split[$0]?.count ?? 0) < (split[$1]?.count ?? 0)
            }
        }
        var result = Array(level.prefix(short))
        // Leave the newest split partially filled so older groups keep their letters.
        var slots = count - short - (level.count - short - 1) * letters.count
        for prefix in level.dropFirst(short) {
            for letter in letters.prefix(slots) {
                result.append(prefix + letter)
            }
            slots = letters.count
        }
        return result
    }
}
