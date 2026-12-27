/// uvim ignores its own windows but for the Help window's practice field; pure, so `make test` covers it.
public enum OwnWindow {
    /// The practice field's accessibility identifier.
    public static let practiceField = "uvim.practice"

    /// Whether uvim may engage a field of process `pid`, itself being `own`.
    public static func engages(pid: Int32?, own: Int32, identifier: String?) -> Bool {
        pid != own || identifier == practiceField
    }
}
