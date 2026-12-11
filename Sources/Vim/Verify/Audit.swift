/// What a command did to the field, from three reads in the field model's offsets: the field it started from, the goal its
/// plan predicted, and the field after it ran. It names no editor and knows no way of acting.
public struct Audit: Equatable, Sendable {
    public enum Verdict: String, Sendable {
        /// The text and the caret are the goal's.
        case met
        /// The text is the goal's, the caret is not.
        case caretOff = "caret-off"
        /// The text is as it was, and the caret is where the command started or on what it was about to change.
        case noEffect = "no-effect"
        /// The text is as it was, and the caret is somewhere else.
        case selectionOff = "selection-off"
        /// The text is neither as it was nor the goal's.
        case textOff = "text-off"
        /// A read went unanswered, or the goal predicts nothing.
        case unreadable
    }

    /// The classes of a command that did not do what it meant to the text.
    public static let failures: Set<Verdict> = [.noEffect, .selectionOff, .textOff]

    public enum Unread: String, Sendable {
        /// The plan predicts no text, as in the blind lane or after `u`.
        case goal
        /// The read after the command went unanswered or ran out of time.
        case read
        /// The field model failed to build for the read before or after, so their texts are not in the same offsets.
        case model
    }

    /// Where the text read differs from the goal's, in UTF-16 units: removed from the goal's and inserted in their place.
    public struct Shape: Equatable, Sendable {
        public let at: Int
        public let removed: Int
        public let inserted: Int
    }

    public let verdict: Verdict
    public let want: Range<Int>?
    public let got: Range<Int>?
    public let shape: Shape?
    public let unread: Unread?

    init(_ verdict: Verdict, want: Range<Int>? = nil, got: Range<Int>? = nil, shape: Shape? = nil, unread: Unread? = nil) {
        (self.verdict, self.want, self.got, self.shape, self.unread) = (verdict, want, got, shape, unread)
    }

    public static func classify(before: FieldSnapshot, goal: Goal?, after: FieldSnapshot?) -> Audit {
        guard let goal, let predicted = goal.text, let start = before.text else { return Audit(.unreadable, unread: .goal) }
        let want = goal.selection
        guard !before.incomplete else { return Audit(.unreadable, want: want, unread: .model) }
        guard let after, let now = after.text else { return Audit(.unreadable, want: want, unread: .read) }
        let caret = after.selection
        // Only a `textContent` read has breaks, so differing ones were read under different offsets answers.
        guard !after.incomplete, (after.breaks == nil) == (before.breaks == nil) else {
            return Audit(.unreadable, want: want, got: caret, unread: .model)
        }
        func audit(_ verdict: Verdict) -> Audit { Audit(verdict, want: want, got: caret) }
        let unread = Audit(.unreadable, want: want, unread: .read)
        let started = [before.selection, before.cursor.map { $0.lowerBound..<$0.lowerBound }].compactMap { $0 }
        if now != predicted, now != start {
            return Audit(.textOff, want: want, got: caret, shape: shape(from: predicted, to: now))
        }
        if predicted != start, now == start {
            guard let caret else { return unread }
            // An edit the field ignored can leave the caret on the range it was to replace.
            return audit(started.contains(caret) || caret == goal.acted ? .noEffect : .selectionOff)
        }
        guard let want else { return audit(.met) }
        guard let caret else { return unread }
        if caret == want || caret == goal.cursor { return audit(.met) }
        return audit(predicted == start && started.contains(caret) ? .noEffect : .caretOff)
    }

    static func shape(from goal: String, to read: String) -> Shape {
        let (old, new) = (Array(goal.utf16), Array(read.utf16))
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            suffix += 1
        }
        return Shape(at: prefix, removed: old.count - prefix - suffix, inserted: new.count - prefix - suffix)
    }

    /// Offsets and counts only, never the text.
    public var traceFields: String {
        func range(_ range: Range<Int>?) -> String { range.map { "\($0.lowerBound)..\($0.upperBound)" } ?? "nil" }
        var line = "\(verdict.rawValue) want \(range(want)) got \(range(got))"
        if let shape { line += " shape=@\(shape.at)-\(shape.removed)+\(shape.inserted)" }
        if let unread { line += " why=\(unread.rawValue)" }
        return line
    }

    /// What the loop did after the attempt: the way put off to go round, the undo's outcome, and why a failed attempt stayed.
    public static func roundFields(retry: Capability?, undo: String?, stay: String?) -> String {
        var line = ""
        if let retry { line += " retry=\(retry.rawValue)" }
        if let undo { line += " undo=\(undo)" }
        if let stay { line += " stay=\(stay)" }
        return line
    }

    /// A `caretOff`'s repair: `fix=none` where no move was made and `held` says why, and `state=read` where uvim's state took
    /// the caret as read.
    public static func repairFields(_ audit: Audit?, held: String?, milliseconds: Int?, followed: Range<Int>?, leftInsert: Bool) -> String {
        func range(_ range: Range<Int>?) -> String { range.map { "\($0.lowerBound)..\($0.upperBound)" } ?? "nil" }
        var line = "fix=" + (audit.map { "\($0.verdict.rawValue) fixgot=\(range($0.got))" } ?? "none")
        if let held { line += " held=\(held)" }
        if let milliseconds { line += " fixms=\(milliseconds)" }
        if let followed { line += " state=read@\(range(followed))" }
        if leftInsert { line += " left=insert" }
        return line
    }
}
