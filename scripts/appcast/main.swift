import Foundation

// sparkle-release.sh's reader and writer of Sparkle feeds.
let usage = """
    usage: appcast floor FEED [CHANNEL]   the build a new item on CHANNEL must exceed, or nothing for an empty feed
           appcast merge NEW LIVE         NEW's one item joined to LIVE's items, on stdout
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("appcast: \(message)\n".utf8))
    exit(1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch (arguments.first, arguments.count) {
    case ("floor", 2), ("floor", 3):
        let items = try appcastItems(readAppcast(URL(fileURLWithPath: arguments[1])))
        if let floor = floorBuild(items, channel: arguments.count == 3 ? arguments[2] : nil) { print(floor) }
    case ("merge", 3):
        let new = try readAppcast(URL(fileURLWithPath: arguments[1]))
        let live = try readAppcast(URL(fileURLWithPath: arguments[2]))
        FileHandle.standardOutput.write(try merge(new: new, live: live).xmlData(options: [.nodePrettyPrint, .nodeCompactEmptyElement]) + Data("\n".utf8))
    default:
        fail(usage)
    }
} catch {
    fail("\(error)")
}
