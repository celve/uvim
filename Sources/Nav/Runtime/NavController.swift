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
    /// How long after a ⌘ shortcut the focus may still go where the user types next, and for how much of that a letter is no command.
    private static let shortcutLasts = Duration.seconds(1), focusSettles = Duration.milliseconds(400)

    private let scanner = ClickableScanner()
    private let overlay = LabelOverlay()
    private let takesBareKeys: () -> Bool
    private let onNavigating: (Bool) -> Void
    private let onInsert: () -> Void
    private let beforeClick: () -> Void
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
    private var watching: Task<Void, Never>?
    /// When each Electron app first scanned has its whole tree.
    private var electronTrees: [pid_t: ContinuousClock.Instant] = [:]

    /// The scan whose scroll areas are in use, and when a key last used them.
    private var areas: (pid: pid_t, scan: Scan<ElementHandle>, usedAt: ContinuousClock.Instant)?
    /// `page`: what a web pane shows, a section itself, nil for one of AppKit's, which gestures move by the wrong distance while the pointer is elsewhere.
    private var choice: (window: ElementHandle, pane: ElementHandle, page: AXUIElement?, isSection: Bool)?
    private var windowObserver: AXObserver?
    /// The gesture that scroll keys on the chosen pane share while they come one soon after another, and what ends it.
    private var burst: (spot: ScrollSpot, way: NavReducer.Scroll.Way, end: Task<Void, Never>)?
    private var pace = ScrollPace()
    /// Scroll keys waiting for a scan of their app to find its areas, or for the last ones to come to rest.
    private var pending: (pid: pid_t, scrolls: [NavReducer.Scroll], task: Task<Void, Never>)?

    /// `takesBareKeys` says whether the key in hand would reach nothing editable, in an app where navigation is on.
    /// `focusedText` reads which text field has the focus, nil for none; `onNavigating` hears the navigation state begin and end,
    /// `onInsert` that `i` ended it, and `beforeClick` that uvim is about to click.
    public init(takesBareKeys: @escaping () -> Bool, focusedText: @escaping () -> AXUIElement?,
                onNavigating: @escaping (Bool) -> Void, onInsert: @escaping () -> Void,
                beforeClick: @escaping () -> Void) {
        self.takesBareKeys = takesBareKeys
        self.focusedText = focusedText
        self.onNavigating = onNavigating
        self.onInsert = onInsert
        self.beforeClick = beforeClick
        token = InputHub.shared.register(.trigger) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) ?? false }
        }
        observe(NSMenu.didBeginTrackingNotification, in: .default) { $0.leave("menu") }
        observe(NSWorkspace.activeSpaceDidChangeNotification, in: NSWorkspace.shared.notificationCenter) {
            $0.overlay.drop()
            $0.clearChoice()
            $0.interrupt("space")
        }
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
        clearChoice()
        overlay.drop()
        interrupt(reason)
        if reducer.isNavigating { Self.log.debug("left: \(reason, privacy: .public)") }
        _ = perform(reducer.leave())
    }

    /// Drops the labels and all work under way for a window or focus that has changed; the navigation state goes on, as uvim's own
    /// clicks move the focus too.
    public func interrupt(_ reason: String) {
        areas = nil
        dropPending()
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
        let trigger = NavReducer.trigger(event)
        let isShortcut = event.mods.contains(.command)
        if reducer.isNavigating, hasClicked, isMenuUp { return false }
        if endsForTyping() { return false }
        // The focus may be on its way to a text field, so a letter is dropped: neither a command nor typed in the wrong place.
        if let shortcut, shortcut.at.duration(to: now) < Self.focusSettles, !isShortcut, event.characters != "\u{1b}" {
            if !event.isRepeat { NSSound.beep() }
            return true
        }
        var next = reducer
        guard let effects = next.key(event.characters, mods: event.mods, isRepeat: event.isRepeat, enters: trigger != nil),
              reducer.isActive || (trigger?.scope == .anywhere ? isOnInFrontApp : takesBareKeys()) else {
            // The app gets this key, which may change what the labels are on.
            end("key")
            if reducer.isNavigating, isShortcut { watchFocus() }
            return false
        }
        keyAt = now
        reducer = next
        return perform(effects)
    }

    /// Looks where a ⌘ shortcut puts the focus even if no key follows.
    private func watchFocus() {
        shortcut = (.now, focusedText())
        watching?.cancel()
        watching = Task { [weak self] in
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self, self.shortcut != nil, !self.endsForTyping() else { return }
            }
        }
    }

    /// Ends the navigation state once a ⌘ shortcut has put the focus in another text field, as ⌘F does.
    private func endsForTyping() -> Bool {
        guard let shortcut, shortcut.at.duration(to: .now) < Self.shortcutLasts, let field = focusedText(),
              shortcut.field.map({ !CFEqual($0, field) }) ?? true else { return false }
        leave("typing")
        return true
    }

    private var isOnInFrontApp: Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return false }
        // While uvim's own menu is open, its keys are the menu's.
        return RunLoop.main.currentMode != .eventTracking && Prefs.navigates(in: app.bundleIdentifier)
    }

    private var isMenuUp: Bool {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains {
            $0[kCGWindowOwnerPID as String] as? pid_t == front && $0[kCGWindowLayer as String] as? Int32 == CGWindowLevelForKey(.popUpMenuWindow)
        }
    }

    private func end(_ reason: String) {
        if reducer.isActive { Self.log.debug("ended: \(reason, privacy: .public)") }
        // A click may itself move the focus, so its flash runs on.
        overlay.drop(keepsFlash: true)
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
            case .showPanes(let names):
                guard let shown else { return false }
                overlay.show(zip(names, shown.scan.panes).map { OverlayLabel(text: $0, target: $1.label) }, isPartial: isPartial)
            case .choose(let index): choose(index)
            case .narrow(let typed): overlay.narrow(to: typed)
            case .hide:
                stopScanning()
                var chosen: CGRect?
                if case .click(let target, _)? = effects.last { chosen = target.frame }
                if case .choose(let index)? = effects.last { chosen = shown?.scan.panes[index].label }
                overlay.hide(choosing: chosen)
            case .navigating(let isOn):
                hasClicked = false
                shortcut = nil
                if !isOn { clearChoice() }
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
        monitorMouse()
        return true
    }

    private func monitorMouse() {
        guard mouseMonitor == nil else { return }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        ) { [weak self] event in
            // Fingers at rest on a trackpad send scrolls that go nowhere.
            if event.type == .scrollWheel, event.scrollingDeltaX == 0, event.scrollingDeltaY == 0 { return }
            if event.cgEvent.map(SynthTag.isSelf) == true { return }
            MainActor.assumeIsolated {
                guard event.type == .scrollWheel else { self?.leave("mouse"); return }
                // The app has ended our gesture for the user's own.
                self?.endBurst(posting: false)
                self?.end("wheel")
            }
        }
    }

    private func releaseKeys() {
        token.map(InputHub.shared.release)
        stopScanning()
        guard choice == nil else { return }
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
        let panes = reducer.pickingPane
        if panes || choice != nil { dropPending() }
        if panes { clearChoice() }
        scanning = Task { [weak self, scanner] in
            for (index, budget) in Self.budgets.enumerated() {
                let scan = await scanner.scan(pid: pid, budget: budget, findsSections: panes)
                guard !Task.isCancelled, let self else { return }
                let scansAgain = scan?.isCutShort == true && index + 1 < Self.budgets.count
                if panes {
                    // A first Chromium scan can list just the page and still report completion.
                    if scansAgain && scan?.panes.isEmpty == true || index == 0 && scan?.panes.count == 1 { continue }
                    self.show(scan, of: pid, for: invocation)
                    return
                }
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
        let panes = reducer.pickingPane
        let count = panes ? scan?.panes.count ?? 0 : targets.count
        _ = perform(reducer.scanned(invocation, targets: targets, panes: count, partial: isPartial), isPartial: isPartial)
        if !panes && targets.isEmpty { NSSound.beep() }
        if scanning != nil, reducer.isActive, let window = scan?.root?.element { hearClosing(of: window, in: pid) }
        Self.log.debug("""
            labels=\(count) partial=\(isPartial) ms after the key: scanned=\(self.keyAt.duration(to: scanned) / .milliseconds(1)) \
            shown=\(self.keyAt.duration(to: .now) / .milliseconds(1))
            """)
    }

    private func click(_ target: Clickable, _ click: NavReducer.Click) {
        guard let shown, let element = shown.scan.node(target.id)?.element else { return }
        areas = nil
        hasClicked = true
        clicking?.cancel()
        clicking = Task {
            let aim = await ClickAim.aim(at: target, element, in: shown.pid)
            guard !Task.isCancelled else { return }
            beforeClick()
            let outcome = Pointer.click(click.pointerClick, at: aim.point, on: element, in: shown.pid, windows: shown.scan.windows(of: target.id))
            Self.log.debug("click on \(target.role, privacy: .public): \("\(outcome)", privacy: .public)")
            switch outcome {
            case .clicked, .pressed:
                shortcut = nil  // From here on the click may move the focus, which ends nothing.
                overlay.flash(aim.frame)
            case .covered, .failed: NSSound.beep()
            }
        }
    }

    // MARK: - Scrolling

    private func dropPending() {
        pending?.task.cancel()
        pending = nil
    }

    private func clearChoice() {
        // Else keys meant for the pane would go wherever the pointer is.
        if choice != nil { dropPending() }
        endBurst()
        choice = nil
        windowObserver.map { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource($0), .commonModes) }
        windowObserver = nil
        if !reducer.isActive {
            mouseMonitor.map(NSEvent.removeMonitor)
            mouseMonitor = nil
        }
    }

    private func choose(_ index: Int) {
        guard let shown, let window = shown.scan.root else { return }
        let area = shown.scan.panes[index]
        guard let pane = shown.scan.node(area.id) else { return }
        let reader = AXReader(deadline: .now + .milliseconds(50), messagingTimeout: 0.05)
        func page(_ element: AXUIElement) -> AXUIElement? { reader.attributes([kAXRoleAttribute], of: element).string(0) == "AXWebArea" ? element : nil }
        let shows = area.isSection ? pane.element : page(pane.element) ?? reader.attributes([kAXChildrenAttribute], of: pane.element).elements(0)?.first.flatMap(page)
        choice = (window, pane, shows, area.isSection)
        monitorMouse()
        overlay.flash(area.extent, standalone: shown.scan.panes.count == 1)
        // A window switch and back can happen without a single scroll key between them.
        guard AXObserverCreate(shown.pid, { _, _, _, controller in
            guard let controller else { return }
            MainActor.assumeIsolated { Unmanaged<NavController>.fromOpaque(controller).takeUnretainedValue().clearChoice() }
        }, &windowObserver) == .success, let windowObserver else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(windowObserver, AXUIElementCreateApplication(shown.pid), kAXFocusedWindowChangedNotification as CFString, context)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(windowObserver), .commonModes)
    }

    private func scroll(_ scroll: NavReducer.Scroll) {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        if pending?.pid == pid {
            choice == nil ? pending?.scrolls.append(scroll) : pending?.scrolls.queue(scroll)
            return
        }
        if choice?.page != nil {
            // Ended this early it can coast on, but the jump overrides that.
            if scroll.way == .jump { endBurst() }
            if let until = pace.wait(for: scroll, at: .now) {
                return wait(with: scroll, in: pid) { [weak self] in
                    try? await Task.sleep(until: until, tolerance: .zero)
                    guard !Task.isCancelled else { return }
                    self?.takePending().forEach { self?.scroll($0) }
                }
            }
            if let burst, burst.way == scroll.way, showsPage() { return post(scroll, at: burst.spot) }
            endBurst()
        }
        if let areas, areas.pid == pid, areas.usedAt.duration(to: .now) < Self.areasLast, choice != nil || areas.scan.isUndisturbed() {
            if route(scroll) { return }
            if choice == nil { return NSSound.beep() }
        }
        wait(with: scroll, in: pid) { [weak self, scanner] in
            var scan: Scan<ElementHandle>?
            for budget in Self.budgets {
                let choice = self?.choice, kept = choice?.isSection == true ? choice?.pane : nil
                scan = await scanner.scan(pid: pid, budget: budget, findsSections: choice != nil, keeping: kept)
                guard !Task.isCancelled, let self else { return }
                let missesChoice = self.choice.map { scan?.isCutShort == true && scan?.area(of: $0.pane) == nil } ?? false
                if scan?.lacksAreas != true, !missesChoice { break }
            }
            guard let self else { return }
            self.keepAreas(of: scan, of: pid)
            for (index, scroll) in self.takePending().enumerated() {
                if index > 0, self.choice != nil {
                    self.scroll(scroll)
                } else if !self.route(scroll, isFresh: true) {
                    NSSound.beep()
                    if self.choice != nil { return }
                }
            }
        }
    }

    private func wait(with scroll: NavReducer.Scroll, in pid: pid_t, _ work: @escaping @MainActor () async -> Void) {
        pending?.task.cancel()
        pending = (pid, [scroll], Task { await work() })
    }

    private func takePending() -> [NavReducer.Scroll] {
        defer { pending = nil }
        return pending?.scrolls ?? []
    }

    private func keepAreas(of scan: Scan<ElementHandle>?, of pid: pid_t) {
        areas = scan.flatMap { $0.lacksAreas && !$0.scrollAreas.isEmpty ? nil : (pid, $0, .now) }
    }

    /// False when nothing takes it; for the chosen pane a fresh scan may then find a point that does.
    private func route(_ scroll: NavReducer.Scroll, isFresh: Bool = false) -> Bool {
        guard let areas else { return false }
        self.areas?.usedAt = .now
        let scan = areas.scan, isWhole = isFresh && scan.stats.stop == .complete && !scan.stats.lacksPage
        var chosen: ScrollArea?
        if let choice {
            chosen = scan.root == choice.window ? scan.area(of: choice.pane) : nil
            if let chosen {
                guard isWhole || showsPage() && chosen.isClear(in: areas.pid, pane: choice.pane.element, isWeb: choice.page != nil) else { return false }
            } else {
                let mayBeThere = !isWhole || scan.stats.isKeptAway || scan.isCovered(choice.pane.element, in: areas.pid)
                guard isFresh, let root = scan.root, root != choice.window || !mayBeThere else { return false }
                clearChoice()
            }
        }
        guard let spot = ScrollSpot(among: scan.scrollAreas, pointer: CGEvent(source: nil)?.location, chosen: chosen, reaches: { area, point in
            Pointer.windowOwner(at: point, among: scan.windows(of: area.id)) == areas.pid
        }) else { return false }
        post(scroll, at: spot)
        return true
    }

    private func post(_ scroll: NavReducer.Scroll, at spot: ScrollSpot) {
        let half = Int(spot.height / 2)
        let (down, right) = switch scroll {
        case .down: (Self.step, 0)
        case .up: (-Self.step, 0)
        case .right: (0, Self.step)
        case .left: (0, -Self.step)
        case .halfDown: (half, 0)
        case .halfUp: (-half, 0)
        case .top, .bottom: (0, 0)
        }
        if scroll.way == .jump {
            Pointer.scroll(at: spot.point, to: scroll == .top ? .top : .bottom)
        } else if choice?.page == nil {
            Pointer.scroll(at: spot.point, down: down, right: right, by: .pixel)
        } else {
            // WebKit keeps to a gesture only if its first event scrolls, and can drop what that one scrolls.
            let first = burst == nil ? CGPoint(x: right.signum(), y: down.signum()) : .zero
            if burst == nil { Pointer.scroll(at: spot.point, down: Int(first.y), right: Int(first.x), by: .pixel, as: .began) }
            Pointer.scroll(at: spot.point, down: down - Int(first.y), right: right - Int(first.x), by: .pixel, as: .changed)
            burst?.end.cancel()
            burst = (spot, scroll.way, Task { [weak self] in
                try? await Task.sleep(for: ScrollPace.pause, tolerance: .zero)
                if !Task.isCancelled { self?.endBurst() }
            })
        }
        if choice?.page != nil { pace.went(scroll, at: .now) }
    }

    /// False once another page has replaced the chosen one: that one then names no window, though Chromium still tells its place and Safari sends no focus notice.
    private func showsPage() -> Bool {
        guard let choice, let page = choice.page else { return true }
        let reader = AXReader(deadline: .now + .milliseconds(12), messagingTimeout: 0.012)
        return reader.attributes([kAXWindowAttribute], of: page).element(0).map { CFEqual($0, choice.window.element) } ?? false
    }

    private func endBurst(posting: Bool = true) {
        guard let burst else { return }
        burst.end.cancel()
        self.burst = nil
        pace.ended(at: .now)
        if posting { Pointer.scroll(at: burst.spot.point, by: .pixel, as: .ended) }
    }
}

private extension Scan {
    /// Worth scanning again: time ran out, or Chromium had yet to list its page.
    var isCutShort: Bool { stats.stop == .budget || stats.lacksPage }
    /// Cut short before it had a scroll area whose window it could tell, as a scroll needs.
    var lacksAreas: Bool { isCutShort && scrollAreas.allSatisfy { windows(of: $0.id) == [] } }
}

private extension Scan<ElementHandle> {
    func area(of pane: ElementHandle) -> ScrollArea? { panes.first { node($0.id) == pane } }

    /// Whether a pane that is not listed is still in the window, under panes inside it or another app's window, though a browser's last page may answer yet.
    @MainActor func isCovered(_ pane: AXUIElement, in pid: pid_t) -> Bool {
        let reader = AXReader(deadline: .now + .milliseconds(100), messagingTimeout: 0.05)
        let shown = reader.attributes(["AXPosition", "AXSize"], of: pane).frame(position: 0, size: 1)?.intersection(window) ?? .null
        if !shown.isEmpty, Pointer.windowOwner(at: CGPoint(x: shown.midX, y: shown.midY)) != pid { return true }
        return scrollAreas.contains { area in
            var outer = node(area.id)?.element
            while let element = outer {
                if CFEqual(element, pane) { return true }
                outer = reader.attributes([kAXParentAttribute], of: element).element(0)
            }
            return reader.pastDeadline
        }
    }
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

private extension ScrollArea {
    /// Whether the pane is where the scan saw it, with nothing that scrolls inside it at its hit point; false too where the app does not say in time.
    func isClear(in pid: pid_t, pane: AXUIElement, isWeb: Bool) -> Bool {
        let reader = AXReader(deadline: .now + .milliseconds(12), messagingTimeout: 0.005)
        let attrs = reader.attributes(["AXPosition", "AXSize", "AXRole", "AXChildren"], of: pane)
        // A list moves in the pane that scrolls it, so of a section only the point must still be on it.
        guard let now = attrs.frame(position: 0, size: 1), isSection ? now.contains(hitPoint) : now == frame else { return false }
        // Chromium answers a first hit test with what was there before, so it is asked for its frames.
        let page = isSection || attrs.string(2) == "AXWebArea" ? pane : attrs.elements(3)?.first
        if let page, reader.attributes([AX.chromiumNodeIDAttribute], of: page).string(0) != nil {
            let query = ["AXSearchKey": ["AXFrameSearchKey"], "AXVisibleOnly": true, "AXDirection": "AXDirectionNext", "AXResultsLimit": -1] as CFDictionary
            guard let frames = reader.answer("AXUIElementsForSearchPredicate", to: query, of: page) as? [AXUIElement] else { return false }
            return isClear(of: frames.filter { !CFEqual($0, page) }.map { reader.attributes(["AXPosition", "AXSize"], of: $0).frame(position: 0, size: 1) })
        }
        // AppKit has the same room as above, asked for point by point; Safari's gestures need none.
        let app = AXUIElementCreateApplication(pid), steps: [(CGFloat, CGFloat)] = isWeb ? [(0, 0)] : [(0, 0), (0, -60), (0, 60), (-60, 0), (60, 0)]
        let points = steps.map { CGPoint(x: hitPoint.x + $0.0, y: hitPoint.y + $0.1) }
        return points.filter { point in visible.contains { $0.contains(point) } }.allSatisfy { point in
            var hit = reader.element(at: point, of: app)
            while let element = hit {
                if CFEqual(element, pane) { return true }
                let row = reader.attributes([kAXRoleAttribute, kAXParentAttribute], of: element)
                if row.string(0) == "AXScrollArea" { return false }
                hit = row.element(1)
            }
            return false
        }
    }
}
