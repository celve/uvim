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
    private var choice: (window: ElementHandle, pane: ElementHandle)?
    private var windowObserver: AXObserver?
    /// Scroll keys waiting for a scan of their app to find its areas.
    private var pending: (pid: pid_t, scrolls: [NavReducer.Scroll], scan: Task<Void, Never>)?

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
        let enters = NavReducer.enters(event)
        let isShortcut = event.mods.contains(.command)
        if reducer.isNavigating, hasClicked, isMenuUp { return false }
        if endsForTyping() { return false }
        // The focus may be on its way to a text field, so a letter is dropped: neither a command nor typed in the wrong place.
        if let shortcut, shortcut.at.duration(to: now) < Self.focusSettles, !isShortcut, event.characters != "\u{1b}" {
            if !event.isRepeat { NSSound.beep() }
            return true
        }
        var next = reducer
        guard let effects = next.key(event.characters, mods: event.mods, isRepeat: event.isRepeat, enters: enters),
              reducer.isActive || (enters ? isOnInFrontApp : takesBareKeys()) else {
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
                overlay.show(zip(names, shown.scan.scrollAreas).map { OverlayLabel(text: $0, target: $1.label) }, isPartial: isPartial)
            case .choose(let index): choose(index)
            case .narrow(let typed): overlay.narrow(to: typed)
            case .hide:
                stopScanning()
                var chosen: CGRect?
                if case .click(let target, _)? = effects.last { chosen = target.frame }
                if case .choose(let index)? = effects.last { chosen = shown?.scan.scrollAreas[index].label }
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
            MainActor.assumeIsolated { event.type == .scrollWheel ? self?.end("wheel") : self?.leave("mouse") }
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
        if panes {
            pending?.scan.cancel()
            pending = nil
            clearChoice()
        }
        scanning = Task { [weak self, scanner] in
            for (index, budget) in Self.budgets.enumerated() {
                let scan = await scanner.scan(pid: pid, budget: budget)
                guard !Task.isCancelled, let self else { return }
                let scansAgain = scan?.isCutShort == true && index + 1 < Self.budgets.count
                if panes {
                    // A first Chromium scan can list just the page and still report completion.
                    if scansAgain && scan?.scrollAreas.isEmpty == true || index == 0 && scan?.scrollAreas.count == 1 { continue }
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
        let count = panes ? scan?.scrollAreas.count ?? 0 : targets.count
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

    private func clearChoice() {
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
        let area = shown.scan.scrollAreas[index]
        guard let pane = shown.scan.node(area.id) else { return }
        choice = (window, pane)
        monitorMouse()
        overlay.flash(area.extent, standalone: shown.scan.scrollAreas.count == 1)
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
            pending?.scrolls.append(scroll)
            return
        }
        if let areas, areas.pid == pid, areas.usedAt.duration(to: .now) < Self.areasLast, choice != nil || areas.scan.isUndisturbed() {
            if route(scroll, refreshing: false) { return }
        }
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
            for scroll in scrolls {
                _ = self.route(scroll, refreshing: true)
            }
        })
    }

    private func keepAreas(of scan: Scan<ElementHandle>?, of pid: pid_t) {
        areas = scan.flatMap { $0.lacksAreas && !$0.scrollAreas.isEmpty ? nil : (pid, $0, .now) }
    }

    // Only a failed check of cached geometry needs another scan.
    private func route(_ scroll: NavReducer.Scroll, refreshing: Bool) -> Bool {
        guard let areas else { NSSound.beep(); return true }
        self.areas?.usedAt = .now
        var chosen: ScrollArea?, covers: [CGRect] = []
        if let choice {
            let reader = AXReader(deadline: .now + .milliseconds(8), messagingTimeout: 0.005)
            if areas.scan.root == choice.window, let area = areas.scan.scrollAreas.first(where: { areas.scan.node($0.id) == choice.pane }) {
                guard let children = area.covers(in: areas.pid, pane: choice.pane.element, reader: reader) else {
                    if refreshing { NSSound.beep() }
                    return refreshing
                }
                chosen = area
                covers = children
            } else {
                guard refreshing else { return false }
                // A live pane can disappear from the list when its children fill it.
                let role = reader.attributes([kAXRoleAttribute], of: choice.pane.element)
                guard areas.scan.root != choice.window || (areas.scan.stats.stop == .complete && !areas.scan.stats.lacksPage
                        && role.error(0) == .invalidUIElement) else { NSSound.beep(); return true }
                clearChoice()
            }
        }
        let pointer = chosen == nil ? CGEvent(source: nil)?.location : nil
        let spot = ScrollSpot(among: areas.scan.scrollAreas, pointer: pointer, chosen: chosen, avoiding: covers) { area, point in
            Pointer.windowOwner(at: point, among: areas.scan.windows(of: area.id)) == areas.pid
        }
        if let spot { post(scroll, at: spot) } else { NSSound.beep() }
        return true
    }

    private func post(_ scroll: NavReducer.Scroll, at spot: ScrollSpot) {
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

private extension ScrollArea {
    func covers(in pid: pid_t, pane: AXUIElement, reader: AXReader) -> [CGRect]? {
        let attrs = reader.attributes(["AXPosition", "AXSize", "AXRole", "AXChildren"], of: pane)
        guard attrs.frame(position: 0, size: 1) == frame else { return nil }
        // Chromium can return the last hit, and a moving frame can cross a hit point in Safari between repeats.
        let page = attrs.string(2) == "AXWebArea" ? pane : attrs.elements(3)?.first
        if let page, reader.attributes([kAXRoleAttribute], of: page).string(0) == "AXWebArea" {
            let query = ["AXSearchKey": ["AXFrameSearchKey"], "AXVisibleOnly": true,
                         "AXDirection": "AXDirectionNext", "AXResultsLimit": -1] as CFDictionary
            guard let frames = reader.answer("AXUIElementsForSearchPredicate", to: query, of: page) as? [AXUIElement] else { return nil }
            var covers: [CGRect] = []
            for child in frames where !CFEqual(child, page) {
                // WebKit reports the whole document, with the viewport one level up.
                let row = reader.attributes(["AXPosition", "AXSize", "AXParent", AX.chromiumNodeIDAttribute], of: child)
                if row.string(3) != nil, let rect = row.frame(position: 0, size: 1) {
                    covers.append(rect)
                } else {
                    guard let parent = row.element(2),
                          let rect = reader.attributes(["AXPosition", "AXSize"], of: parent).frame(position: 0, size: 1) else { return nil }
                    covers.append(rect)
                }
            }
            return covers
        }

        let app = AXUIElementCreateApplication(pid)
        var covers: [CGRect] = []
        while let target = point(avoiding: covers), !reader.pastDeadline {
            var hit = reader.element(at: target, of: app)
            while let node = hit {
                if CFEqual(node, pane) { return covers }
                let row = reader.attributes(["AXRole", "AXParent", "AXPosition", "AXSize"], of: node)
                if row.string(0) == "AXScrollArea", let rect = row.frame(position: 2, size: 3), rect.contains(target) {
                    covers.append(rect)
                    break
                }
                hit = row.element(1)
            }
            if hit == nil { return nil }
        }
        return reader.pastDeadline ? nil : covers
    }
}
