import Foundation

func feed(_ items: [(build: Int, channel: String?)]) -> XMLDocument {
    let body = items.map { item in
        """
        <item><title>\(item.build)</title>\(item.channel.map { "<sparkle:channel>\($0)</sparkle:channel>" } ?? "")\
        <sparkle:version>\(item.build)</sparkle:version><description><![CDATA[notes & **\(item.build)**]]></description>\
        <enclosure url="https://example.com/\(item.build).zip" sparkle:edSignature="sig\(item.build)"/></item>
        """
    }.joined()
    return try! XMLDocument(xmlString: """
        <?xml version="1.0" standalone="yes"?>
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
        <channel><title>uvim</title>\(body)</channel></rss>
        """, options: [.nodePreserveCDATA])
}

func shape(_ document: XMLDocument) -> [String] {
    try! appcastItems(document).map { "\($0.build)\($0.channel.map { " \($0)" } ?? "")" }
}

func merged(_ new: (Int, String?), into live: [(build: Int, channel: String?)]) -> [String]? {
    (try? merge(new: feed([new]), live: feed(live))).map(shape)
}

let live = feed([(131, nil)])
precondition(floorBuild(try! appcastItems(live), channel: nil) == 131)
precondition(floorBuild(try! appcastItems(feed([(140, "beta"), (131, nil)])), channel: nil) == 131, "a stable outnumbers the stable alone")
precondition(floorBuild(try! appcastItems(feed([(140, "beta"), (131, nil)])), channel: "beta") == 140, "a beta outnumbers every item")
precondition(floorBuild(try! appcastItems(feed([])), channel: "beta") == nil)

precondition(merged((140, "beta"), into: [(131, nil)]) == ["140 beta", "131"], "a beta joins the stable")
precondition(merged((145, "beta"), into: [(140, "beta"), (131, nil)]) == ["145 beta", "131"], "a beta replaces the last")
precondition(merged((150, nil), into: [(140, "beta"), (131, nil)]) == ["150"], "a stable drops the beta it outnumbers")
precondition(merged((140, nil), into: [(145, "beta"), (131, nil)]) == ["145 beta", "140"], "a stable keeps a newer beta")
precondition(merged((150, nil), into: [(131, nil), (120, nil)]) == ["150"], "one stable item")
precondition(merged((130, "beta"), into: [(131, nil)]) == nil, "a beta no install would take is refused")
precondition(merged((131, "beta"), into: [(131, nil)]) == nil)

let sparkle1 = try! XMLDocument(xmlString: """
    <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>\
    <item><enclosure sparkle:version="99" url="x"/></item></channel></rss>
    """)
precondition(try! appcastItems(sparkle1).map(\.build) == [99], "a Sparkle 1 enclosure names the build")
let unnumbered = try! XMLDocument(xmlString: "<rss><channel><item><title>x</title></item></channel></rss>")
precondition((try? appcastItems(unnumbered)) == nil, "an item without a build is refused")
precondition((try? merge(new: feed([(150, nil), (151, nil)]), live: live)) == nil, "the new feed holds one item")

let out = try! merge(new: feed([(140, "beta")]), live: live)
let kept = try! appcastItems(out)
precondition(kept[1].element.xmlString(options: [.nodePreserveCDATA, .nodeCompactEmptyElement])
    == (try! appcastItems(live))[0].element.xmlString(options: [.nodePreserveCDATA, .nodeCompactEmptyElement]),
    "a live item is copied whole, signature and notes")
precondition(kept[0].element.elements(forName: "description").first?.stringValue == "notes & **140**")
precondition(out.xmlString(options: [.nodePreserveCDATA]).contains("<![CDATA[notes & **131**]]>"))

print("Appcast tests passed")
