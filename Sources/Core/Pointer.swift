import AppKit

/// Clicks and scrolls as the user's mouse makes them, at points in global screen coordinates with a top-left origin, as AX's are.
@MainActor
public enum Pointer {
    public enum Outcome: Equatable, Sendable {
        /// The mouse events are queued to post at once; what they hit is the app's to say.
        case clicked
        /// Something covers the element, or no screen shows it, and it took the accessibility action instead.
        case pressed
        /// As `pressed`, but nothing was done, since the element did not confirm in time an action that does what this click would.
        case covered
        /// As `pressed`, but the action failed; after `.cannotComplete` it may still have landed.
        case failed(AXError)
    }

    /// The annotated session stage, where `Synth` posts keys, delivers no mouse event, and at the HID stage the pointer moves only later.
    private nonisolated static let tapLocation: CGEventTapLocation = .cgSessionEventTap

    /// Clicks `element` at `point`, nil where nothing shows of it, and puts the pointer back. `pid` is the scanned app, whose window may show another process's controls.
    /// `windows` are the numbers its window may have, nil when they are not known: any other at the point covers it.
    public static func click(_ click: PointerClick = .left, at point: CGPoint?, on element: AXUIElement, in pid: pid_t, windows: [Int]? = nil) -> Outcome {
        let top = point.flatMap { windowOwner(at: $0, among: windows) }
        switch (click.route(top: top, owners: [pid, AX.ownerPID(of: element) ?? pid], isShown: point != nil), point) {
        case (.mouse, let point?):
            post(click, at: point)
            return .clicked
        case (.action(let action), _):
            // Chrome answers success to an action it does not list, as a page's press is until its full tree is on, and does nothing.
            let reader = AXReader(deadline: .now + .milliseconds(50), messagingTimeout: 0.05)
            guard reader.actions(of: element).contains(action) else { return .covered }
            let error = AX.perform(action, on: element)
            return error == .success ? .pressed : .failed(error)
        case (.none, _), (.mouse, nil):
            return .covered
        }
    }

    /// One gesture at a time, off the main thread: each begins only once the last has put the pointer back.
    private nonisolated static let queue = DispatchQueue(label: "\(Log.subsystem).pointer", qos: .userInteractive)

    /// Posts `events` and puts the pointer back once the window server has worked through them, as each moves it to its own place.
    private nonisolated static func post(_ events: @escaping @Sendable (CGEventSource?) -> [CGEvent]) {
        queue.async {
            let source = CGEventSource(stateID: .combinedSessionState)
            // The default holds the user's own mouse still for a quarter of a second.
            source?.localEventsSuppressionInterval = 0
            let events = events(source)
            guard let last = events.last, let home = CGEvent(source: nil)?.location else { return }
            // Told apart from the events before it, the pointer's place says when the last one has been worked through.
            last.location.x += 0.25
            let end = last.location
            for event in events {
                SynthTag.tag(event)
                event.post(tap: tapLocation)
            }
            let deadline = ContinuousClock.now + .milliseconds(100)
            // The window server keeps coordinates as `Float`, so a fraction does not come back as it was sent.
            while let now = CGEvent(source: nil)?.location, max(abs(now.x - end.x), abs(now.y - end.y)) > 0.1, ContinuousClock.now < deadline { usleep(500) }
            // A warp posts no event, so what a click opened or lit up does not see the pointer leave.
            CGWarpMouseCursorPosition(home)
            // Ends the quarter second a warp holds the user's own mouse still.
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    private static func post(_ click: PointerClick, at point: CGPoint) {
        post { source in
            click.presses.compactMap { press in
                let event = CGEvent(mouseEventSource: source, mouseType: press.type, mouseCursorPosition: point,
                                    mouseButton: click.button == .left ? .left : .right)
                event?.flags = click.flags
                event?.setIntegerValueField(.mouseEventClickState, value: press.clickState)
                return event
            }
        }
    }

    /// Nil off the screens, and where a window that is not one of `windows` is in front. Windows that ignore the mouse, as an overlay's do, are looked through.
    public static func windowOwner(at point: CGPoint, among windows: [Int]? = nil) -> pid_t? {
        let flipped = NSPoint(x: point.x, y: CGDisplayBounds(CGMainDisplayID()).height - point.y)
        let number = NSWindow.windowNumber(at: flipped, belowWindowWithWindowNumber: 0)
        guard number > 0, windows?.contains(number) != false else { return nil }
        var id = UnsafeRawPointer(bitPattern: number)
        guard let ids = CFArrayCreate(nil, &id, 1, nil),
              let list = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]] else { return nil }
        return list.first?[kCGWindowOwnerPID as String] as? pid_t
    }

    public enum ScrollUnit: Sendable { case line, pixel }

    /// A step of a trackpad's gesture: all of it goes to what it began on, wherever that has moved since.
    public enum ScrollPhase: Int64, Sendable { case began = 1, changed = 2, ended = 4 }

    /// Scrolls whatever is at `point` and puts the pointer back: `down` and `right` show what is further that way, whatever natural scrolling is set to.
    public static func scroll(at point: CGPoint, down: Int = 0, right: Int = 0, by unit: ScrollUnit, as phase: ScrollPhase? = nil) {
        // After its end, AppKit and Chromium wait for a gesture to coast and misread what comes instead, so a coast (1) that is over (3) follows.
        let coasts: [Int64] = phase == .ended ? [0, 1, 3] : [0]
        post { source in
            coasts.compactMap { coast in
                let event = CGEvent(scrollWheelEvent2Source: source, units: unit == .line ? .line : .pixel, wheelCount: 2,
                                    wheel1: Int32(clamping: -down), wheel2: Int32(clamping: -right), wheel3: 0)
                event?.location = point
                event?.flags = []
                guard let phase else { return event }
                event?.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                event?.setIntegerValueField(.scrollWheelEventScrollPhase, value: coast == 0 ? phase.rawValue : 0)
                event?.setIntegerValueField(.scrollWheelEventMomentumPhase, value: coast)
                return event
            }
        }
    }

    public enum Edge: Sendable { case top, bottom }

    /// Scrolls whatever is at `point` all the way up or down, in one step: past the longest page, and in pixels, since Chromium cuts lines to a page.
    public static func scroll(at point: CGPoint, to edge: Edge) {
        scroll(at: point, down: edge == .top ? -100_000_000 : 100_000_000, by: .pixel)
    }
}
