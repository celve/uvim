import ApplicationServices
import Core
import os

/// An app's element, equal to any other handle of the same element.
public struct ElementHandle: Hashable, @unchecked Sendable {
    public let element: AXUIElement
}

/// One scan's reads of live elements, with what they cost; for the scan's own thread only.
final class LiveSource {
    private static let attributes = [
        kAXRoleAttribute,      // 0
        kAXSubroleAttribute,   // 1
        kAXTitleAttribute,     // 2
        kAXPositionAttribute,  // 3
        kAXSizeAttribute,      // 4
        kAXEnabledAttribute,   // 5
        kAXChildrenAttribute,  // 6
        AX.chromiumNodeIDAttribute,  // 7
    ]

    /// Chromium ignores a key it does not know, and finds everything when it knows none; a control is also anything that takes focus.
    /// No key finds a combo box, progress bar or meter that takes no focus, or a row or cell outside a table.
    private static let pageSearch = [
        "AXSearchKey": ["Link", "Control", "TextField", "Frame", "Graphic", "Heading", "Table", "RadioGroup"].map { "AX\($0)SearchKey" },
        "AXVisibleOnly": true, "AXDirection": "AXDirectionNext", "AXResultsLimit": -1,
    ] as CFDictionary

    /// Lists alone, and only when the user picks a pane, so that what `f` labels stays as it is.
    private static let listSearch = [
        "AXSearchKey": ["AXListSearchKey"], "AXVisibleOnly": true, "AXDirection": "AXDirectionNext", "AXResultsLimit": -1,
    ] as CFDictionary

    /// More children than this are worth a call to learn which show.
    private static let longList = 64

    /// Processes that took the request for their full tree, or have none to give.
    private static let asked = OSAllocatedUnfairLock(initialState: Set<pid_t>())

    let reader: AXReader
    private(set) var calls = 0
    private(set) var readTime = Duration.zero
    private(set) var extraTime = Duration.zero

    init(reader: AXReader) { self.reader = reader }

    var nodes: NodeSource<ElementHandle> {
        var source = NodeSource<ElementHandle>(
            read: { [self] node in
                timed(\.readTime) {
                    let batch = batch(Self.attributes, of: node.element)
                    return Reading(
                        role: batch.string(0), subrole: batch.string(1), title: batch.string(2), frame: batch.frame(position: 3, size: 4),
                        enabled: batch.bool(5), isChromium: batch.string(7) != nil,
                        children: visible(batch.elements(6) ?? [], of: node.element).map(ElementHandle.init)
                    )
                }
            },
            actions: { [self] node in call(\.extraTime) { reader.actions(of: node.element) } ?? [] },
            isFocusable: { [self] node in call(\.extraTime) { reader.isSettable(kAXFocusedAttribute, of: node.element) } ?? false }
        ).searchingPages(
            { [self] page in (search("AXUIElementsForSearchPredicate", of: page) as? [AXUIElement])?.map(ElementHandle.init) },
            count: { [self] result in search("AXUIElementCountForSearchPredicate", of: result) as? Int }
        )
        source.parent = { [self] node in timed(\.readTime) { batch([kAXParentAttribute], of: node.element).element(0) }.map(ElementHandle.init) }
        source.lists = { [self] page in
            (search("AXUIElementsForSearchPredicate", Self.listSearch, of: page) as? [AXUIElement] ?? []).map(ElementHandle.init)
        }
        return source
    }

    private func search(_ attribute: String, _ query: CFDictionary = LiveSource.pageSearch, of node: ElementHandle) -> AnyObject? {
        call(\.readTime) { reader.answer(attribute, to: query, of: node.element) }
    }

    /// Asks an Electron app to say which elements of its pages react to a click; no other app has the attribute.
    /// Once per process, since Electron waits 2 s from the last time it is asked.
    func askForFullTree(of pid: pid_t) {
        guard !reader.pastDeadline, Self.asked.withLock({ $0.insert(pid).inserted }) else { return }
        calls += 1
        let error = reader.turnOn("AXManualAccessibility", of: AXUIElementCreateApplication(pid))
        if error != .success, error != .attributeUnsupported { Self.asked.withLock { _ = $0.remove(pid) } }
    }

    /// The app's focused window, or nil for none or no answer; one with a sheet open names the sheet, whose window is above it in the tree.
    func focusedWindow(of pid: pid_t) -> (element: AXUIElement, frame: CGRect?)? {
        // Being asked for the application's role is what makes Chromium build its pages' trees.
        guard var element = batch([kAXFocusedWindowAttribute, kAXRoleAttribute], of: AXUIElementCreateApplication(pid)).element(0) else {
            return nil
        }
        for _ in 0..<ScanLimits().depth {
            let batch = batch([kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXParentAttribute], of: element)
            guard batch.string(0) != kAXWindowRole, batch.string(0) != kAXApplicationRole, let parent = batch.element(3) else {
                return (element, batch.frame(position: 1, size: 2))
            }
            element = parent
        }
        return nil
    }

    /// The window at `point`, if the app says that it is `window`; nil too once the scan is out of time.
    func number(of window: AXUIElement?, at point: CGPoint, in pid: pid_t) -> Int? {
        guard let window, let hit = call(\.readTime, { reader.element(at: point, of: AXUIElementCreateApplication(pid)) }),
              CFEqual(self.window(of: hit) ?? hit, window) else { return nil }
        return ScreenWindows.number(at: point, behind: 0)
    }

    func window(of element: AXUIElement) -> AXUIElement? { timed(\.readTime) { batch([kAXWindowAttribute], of: element).element(0) } }

    /// A long table's or list's children without those scrolled away, which would each cost a read to find out.
    private func visible(_ children: [AXUIElement], of element: AXUIElement) -> [AXUIElement] {
        guard children.count > Self.longList else { return children }
        let lists = batch([kAXRowsAttribute, kAXVisibleRowsAttribute, kAXVisibleChildrenAttribute], of: element)
        if let rows = lists.elements(0), let shown = lists.elements(1), !shown.isEmpty {
            let hidden = Set(rows).subtracting(shown)
            return children.filter { !hidden.contains($0) }
        }
        return lists.elements(2).flatMap { $0.isEmpty ? nil : $0 } ?? children
    }

    private func batch(_ names: [String], of element: AXUIElement) -> AX.AttributeBatch {
        let batch = reader.attributes(names, of: element)
        calls += batch.calls
        return batch
    }

    /// Nil once the scan is out of time, when no call is made.
    private func call<T>(_ total: ReferenceWritableKeyPath<LiveSource, Duration>, _ make: () -> T?) -> T? {
        guard !reader.pastDeadline else { return nil }
        calls += 1
        return timed(total, make)
    }

    private func timed<T>(_ total: ReferenceWritableKeyPath<LiveSource, Duration>, _ body: () -> T) -> T {
        let start = ContinuousClock.now
        defer { self[keyPath: total] += start.duration(to: .now) }
        return body()
    }
}
