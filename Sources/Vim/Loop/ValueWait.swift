/// How the command loop waits for a field's `AXValue`, with the reads and the clock passed in, so the runtime's wait runs in tests.
enum ValueWait {
    /// Reads until `want` shows, or the same other text than `from` reads twice running, or `limit` seconds pass; an unanswered
    /// read is read again, and the last answered read is the result, nil where none answered.
    static func value(
        _ want: String, from: String, limit: Double, read: () -> String?, sleep: () -> Void, elapsed: () -> Double
    ) -> String? {
        var last: String?
        while true {
            let shown = read()
            if let shown {
                if shown == want || shown != from && shown == last { return shown }
                last = shown
            }
            guard elapsed() < limit else { return last }
            sleep()
        }
    }
}
