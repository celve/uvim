import AppKit
import Core
import os

/// Scans an app's focused window on a queue of its own, never the main thread, whose event tap a slow app would stall.
public actor ClickableScanner {
    private static let log = Logger(subsystem: Log.subsystem, category: "clickables")
    /// Hit tests one scan may make, at about 0.1 ms each: five for a plain window above and thirteen for an alert.
    private static let hitTests = 100

    private let queue = DispatchSerialQueue(label: "\(Log.subsystem).clickables", qos: .userInteractive)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private nonisolated let epoch = OSAllocatedUnfairLock(initialState: UInt64(0))

    public init() {}

    /// Whether a target is from the latest scan, with nothing since to say the screen changed.
    public nonisolated func isCurrent(_ id: ClickableID) -> Bool {
        epoch.withLock { $0 == id.epoch }
    }

    /// Makes every target so far stale, for a focus or window change.
    public nonisolated func invalidate() {
        epoch.withLock { $0 += 1 }
    }

    /// Scans the front app, or `pid`, until `budget` runs out; a call the app is sitting on by then may take `callTimeout` more.
    /// Nil when the app has no focused window; an app that never answered gets an empty scan that stopped on its budget.
    public func scan(
        pid: pid_t? = nil, budget: Duration = .milliseconds(80), callTimeout: Duration = .milliseconds(160), limits: ScanLimits = ScanLimits()
    ) -> Scan<ElementHandle>? {
        let start = ContinuousClock.now
        let epoch = epoch.withLock { $0 += 1; return $0 }
        guard let pid = pid ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let reader = AXReader(deadline: start + budget, messagingTimeout: Float(callTimeout / .seconds(1)))
        let source = LiveSource(reader: reader)
        var stages = Scan<ElementHandle>.Stages()

        let window = source.focusedWindow(of: pid)
        stages.window = start.duration(to: .now)
        if window == nil, !reader.pastDeadline { return nil }

        var hits = 0
        func hit(_ point: CGPoint) -> Int? {
            hits += 1
            return hits > Self.hitTests || reader.pastDeadline ? nil : ScreenWindows.number(at: point)
        }
        let listing = ContinuousClock.now
        let covers = window?.frame.flatMap { ScreenWindows.covers(above: $0, of: pid, hit: hit) }
        stages.covers = listing.duration(to: .now)

        var scan = window.map {
            TreeWalk.scan(
                from: ElementHandle(element: $0.element), source: source.nodes, screens: AX.displayBounds(), occluders: covers?.solid ?? [],
                epoch: epoch, limits: limits, deadline: reader.deadline
            )
        } ?? Scan(window: .null, epoch: epoch, targets: [], areas: [], stats: .init(stop: .budget))
        let checking = ContinuousClock.now
        scan.remove(under: covers?.clear ?? [], hit: hit)
        stages.covers += checking.duration(to: .now)

        stages.reads = source.readTime
        stages.extraReads = source.extraTime
        scan.stats.stages = stages
        scan.stats.calls = source.calls
        scan.stats.covers = covers.map { $0.solid.count + $0.clear.count }
        scan.stats.elapsed = start.duration(to: .now)
        Self.log.debug("scan pid=\(pid) \(scan.trace, privacy: .public)")
        return scan
    }
}
