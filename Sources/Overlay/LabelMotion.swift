import CoreGraphics

/// How labels come and go, in seconds.
enum LabelMotion {
    static let appearing = 0.06, leaving = 0.04, flashing = 0.12
    /// Where a label's opacity starts, so that its letters can be read from the first frame.
    static let start: Float = 0.3
    /// With more labels than this nothing moves.
    static let most = 200

    static func moves(count: Int, reducesMotion: Bool) -> Bool {
        count <= most && !reducesMotion
    }
}
