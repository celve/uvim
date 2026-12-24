import ApplicationServices
import Core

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
    ]

    /// More children than this are worth a call to learn which show.
    private static let longList = 64

    let reader: AXReader
    private(set) var calls = 0
    private(set) var readTime = Duration.zero
    private(set) var extraTime = Duration.zero

    init(reader: AXReader) { self.reader = reader }

    var nodes: NodeSource<ElementHandle> {
        NodeSource(
            read: { [self] node in
                timed(\.readTime) {
                    let batch = batch(Self.attributes, of: node.element)
                    return Reading(
                        role: batch.string(0), subrole: batch.string(1), title: batch.string(2), frame: batch.frame(position: 3, size: 4),
                        enabled: batch.bool(5), children: visible(batch.elements(6) ?? [], of: node.element).map(ElementHandle.init)
                    )
                }
            },
            actions: { [self] node in
                calls += 1
                return timed(\.extraTime) { reader.actions(of: node.element) }
            },
            isFocusable: { [self] node in
                calls += 1
                return timed(\.extraTime) { reader.isSettable(kAXFocusedAttribute, of: node.element) }
            }
        )
    }

    /// The app's focused window, or nil for none or no answer; one with a sheet open names the sheet, whose window is above it in the tree.
    func focusedWindow(of pid: pid_t) -> (element: AXUIElement, frame: CGRect?)? {
        guard var element = batch([kAXFocusedWindowAttribute], of: AXUIElementCreateApplication(pid)).element(0) else { return nil }
        for _ in 0..<ScanLimits().depth {
            let batch = batch([kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXParentAttribute], of: element)
            guard batch.string(0) != kAXWindowRole, batch.string(0) != kAXApplicationRole, let parent = batch.element(3) else {
                return (element, batch.frame(position: 1, size: 2))
            }
            element = parent
        }
        return nil
    }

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

    private func timed<T>(_ total: ReferenceWritableKeyPath<LiveSource, Duration>, _ body: () -> T) -> T {
        let start = ContinuousClock.now
        defer { self[keyPath: total] += start.duration(to: .now) }
        return body()
    }
}
