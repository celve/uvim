import Foundation

/// One update in a Sparkle feed: the build Sparkle orders updates by, and its channel, nil for the one every install reads.
struct AppcastItem {
    let element: XMLElement
    let build: Int
    let channel: String?
}

struct AppcastError: Error, CustomStringConvertible {
    let description: String
}

func readAppcast(_ url: URL) throws -> XMLDocument {
    try XMLDocument(contentsOf: url, options: [.nodePreserveCDATA])
}

func appcastItems(_ document: XMLDocument) throws -> [AppcastItem] {
    try document.nodes(forXPath: "/rss/channel/item").map { node in
        let item = node as! XMLElement
        func text(_ name: String) -> String? {
            item.elements(forName: name).first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Sparkle 1 put the build on the enclosure.
        let version = text("sparkle:version")
            ?? item.elements(forName: "enclosure").first?.attribute(forName: "sparkle:version")?.stringValue
        guard let version, let build = Int(version) else {
            throw AppcastError(description: "an item names no numeric sparkle:version: \(version ?? "none")")
        }
        let channel = text("sparkle:channel")
        return AppcastItem(element: item, build: build, channel: channel?.isEmpty == false ? channel : nil)
    }
}

/// The build a new item on `channel` must exceed: the stable item's, or for a channel, whose installs read both, every item's.
func floorBuild(_ items: [AppcastItem], channel: String?) -> Int? {
    items.filter { channel != nil || $0.channel == nil }.map(\.build).max()
}

/// The feed once `new` is published: the newest item of each channel, with `new` replacing its channel's,
/// less any channel item the stable one outnumbers, which no install would take.
func mergedItems(live: [AppcastItem], new: AppcastItem) throws -> [AppcastItem] {
    var newest: [String?: AppcastItem] = [new.channel: new]
    for item in live where item.channel != new.channel {
        if (newest[item.channel]?.build ?? .min) < item.build { newest[item.channel] = item }
    }
    let stable = newest[nil]?.build ?? .min
    let kept = newest.values.filter { $0.channel == nil || $0.build > stable }
    guard kept.contains(where: { $0.element === new.element }) else {
        throw AppcastError(description: "build \(new.build) does not exceed the stable item's \(stable): no install would take it")
    }
    return kept.sorted { $0.build > $1.build }
}

/// `new`, a feed of one item, with its items replaced by what `mergedItems` keeps of it and `live`.
func merge(new: XMLDocument, live: XMLDocument) throws -> XMLDocument {
    let added = try appcastItems(new)
    guard added.count == 1, let channel = added[0].element.parent as? XMLElement else {
        throw AppcastError(description: "the new appcast holds \(added.count) items, not one")
    }
    let kept = try mergedItems(live: appcastItems(live), new: added[0])
    let index = added[0].element.index
    added[0].element.detach()
    for (offset, item) in kept.enumerated() {
        let element = item.element === added[0].element ? item.element : item.element.copy() as! XMLElement
        element.detach()
        channel.insertChild(element, at: index + offset)
    }
    return new
}
