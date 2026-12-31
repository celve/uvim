import Foundation

func replayCorpus() throws {
    let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Corpus")
    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    for url in files.sorted(by: { $0.path < $1.path }) where url.pathExtension == "json" && url.lastPathComponent != "expected.json" {
        let tree = try Fixture(json: Data(contentsOf: url))
        let now = ContinuousClock.now
        let scan = TreeWalk.scan(from: tree.root, source: tree.source, screens: tree.screens, occluders: tree.occluders,
                                 deadline: now + .seconds(1), now: { now })
        precondition(scan.stats.stop == .complete && !scan.stats.lacksPage, url.lastPathComponent)
        print("window", url.deletingPathExtension().lastPathComponent)
        for target in scan.clickables {
            print(target.hitPoint.x - scan.window.minX, target.hitPoint.y - scan.window.minY)
        }
    }
}
