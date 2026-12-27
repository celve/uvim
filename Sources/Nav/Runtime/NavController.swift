import AppKit
import Clickables
import Core
import Overlay
import os

/// Click labels and scroll keys for the front app, from its creation to `stop()`: `NavReducer` says what a key does, and this does it.
@MainActor
public final class NavController {
    private static let log = Logger(subsystem: Log.subsystem, category: "navigation")
    /// How long each scan of a window may take, one after another while they are cut short.
    private static let budgets = [Duration.milliseconds(120), .milliseconds(120), .milliseconds(400)]
    /// How long an Electron app takes, once first scanned, to tell what only a script makes clickable.
    private static let electronDelay = Duration.milliseconds(2_100)
    /// How long scroll keys go on using what the last scan or key found.
    private static let areasLast = Duration.seconds(2)
    private static let step = 60
    /// How long after a ⌘ shortcut the focus may still go where the user types next, and how much of that a key waits to know it.
    private static let shortcutLasts = Duration.seconds(1), focusSettles = Duration.milliseconds(400)

    private let scanner = ClickableScanner()
    private let overlay = LabelOverlay()
    private let badge = NavigationBadge()
    private let chord = Prefs.navigationChord
    private let stateChord = Prefs.navigationStateChord ?? Prefs.navigationChord
    private let takesBareKeys: () -> Bool
    private let onNavigating: (Bool) -> Void
    private let onInsert: () -> Void
    private let focusedText: () -> AXUIElement?
    private var reducer = NavReducer()
    private var token: InputHub.Token?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    private var keyAt = ContinuousClock.now
    private var shown: (scan: Scan<ElementHandle>, pid: pid_t)?
    private var scanning: Task<Void, Never>?
    private var mouseMonitor: Any?
    /// Hears the labelled window close, since an app's last one closes with no change of focus.
    private var closing: AXObserver?
    private var clicking: Task<Void, Never>?
    /// A click in the navigation state may have opened a menu, which needs the keys while it is up.
    private var hasClicked = false
    /// When the app last got a ⌘ shortcut in the navigation state, and the text field that had the focus then.
    private var shortcut: (at: ContinuousClock.Instant, field: AXUIElement?)?
    /// Keeps the badge on the front window, whose moves no app is sure to announce.
    private var badgeTimer: Timer?
    /// When each Electron app first scanned has its whole tree.
    private var electronTrees: [pid_t: ContinuousClock.Instant] = [:]

    /// The scan whose scroll areas are in use, and when a key last used them.
    private var areas: (pid: pid_t, scan: Scan<ElementHandle>, usedAt: ContinuousClock.Instant)?
    /// Scroll keys waiting for a scan of their app to find its areas.
    private var pending: (pid: pid_t, scrolls: [NavReducer.Scroll], scan: Task<Void, Never>)?

    /// `takesBareKeys` says whether the key in hand would reach nothing editable, in an app where navigation is on.
    /// `focusedText` reads which text field has the focus, nil for none; `onNavigating` hears the navigation state begin and end,
    /// and `onInsert` that `i` ended it.
    public init(takesBareKeys: @escaping () -> Bool, focusedText: @escaping () -> AXUIElement?,
                onNavigating: @escaping (Bool) -> Void, onInsert: @escaping () -> Void) {
        self.takesBareKeys = takesBareKeys
        self.focusedText = focusedText
        self.onNavigating = onNavigating
        self.onInsert = onInsert
        token = InputHub.shared.register(.trigger) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false }
        }
        observe(NSMenu.didBeginTrackingNotification, in: .default) { $0.leave("menu") }
        observe(NSWorkspace.activeSpaceDidChangeNotification, in: NSWorkspace.shared.notificationCenter) { $0.interrupt("space") }
        observe(NSWorkspace.didActivateApplicationNotification, in: NSWorkspace.shared.notificationCenter) { $0.leave("app") }
    }

    public func stop() {
        leave("stopped")
        token.map(InputHub.shared.unregister)
        token = nil
        observers.forEach { $0.center.removeObserver($0.token) }
        observers = []
    }

    /// As `interrupt`, and ends the navigation state.
    public func leave(_ reason: String) {
        interrupt(reason)
        if reducer.isNavigating { Self.log.debug("left: \(reason, privacy: .public)") }
        _ = perform(reducer.leave())
    }

    /// Drops the labels and all work under way, since the window or focus it was for has changed. The navigation state
    /// goes on, as uvim's own clicks move the focus too.
    public func interrupt(_ reason: String) {
        areas = nil
        pending?.scan.cancel()
        pending = nil
        clicking?.cancel()
        end(reason)
    }

    private func observe(_ name: Notification.Name, in center: NotificationCenter, _ act: @escaping @MainActor (NavController) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self.map(act) }
        }))
    }

    // MARK: - Keys

    private func handle(_ event: KeyEvent) -> Bool {
        let now = ContinuousClock.now
        let isChord = event.chord == chord, enters = event.chord == stateChord
        let isShortcut = event.mods.contains(.command)
        if reducer.isNavigating, hasClicked, isMenuUp { return false }
        if endsForTyping(waits: !isShortcut) { return false }
        var next = reducer
        guard let effects = next.key(event.characters, mods: event.mods, isRepeat: event.isRepeat, matchesChord: isChord, enters: enters),
              reducer.isActive || (isChord || enters ? isOnInFrontApp : takesBareKeys()) else {
            // The app gets this key, which may change what the labels are on.
            end("key")
            if reducer.isNavigating, isShortcut { shortcut = (.now, focusedText()) }
            return false
        }
        keyAt = now
        reducer = next
        return perform(effects)
    }

    /// Ends the navigation state once a ⌘ shortcut has put the focus in another text field, as ⌘F does. A key `waits` for that,
    /// so that the first letter of a search is neither lost nor a command.
    private func endsForTyping(waits: Bool) -> Bool {
        guard let shortcut, shortcut.at.duration(to: .now) < Self.shortcutLasts else { return false }
        while true {
            if let field = focusedText(), shortcut.field.map({ !CFEqual($0, field) }) ?? true {
                leave("typing")
                return true
            }
            guard waits, shortcut.at.duration(to: .now) < Self.focusSettles else { return false }
            usleep(5_000)
        }
    }

    private var isOnInFrontApp: Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return false }
        // While uvim's own menu is open, its keys are the menu's.
        return RunLoop.main.currentMode != .eventTracking && Prefs.navigates(in: app.bundleIdentifier)
    }

    /// The front app's windows on screen, front to back.
    private var frontWindows: [(level: Int32, frame: CGRect)] {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.filter { $0[kCGWindowOwnerPID as String] as? pid_t == front }.compactMap { window in
            guard let level = window[kCGWindowLayer as String] as? Int32, let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return (level, frame)
        }
    }

    private var isMenuUp: Bool { frontWindows.contains { $0.level == CGWindowLevelForKey(.popUpMenuWindow) } }

    private func showBadge(_ isOn: Bool) {
        badgeTimer?.invalidate()
        badgeTimer = nil
        guard isOn else { return badge.hide() }
        placeBadge()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.endsForTyping(waits: false) else { return }
                self.placeBadge()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        badgeTimer = timer
    }

    /// Low windows can be part of the one under them, as Chrome's link address and its toolbars in full screen are.
    private func placeBadge() {
        let windows = frontWindows.filter { $0.level == 0 }.map(\.frame)
        badge.show(on: windows.first { $0.height > 200 } ?? windows.first)
    }

    private func end(_ reason: String) {
        if reducer.isActive { Self.log.debug("ended: \(reason, privacy: .public)") }
        _ = perform(reducer.cancel())
    }

    /// False when the grab was refused, and the key is the app's.
    private func perform(_ effects: [NavReducer.Effect], isPartial: Bool = false) -> Bool {
        for (index, effect) in effects.enumerated() {
            switch effect {
            case .takeKeys:
                guard takeKeys() else {
                    _ = reducer.leave()
                    return false
                }
            case .releaseKeys: releaseKeys()
            case .scan(let invocation): scanWindow(for: invocation)
            case .show(let hints):
                var typed = ""
                if case .narrow(let prefix)? = effects.dropFirst(index + 1).first { typed = prefix }
                overlay.show(hints.map { OverlayLabel(text: $0.text, target: $0.target.frame) }, typed: typed, isPartial: isPartial)
                return true
            case .narrow(let typed): overlay.narrow(to: typed)
            case .hide:
                stopScanning()
                overlay.hide()
            case .badge(let isOn):
                hasClicked = false
                shortcut = nil
                showBadge(isOn)
                onNavigating(isOn)
            case .insert: onInsert()
            case .beep: NSSound.beep()
            case .click(let target, let click): self.click(target, click)
            case .scroll(let scroll): self.scroll(scroll)
            }
        }
        return true
    }

    private func takeKeys() -> Bool {
        guard let token, InputHub.shared.grab(token, onLoss: { [weak self] in self?.leave("\($0)") }) else { return false }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        ) { [weak self] event in
            // Fingers at rest on a trackpad send scrolls that go nowhere.
            if event.type == .scrollWheel, event.scrollingDeltaX == 0, event.scrollingDeltaY == 0 { return }
            if event.cgEvent.map(SynthTag.isSelf) == true { return }
            MainActor.assumeIsolated { event.type == .scrollWheel ? self?.end("wheel") : self?.leave("mouse") }
        }
        return true
    }

    private func releaseKeys() {
        token.map(InputHub.shared.release)
        stopScanning()
        mouseMonitor.map(NSEvent.removeMonitor)
        mouseMonitor = nil
    }

    private func stopScanning() {
        scanning?.cancel()
        scanning = nil
        closing.map { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource($0), .commonModes) }
        closing = nil
    }

    private func hearClosing(of window: AXUIElement, in pid: pid_t) {
        guard closing == nil, AXObserverCreate(pid, { _, _, _, controller in
            guard let controller else { return }
            MainActor.assumeIsolated { Unmanaged<NavController>.fromOpaque(controller).takeUnretainedValue().interrupt("window") }
        }, &closing) == .success, let closing else { return }
        AXObserverAddNotification(closing, window, kAXUIElementDestroyedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(closing), .commonModes)
    }

    // MARK: - Labels

    private func scanWindow(for invocation: Int) {
        guard let app = NSWorkspace.shared.frontmostApplication else { return end("no app") }
        let pid = app.processIdentifier
        scanning = Task { [weak self, scanner] in
            for (index, budget) in Self.budgets.enumerated() {
                let scan = await scanner.scan(pid: pid, budget: budget)
                guard !Task.isCancelled, let self else { return }
                let scansAgain = scan?.isCutShort == true && index + 1 < Self.budgets.count
                if scansAgain, scan?.clickables.isEmpty == true { continue }
                self.show(scan, of: pid, for: invocation)
                if !scansAgain { break }
            }
            guard let self, app.isElectron else { return }
            let treeAt = self.electronTrees[pid] ?? .now + Self.electronDelay
            self.electronTrees[pid] = treeAt
            guard .now < treeAt else { return }
            try? await Task.sleep(until: treeAt)
            guard !Task.isCancelled, let scan = await scanner.scan(pid: pid), !scan.isCutShort, !Task.isCancelled else { return }
            self.show(scan, of: pid, for: invocation)
        }
    }

    private func show(_ scan: Scan<ElementHandle>?, of pid: pid_t, for invocation: Int) {
        let scanned = ContinuousClock.now, targets = scan?.clickables ?? []
        let isPartial = scan.map { $0.stats.stop != .complete || $0.stats.lacksPage } ?? false
        shown = scan.map { ($0, pid) }
        keepAreas(of: scan, of: pid)
        _ = perform(reducer.scanned(invocation, targets: targets), isPartial: isPartial)
        if targets.isEmpty { NSSound.beep() }
        if reducer.isActive, let window = scan?.root?.element { hearClosing(of: window, in: pid) }
        Self.log.debug("""
            labels=\(targets.count) partial=\(isPartial) ms after the key: scanned=\(self.keyAt.duration(to: scanned) / .milliseconds(1)) \
            shown=\(self.keyAt.duration(to: .now) / .milliseconds(1))
            """)
    }

    private func click(_ target: Clickable, _ click: NavReducer.Click) {
        guard let shown, let element = shown.scan.node(target.id)?.element else { return }
        areas = nil
        hasClicked = true
        clicking?.cancel()
        clicking = Task {
            let point = await ClickAim.point(on: target, element, in: shown.pid)
            guard !Task.isCancelled else { return }
            let outcome = Pointer.click(click.pointerClick, at: point, on: element, in: shown.pid, windows: shown.scan.windows(of: target.id))
            Self.log.debug("click on \(target.role, privacy: .public): \("\(outcome)", privacy: .public)")
            switch outcome {
            case .clicked, .pressed: break
            case .covered, .failed: NSSound.beep()
            }
        }
    }

    // MARK: - Scrolling

    private func scroll(_ scroll: NavReducer.Scroll) {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        if pending?.pid == pid {
            pending?.scrolls.append(scroll)
            return
        }
        if let areas, areas.pid == pid, areas.usedAt.duration(to: .now) < Self.areasLast, areas.scan.isUndisturbed() { return post(scroll) }
        pending?.scan.cancel()
        pending = (pid, [scroll], Task { [weak self, scanner] in
            var scan: Scan<ElementHandle>?
            for budget in Self.budgets {
                scan = await scanner.scan(pid: pid, budget: budget)
                guard !Task.isCancelled else { return }
                if scan?.lacksAreas != true { break }
            }
            guard let self else { return }
            let scrolls = self.pending?.scrolls ?? []
            self.pending = nil
            self.keepAreas(of: scan, of: pid)
            scrolls.forEach(self.post)
        })
    }

    private func keepAreas(of scan: Scan<ElementHandle>?, of pid: pid_t) {
        areas = scan.flatMap { $0.lacksAreas && !$0.scrollAreas.isEmpty ? nil : (pid, $0, .now) }
    }

    private func post(_ scroll: NavReducer.Scroll) {
        guard let areas else { return NSSound.beep() }
        self.areas?.usedAt = .now
        guard let spot = ScrollSpot(among: areas.scan.scrollAreas, pointer: CGEvent(source: nil)?.location, reaches: { area, point in
            Pointer.windowOwner(at: point, among: areas.scan.windows(of: area.id)) == areas.pid
        }) else { return NSSound.beep() }
        let half = Int(spot.height / 2)
        switch scroll {
        case .down: Pointer.scroll(at: spot.point, down: Self.step, by: .pixel)
        case .up: Pointer.scroll(at: spot.point, down: -Self.step, by: .pixel)
        case .right: Pointer.scroll(at: spot.point, right: Self.step, by: .pixel)
        case .left: Pointer.scroll(at: spot.point, right: -Self.step, by: .pixel)
        case .halfDown: Pointer.scroll(at: spot.point, down: half, by: .pixel)
        case .halfUp: Pointer.scroll(at: spot.point, down: -half, by: .pixel)
        case .top: Pointer.scroll(at: spot.point, to: .top)
        case .bottom: Pointer.scroll(at: spot.point, to: .bottom)
        }
    }
}

private extension Scan {
    /// Worth scanning again: time ran out, or Chromium had yet to list its page.
    var isCutShort: Bool { stats.stop == .budget || stats.lacksPage }
    /// Cut short before it had a scroll area whose window it could tell, as a scroll needs.
    var lacksAreas: Bool { isCutShort && scrollAreas.allSatisfy { windows(of: $0.id) == [] } }
}

private extension NavReducer.Click {
    var pointerClick: PointerClick {
        switch self {
        case .left: .left
        case .command: .command
        case .right: .right
        case .double: .double
        }
    }
}

private extension NSRunningApplication {
    var isElectron: Bool {
        bundleURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path) } ?? false
    }
}
