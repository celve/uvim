import Foundation

// Temporary directories and private defaults suites, never the user's.

let root = FileManager.default.temporaryDirectory.appending(path: "uvim-beliefs-test-\(getpid())")
var suites: [String] = []

func fresh() -> Beliefs {
    let suite = "io.github.celve.uvim.test.beliefs.\(getpid()).\(suites.count)"
    suites.append(suite)
    return Beliefs(url: root.appending(path: "\(suites.count)/uvim/beliefs.json"), defaults: UserDefaults(suiteName: suite)!)
}

func text(_ file: Beliefs) -> String {
    (try? String(contentsOf: file.url, encoding: .utf8)) ?? ""
}

func write(_ text: String, to file: Beliefs) {
    try! FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! text.write(to: file.url, atomically: true, encoding: .utf8)
}

let surface = Surface(bundleID: "com.example.app", role: "AXTextArea")
let rung = surface.roleRung!
let versions = Versions(app: "1.2")

func resolved(_ contents: Beliefs.Contents, chromium: Bool = false, at field: Surface = surface, app: String = "1.2") -> ResolvedBeliefs {
    contents.store.resolve(rungs: field.rungs, rung: field.roleRung, versions: Versions(app: app), start: chromium ? .textContent : .value,
                           children: true, userPinsOffsets: false)
}

func entry(
    _ contents: Beliefs.Contents, _ capability: Capability, chromium: Bool = false, at field: Surface = surface, app: String = "1.2"
) -> CapabilityReport.Entry? {
    let config = CapabilityConfig.resolveAll(field, capabilities: [capability.rawValue], overrides: contents.overrides)
    let choice = config[capability.rawValue]!.override.map { $0 == .on ? ConfigChoice.Override.on : .off }
    let probed = CapabilityProfile(available: Set(Capability.allCases))
    return CapabilityResolver.resolve(probed: probed, config: [capability: ConfigChoice(override: choice)],
                                      beliefs: resolved(contents, chromium: chromium, at: field, app: app)).report.entries[capability]
}

func belief(_ question: String, _ answer: String, version: String = "1.2", stamped: Bool = true, _ more: String = "") -> String {
    let model = stamped && answer == "broken" ? #", "fieldModel": \#(BeliefStore.fieldModel)"# : ""
    return #"{"rung": "\#(rung)", "question": "\#(question)", "answer": "\#(answer)", "appVersion": "\#(version)", "provenance": {}\#(model)\#(more)},"#
}

func file(_ beliefs: String..., overrides: String = "") -> String {
    "{\n  \"schema\": 3,\n  \"overrides\": {\(overrides)},\n  \"beliefs\": [\n    "
        + beliefs.joined(separator: "\n    ") + "\n  ]\n}\n"
}

let blank = fresh()
precondition(try! blank.load() == Beliefs.Contents() && (try! blank.read()) == Beliefs.Contents(), "a file to open from the first load")
try! FileManager.default.removeItem(at: blank.url)
precondition(try! blank.load() == Beliefs.Contents() && FileManager.default.fileExists(atPath: blank.url.path))

let edited = fresh()
let handWritten = file(belief("insertText", "broken"))
write(handWritten, to: edited)
let hand = try! edited.load()
precondition(resolved(hand).broken == [.insertText] && entry(hand, .insertText) == .init(status: .unavailable, source: .learned))
precondition(text(edited) == handWritten, "reading leaves the user's text alone")
precondition(resolved(hand, chromium: true).broken.isEmpty, "judged under value, so reopened where Chromium counts textContent")
write(file(belief("insertText", "broken", #", "judgedUnder": "textContent""#)), to: edited)
precondition(entry(try! edited.load(), .insertText, chromium: true) == .init(status: .unavailable, source: .learned))
write(file(belief("offsets", "untrusted")), to: edited)
let untrusted = try! edited.load()
precondition(entry(untrusted, .insertText) == .init(status: .available, source: .probed))
precondition(resolved(untrusted, chromium: true).readModel.answer == .untrusted
    && entry(untrusted, .readCaret, chromium: true) == .init(status: .unavailable, source: .learned))
write(file(belief("offsets", "value")), to: edited)
let valued = try! edited.load()
precondition(resolved(valued, chromium: true).readModel == ReadModel(
    answer: .value, source: .learned, learned: .value, belief: valued.store.offsetsBelief(at: rung)
), "a Chromium field set to value by hand")
write(file(belief("insertText", "broken", version: "1.1")), to: edited)
precondition(resolved(try! edited.load()).broken == [.insertText], "LIN-3686: an app update keeps an edited verdict too")
write(file(belief("insertText", "broken", version: "1.1", #", "failure": "no-effect""#)), to: edited)
let trial = resolved(try! edited.load())
precondition(trial.broken.isEmpty && trial.reopened.map(\.failure) == ["no-effect"], "one that changed nothing is tried again")
write(file(belief("insertText", "broken"), overrides: #""com.example.app": {"insertText": "on"}"#), to: edited)
precondition(entry(try! edited.load(), .insertText) == .init(status: .available, source: .probed), "an On in the file beats a belief")
write(file(overrides: #""\#(rung)": {"writeSelection": "off"}, "com.example.app|role:AXTextField": {"writeSelection": "on"}"#), to: edited)
precondition(entry(try! edited.load(), .writeSelection) == .init(status: .unavailable, source: .user))
write(file(belief("fromLaterBuild", "anything"), overrides: #""\#(rung)": {"fromLaterBuild": "off"}"#), to: edited)
precondition((try? edited.load()) != nil, "names this build does not know are kept")

/// The learning step on a refuted run of `capability`, over the file as the Controller runs it.
func learn(_ file: Beliefs, _ capability: Capability, at surface: Surface = surface, _ counts: inout Learning.Counts,
           observed: Learning.Observation = Learning.Observation(before: .value, source: .start),
           meanwhile: () -> Void = {}) -> Learning.Lesson {
    let command = Learning.Command(
        observed: observed, run: [Evidence(Question(capability), .refutes, why: .unmoved, seen: .settle(1))],
        model: ReadModel(answer: .value), rung: surface.roleRung, editor: surface.editor, versions: versions
    )
    let outcome = try! Learning.learn(from: command, counts: &counts) { change in
        try file.update { contents in
            let overrides = contents.overrides
            change(&contents.store, Beliefs.provenance(tag: "e1.c1")) {
                CapabilityConfig.resolve(surface, capability: $0.rawValue, overrides: overrides).override != nil
            }
            meanwhile()
        }
    }
    guard case .learned(let lesson, surface.roleRung!) = outcome else { preconditionFailure("\(outcome)") }
    return lesson
}

/// Until it commits or stops striking.
func relearn(_ file: Beliefs, _ capability: Capability) -> Learning.Lesson {
    var counts = Learning.Counts()
    var lesson = Learning.Lesson()
    for _ in 0..<Strikes.limit(for: capability, why: .unmoved) {
        lesson = learn(file, capability, &counts)
        if lesson.skip != .strike { break }
    }
    return lesson
}

let unstamped = file(belief("lineStartKey", "broken", stamped: false, #", "judgedUnder": "value""#), belief("insertText", "broken", stamped: false))
let older = fresh()
write(unstamped, to: older)
let unstampedContents = try! older.load()
precondition(resolved(unstampedContents).broken.isEmpty && resolved(unstampedContents).reopened.isEmpty, "unstamped verdicts are field model 0")
precondition(entry(unstampedContents, .lineStartKey) == .init(status: .available, source: .probed) && text(older) == unstamped)
write(file(belief("lineStartKey", "broken", stamped: false, #", "fieldModel": 0"#)), to: older)
precondition(resolved(try! older.load()).broken.isEmpty)
write(file(belief("lineStartKey", "broken", stamped: false, #", "fieldModel": \#(BeliefStore.fieldModel + 1)"#)), to: older)
precondition(resolved(try! older.load()).broken.isEmpty, "nor is a later build's applied after a downgrade")

let relearned = fresh()
write(unstamped, to: relearned)
precondition(relearn(relearned, .lineStartKey).committed == .lineStartKey, "a stale verdict is no reason to refuse the new one")
let restarted = Beliefs(url: relearned.url, defaults: relearned.defaults)
let afterRestart = try! restarted.load()
precondition(afterRestart.beliefs.map(\.question) == [.key(.lineStartKey)] && afterRestart.beliefs[0].fieldModel == BeliefStore.fieldModel,
             "the stale verdicts at the rung go with it")
precondition(entry(afterRestart, .lineStartKey) == .init(status: .unavailable, source: .learned), "and it stands after a restart")
precondition(relearn(restarted, .lineStartKey).skip == .alreadyCommitted)
for (choice, expected) in [("on", CapabilityReport.Entry(status: .available, source: .probed)), ("off", .init(status: .unavailable, source: .user))] {
    try! restarted.update { $0.overrides = [rung: ["lineStartKey": choice]] }
    precondition(entry(try! restarted.load(), .lineStartKey) == expected, "the user's \(choice) beats a relearned verdict")
    let overridden = fresh()
    write(file(belief("lineStartKey", "broken", stamped: false), overrides: #""\#(rung)": {"lineStartKey": "\#(choice)"}"#), to: overridden)
    precondition(entry(try! overridden.load(), .lineStartKey) == expected, "and a reopened one")
    precondition(relearn(overridden, .lineStartKey).skip == .userOverride && entry(try! overridden.load(), .lineStartKey) == expected)
}

var tally = Tally()
tally.textContent = 2
let full = Beliefs.Contents(overrides: ["com.example.app": ["nativeMotions": "on"]], beliefs: [
    Belief(rung: rung, question: .write(.writeSelection), answer: Belief.broken, judgedUnder: .textContent,
           fieldModel: BeliefStore.fieldModel, versions: Versions(app: "1.2", engine: "41.3.0"),
           provenance: Provenance(build: "1.0.0 (812)", learnedAt: "2026-09-28T07:00:00Z", tag: "e3.c7")),
    Belief(rung: rung, question: .offsets, answer: "textContent", versions: versions, tally: tally, anchor: true),
    Belief(rung: rung, question: .unknown("fromLaterBuild"), answer: "x", versions: versions),
])
let saved = fresh()
try! saved.update { $0 = full }
precondition(try! saved.load() == full)
precondition(text(saved).hasSuffix("}\n") && text(saved).contains("\"schema\" : 3"))

var tries = 0
try! saved.update {
    if tries == 0 { write(file(overrides: #""other.app": {"wordKeys": "off"}"#), to: saved) }
    tries += 1
    $0.overrides[rung] = ["insertText": "off"]
}
precondition(tries == 2 && (try! saved.load()).overrides == ["other.app": ["wordKeys": "off"], rung: ["insertText": "off"]],
             "an edit saved between uvim's read and its write is kept")
precondition((try? saved.update {
    tries += 1
    write(file(overrides: #""app\#(tries)": {"wordKeys": "off"}"#), to: saved)
    $0.overrides[rung] = ["insertText": "on"]
}) == nil && (try! saved.load()).overrides == ["app\(tries)": ["wordKeys": "off"]], "a file that keeps changing is left to its writer")

let contended = fresh()
var counts = Learning.Counts()
var applied = 0
let recounted = Evidence.offsets(.supports(.textContent), .plainIsTextContent)
let contested = learn(contended, .lineStartKey, &counts, observed: .init(
    before: .value, source: .start, evidence: recounted, after: .textContent
)) {
    if applied == 0 { write(file(overrides: #""other.app": {"wordKeys": "off"}"#), to: contended) }
    applied += 1
}
let contestedFile = try! contended.load()
precondition(applied == 2 && contested.recorded && contestedFile.overrides == ["other.app": ["wordKeys": "off"]])
precondition(contested.strikes == 1 && counts.verdicts.session.runs(.lineStartKey) == 1, "a step applied again strikes once")
precondition(counts.tally.textContent == 1 && contestedFile.store.offsetsBelief(at: rung)?.tally?.textContent == 1,
             "and tallies once")

let menu = fresh()
try! menu.update { $0 = full }
try! menu.update {
    $0.overrides = CapabilityConfig.setting(.off, at: rung, on: surface, capability: "readCaret", in: $0.overrides)
    $0.retire(.readCaret, at: rung)
}
let chosen = try! menu.load()
precondition(chosen.overrides == ["com.example.app": ["nativeMotions": "on"], rung: ["readCaret": "off"]])
precondition(chosen.beliefs == [full.beliefs[0], full.beliefs[2]], "Read caret's choice retires the offsets belief")
try! menu.update {
    $0.overrides = CapabilityConfig.setting(nil, at: nil, on: surface, capability: "readCaret", in: $0.overrides)
}
precondition(try! menu.load() == Beliefs.Contents(overrides: full.overrides, beliefs: chosen.beliefs), "Auto revives nothing")
try! menu.update { $0.overrides = CapabilityConfig.clearing(atAndBelow: "com.example.app", on: surface, in: $0.overrides) }
precondition(try! menu.load().overrides.isEmpty)

let retry = fresh()
try! retry.update { $0 = full }
precondition(entry(try! retry.load(), .writeSelection, chromium: true) == .init(status: .unavailable, source: .learned))
try! retry.update { $0.forget([full.beliefs[0]]) }
precondition(try! retry.load() == Beliefs.Contents(overrides: full.overrides, beliefs: [full.beliefs[1], full.beliefs[2]]),
             "Try Again forgets the lesson and makes no choice")
precondition(entry(try! retry.load(), .writeSelection, chromium: true) == .init(status: .available, source: .probed))

let replaced = fresh()
try! replaced.update { $0 = full }
var rejudged = full
rejudged.beliefs[0].judgedUnder = .value
var races = 0
try! replaced.update {
    if races == 0 { write(String(decoding: try! JSONEncoder().encode(rejudged), as: UTF8.self), to: replaced) }
    races += 1
    $0.forget([full.beliefs[0]])
}
precondition(races == 2 && (try! replaced.load()) == rejudged, "a belief replaced since the menu showed it stays")

for unusable in [
    "{\n  \"schema\": 3,\n  \"overrides\": {},\n  \"beliefs\": [\n    {\"rung\": x}\n  ]\n}\n",
    #"{"schema": 4, "overrides": {}, "beliefs": []}"#,
    #"{"schema": 3, "beliefs": []}"#,
    file(#"{"rung": "r", "question": "offsets", "answer": "value"},"#),
    file(belief("offsets", "value", #", "judgedUnder": "valu""#)),
    file(belief("offsets", "textContet")),
    file(belief("insertText", "works")),
    file(overrides: #""\#(rung)": {"insertText": "Off"}"#),
] {
    let broken = fresh()
    try! broken.update { $0 = full }
    write(unusable, to: broken)
    precondition((try? broken.load()) == nil && (try? broken.update { $0 = Beliefs.Contents() }) == nil)
    precondition(text(broken) == unusable, "a broken edit waits for the user")
    let fallback = broken.current()
    precondition(fallback.contents == full && fallback.problem != nil, "the last version that read stays in force")
    precondition(Beliefs(url: broken.url, defaults: broken.defaults).current().contents == full, "and survives a relaunch")
}
let occupied = fresh()
try! FileManager.default.createDirectory(at: occupied.url, withIntermediateDirectories: true)
precondition((try? occupied.load()) == nil && (try? occupied.update { $0 = full }) == nil)

let storeJSON = String(decoding: try! JSONEncoder().encode(full.store), as: UTF8.self)
let moved = fresh()
moved.defaults.set(storeJSON, forKey: Beliefs.beliefsKey)
moved.defaults.set(full.overrides, forKey: Beliefs.overridesKey)
precondition(try! moved.load() == full && (try! moved.read()) == full)
precondition(moved.defaults.string(forKey: Beliefs.beliefsKey) == nil && moved.defaults.object(forKey: Beliefs.overridesKey) == nil)
let stuck = fresh()
write("", to: Beliefs(url: stuck.url.deletingLastPathComponent(), defaults: stuck.defaults))
stuck.defaults.set(storeJSON, forKey: Beliefs.beliefsKey)
stuck.defaults.set(full.overrides, forKey: Beliefs.overridesKey)
precondition((try? stuck.load()) == nil, "no file and none can be written is not a usable one")
precondition(stuck.defaults.string(forKey: Beliefs.beliefsKey) == storeJSON && stuck.defaults.object(forKey: Beliefs.overridesKey) != nil)
precondition(stuck.current().contents == full && stuck.current().problem != nil)
let upgraded = fresh()
write(file(overrides: #""com.example.app": {"insertText": "on"}"#), to: upgraded)
upgraded.defaults.set(storeJSON, forKey: Beliefs.beliefsKey)
upgraded.defaults.set(full.overrides, forKey: Beliefs.overridesKey)
_ = try! upgraded.load()
precondition(upgraded.defaults.object(forKey: Beliefs.beliefsKey) == nil && upgraded.defaults.object(forKey: Beliefs.overridesKey) == nil)
try! FileManager.default.removeItem(at: upgraded.url)
precondition(try! upgraded.load() == Beliefs.Contents(), "deleting the file drops every choice, the stale defaults' too")

let legacy = fresh()
legacy.defaults.set(#"{"schema":2,"records":[{"rung":"\#(rung)","version":"1.2","capability":"writeSelection"}]}"#,
                    forKey: Beliefs.legacyKey)
let demotions = Beliefs.Contents(beliefs: BeliefStore(demotions: [(rung, "1.2", "writeSelection")]).beliefs)
precondition(try! legacy.load() == demotions && (try! legacy.read()) == demotions)
precondition(legacy.defaults.string(forKey: Beliefs.legacyKey) == nil)

let garbled = fresh()
garbled.defaults.set("{", forKey: Beliefs.beliefsKey)
precondition(try! garbled.load() == Beliefs.Contents() && garbled.defaults.string(forKey: Beliefs.beliefsKey) == nil)

let linked = fresh()
let elsewhere = root.appending(path: "dotfiles/beliefs.json")
try! FileManager.default.createDirectory(at: elsewhere.deletingLastPathComponent(), withIntermediateDirectories: true)
try! FileManager.default.createDirectory(at: linked.url.deletingLastPathComponent(), withIntermediateDirectories: true)
try! FileManager.default.createSymbolicLink(at: linked.url, withDestinationURL: elsewhere)
write(file(), to: Beliefs(url: elsewhere, defaults: linked.defaults))
try! linked.update { $0 = full }
precondition((try? FileManager.default.destinationOfSymbolicLink(atPath: linked.url.path)) == elsewhere.path)
precondition(try! Beliefs(url: elsewhere, defaults: linked.defaults).read() == full)

let quill = (
    first: Surface(bundleID: "com.example.chat", origin: "chat.example", role: "AXTextArea", editor: "quill", engine: .chromium),
    sameHost: Surface(bundleID: "com.example.browser", origin: "chat.example", role: "AXTextArea", editor: "quill", engine: .chromium),
    second: Surface(bundleID: "com.example.browser", origin: "mail.example", role: "AXTextArea", editor: "quill", engine: .chromium),
    third: Surface(bundleID: "com.example.notes", origin: "notes.example", role: "AXTextArea", editor: "quill", engine: .chromium)
)
func strike(_ file: Beliefs, at surface: Surface) -> Learning.Lesson {
    var counts = Learning.Counts()
    return learn(file, .wordKeys, at: surface, &counts)
}
func inForce(_ contents: Beliefs.Contents, at field: Surface, app: String = "9.0") -> [Belief] {
    resolved(contents, at: field, app: app).inForce
}

let schema3 = file(belief("insertText", "broken"), overrides: #""\#(rung)": {"wordKeys": "off"}, "editor:quill": {"readCaret": "off"}"#)
let old = fresh()
write(schema3, to: old)
var nowLaddered = surface
nowLaddered.editor = "quill"
nowLaddered.engine = .appkit
let oldContents = try! old.load()
precondition(text(old) == schema3 && resolved(oldContents, at: nowLaddered).broken == [.insertText],
             "a schema 3 file reads unchanged, its verdicts in force on a field with the new rungs")
precondition(CapabilityConfig.resolve(nowLaddered, capability: "readCaret", overrides: oldContents.overrides).overrideRung == "editor:quill"
    && CapabilityConfig.resolve(nowLaddered, capability: "wordKeys", overrides: oldContents.overrides).overrideRung == rung)

let editors = fresh()
precondition(strike(editors, at: quill.first).promoted == nil && strike(editors, at: quill.sameHost).promoted == nil)
precondition(strike(editors, at: quill.second).promoted == "editor:quill")
let promotedFile = try! Beliefs(url: editors.url, defaults: editors.defaults).load()
precondition(inForce(promotedFile, at: quill.third).map(\.rung) == ["editor:quill"], "the editor's verdict outlives a restart")
precondition(text(editors).contains(#""rung" : "editor:quill""#) && text(editors).contains(#""editor" : "quill""#))
precondition(entry(promotedFile, .wordKeys, at: quill.third, app: "9.0") == .init(status: .unavailable, source: .learned))
for (choice, expected) in [("on", CapabilityReport.Entry(status: .available, source: .probed)), ("off", .init(status: .unavailable, source: .user))] {
    try! editors.update { $0.overrides = ["engine:chromium": ["wordKeys": choice]] }
    precondition(entry(try! editors.load(), .wordKeys, at: quill.third, app: "9.0") == expected,
                 "a hand-written \(choice) at the widest rung beats the editor's verdict")
}
try! editors.update { $0.overrides = [:] }
try! editors.update { $0.forget(inForce($0, at: quill.third)) }
let tried = try! editors.load()
precondition(inForce(tried, at: quill.third).isEmpty && inForce(tried, at: quill.first, app: "1.2").count == 1,
             "Try Again in a third app forgets the editor's verdict and leaves each site's")
precondition(strike(editors, at: quill.third).promoted == "editor:quill", "and a site striking again restores it")
try! editors.update { contents in
    for rung in [quill.third.roleRung!, quill.third.editorRung!] { contents.retire(.wordKeys, at: rung) }
}
precondition(inForce(try! editors.load(), at: quill.third).isEmpty, "a menu choice retires the editor's verdict behind the row")

try! FileManager.default.removeItem(at: root)
let preferences = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Preferences")
for suite in suites {
    UserDefaults.standard.removePersistentDomain(forName: suite)
    // The emptied domain stays a file, which cfprefsd writes back after a bare removal while it still holds the domain.
    let delete = Process()
    delete.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
    delete.arguments = ["delete", suite]
    delete.standardError = FileHandle.nullDevice
    try? delete.run()
    delete.waitUntilExit()
    try? FileManager.default.removeItem(at: preferences.appending(path: "\(suite).plist"))
}
print("Belief file tests passed")
