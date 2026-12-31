import AppKit
import Core
import os

/// Scans an app's focused window on a queue of its own, never the main thread, whose event tap a slow app would stall.
public actor ClickableScanner {
    private static let log = Logger(subsystem: Log.subsystem, category: "clickables")
    /// Hit tests one scan may make, at about 0.1 ms each: five for a plain window above and thirteen for an alert.
    private static let hitTests = 100
    /// Leaves 10 ms of the 250 a stalled app may cost for what follows the last call.
    private static let cap = Duration.milliseconds(240)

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

    /// Scans the front app, or `pid`, until `budget` runs out. A call the app is sitting on by then ends within 250 ms of the start,
    /// or within twice the budget for one over 120 ms, which is for tools.
    /// Nil when the app has no focused window, or when the task was cancelled before its turn; an app that never answered gets an empty scan that stopped on its budget.
    /// Its first scan makes a Chromium or Electron app build its pages' trees. A scan waits within its budget for a page that is not there yet,
    /// and `lacksPage` says it ended without one. An Electron app takes 2 s more to tell what only a script makes clickable.
    /// `findsSections` fills `Scan.panes`, with the section that is `kept`, last hit at that point, among them.
    public func scan(
        pid: pid_t? = nil, budget: Duration = .milliseconds(120), limits: ScanLimits = ScanLimits(),
        findsSections: Bool = false, keeping kept: (node: ElementHandle, point: CGPoint)? = nil
    ) -> Scan<ElementHandle>? {
        guard !Task.isCancelled else { return nil }
        let start = ContinuousClock.now
        let epoch = epoch.withLock { $0 += 1; return $0 }
        guard let pid = pid ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        // Never shorter than the budget, so a call that timed out has always used it up.
        let timeout = max(Self.cap - budget, budget)
        let reader = AXReader(deadline: start + budget, messagingTimeout: Float(timeout / .seconds(1)))
        let source = LiveSource(reader: reader)
        let hits = HitTests(limit: Self.hitTests, isExpired: { reader.pastDeadline }, window: ScreenWindows.number)
        var stages = Scan<ElementHandle>.Stages()
        var occluders: [Occluder]?
        var scan = Scan<ElementHandle>(window: .null, epoch: epoch, targets: [], areas: [], stats: .init(stop: .budget))

        source.askForFullTree(of: pid)
        let window = source.focusedWindow(of: pid)
        stages.window = start.duration(to: .now)
        if !reader.pastDeadline {
            guard let window else { return nil }
            let listing = ContinuousClock.now
            let screens = AX.displayBounds()
            let stack = ScreenWindows.stack()
            occluders = window.frame.flatMap { ScreenWindows.occluders(above: $0, of: pid, in: stack, screens: screens, hits: hits) }
            stages.covers = listing.duration(to: .now)
            var own = window.frame.flatMap { stack.number(of: pid, frame: $0) }
            // Several alike: asked before the walk, which may take all of the scan's time.
            if own == nil, let occluders, let frame = window.frame {
                var shown = Region(frame, within: screens)
                occluders.flatMap(\.drawn).forEach { shown.subtract($0) }
                own = source.number(of: window.element, at: shown.hitPoint, in: pid)
                if !stack.windows.contains(where: { $0.number == own && $0.isLike(frame, of: pid) }) { own = nil }
            }
            scan = TreeWalk.untilPage {
                TreeWalk.scan(
                    from: ElementHandle(element: window.element), source: source.nodes, screens: screens,
                    occluders: occluders ?? [], epoch: epoch, limits: limits,
                    findsSections: findsSections, keeping: kept, deadline: reader.deadline
                )
            } pause: {
                if reader.pastDeadline { return false }
                let pausing = ContinuousClock.now
                Thread.sleep(forTimeInterval: 0.004)
                stages.page += pausing.duration(to: .now)
                return !reader.pastDeadline
            }
            let checking = ContinuousClock.now
            scan.settle(under: occluders ?? [], hits: hits)
            stages.covers += checking.duration(to: .now)
            scan.root = ElementHandle(element: window.element)
            let numbers = (occluders ?? []).map { stack.number(of: pid, frame: $0.window) } + [own]
            let isTold = stack.windows.isEmpty || scan.identify(numbers) { source.number(of: source.window(of: $0.element), at: $1, in: pid) }
            if !isTold, scan.stats.stop == .complete, reader.pastDeadline { scan.stats.stop = .budget }
            scan.isUndisturbed = { [frame = window.frame, near = stack.near(window.frame, except: getpid())] in
                ScreenWindows.stack().near(frame, except: getpid()) == near
            }
        }

        stages.reads = source.readTime
        stages.extraReads = source.extraTime
        scan.stats.stages = stages
        scan.stats.calls = source.calls
        scan.stats.covers = occluders?.count
        scan.stats.elapsed = start.duration(to: .now)
        Self.log.debug("scan pid=\(pid) \(scan.trace, privacy: .public)")
        return scan
    }
}
