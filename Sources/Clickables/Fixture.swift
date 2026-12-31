import CoreGraphics
import Foundation

/// One recorded or hand-made window as JSON; a rectangle is `[[x, y], [width, height]]`.
public struct Fixture: Codable {
    /// An element's attributes, keyed by a name its parent lists; anything left out was not reported.
    public struct Element: Codable {
        public var role: String?
        public var subrole: String?
        /// The recorder omits titles from all apps.
        public var title: String?
        public var frame: CGRect?
        public var enabled: Bool?
        public var focusable: Bool?
        public var actions: [String]?
        public var children: [String]?
        /// Whether it carries AXDOMIdentifier, as web nodes do; the walk itself goes by AXWebArea.
        public var isWebNode: Bool?
        /// Whether it carries ChromeAXNodeId.
        public var isChromium: Bool?
    }

    public struct Window: Codable {
        public var frame: CGRect
        /// Set on the window the elements belong to.
        public var isTarget: Bool?
        /// Set on the app's other windows.
        public var isSameApp: Bool?
        /// The part it draws, when that is not all of its frame.
        public var drawn: CGRect?
        /// Known opaque regions when there are zero or several.
        public var pieces: [CGRect]?
    }

    public var screens: [CGRect]
    /// Front to back.
    public var windows: [Window]
    public var root: String
    public var elements: [String: Element]
}

extension Fixture {
    public init(json: Data) throws {
        self = try JSONDecoder().decode(Fixture.self, from: json)
    }

    public var occluders: [Occluder] {
        windows.prefix { $0.isTarget != true }.enumerated().map {
            Occluder(number: $0 + 1, window: $1.frame, drawn: $1.pieces ?? [$1.drawn ?? $1.frame], unknown: [], isSameApp: $1.isSameApp == true)
        }
    }

    public var source: NodeSource<String> {
        let parents = Dictionary(elements.flatMap { name, element in (element.children ?? []).map { ($0, name) } }) { first, _ in first }
        var source = NodeSource<String>(
            read: { name in
                let element = elements[name]
                return Reading(
                    role: element?.role, subrole: element?.subrole, title: element?.title, frame: element?.frame,
                    enabled: element?.enabled, isChromium: element?.isChromium == true, children: element?.children ?? []
                )
            },
            actions: { elements[$0]?.actions ?? [] },
            isFocusable: { elements[$0]?.focusable ?? false }
        )
        source.parent = { parents[$0] }
        return source
    }
}
