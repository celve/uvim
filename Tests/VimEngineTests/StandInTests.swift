import CoreGraphics

// MARK: - Stand-in fields (LIN-3459)

func testStandInFields() {
    // Google Docs' typing field in Chrome 158 on macm4: two U+200B, 625×1 at the page's top, in an about:blank frame.
    let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let docsFrame = CGRect(x: 684, y: 117, width: 625, height: 1)
    var walks = 0
    func standIn(_ role: String? = "AXTextArea", value: String? = "\u{200B}\u{200B}", frame: CGRect? = docsFrame,
                 displays: [CGRect] = [display], blank: Bool = true) -> Bool {
        StandInField.matches(role: role, value: value, frame: frame, displays: { displays }) {
            walks += 1
            return blank
        }
    }
    precondition(standIn())
    precondition(standIn(value: ""))
    precondition(standIn(value: FieldReads.probeValue(nil, noValue: true, length: 0)))
    precondition(standIn(value: "\u{2060}\u{FEFF}"))
    precondition(standIn(frame: CGRect(x: 684, y: 117, width: 0, height: 400)))
    precondition(standIn(frame: CGRect(x: 684, y: -10117, width: 625, height: 20)), "on no display")
    precondition(standIn(frame: CGRect(x: 684, y: 117, width: 625, height: 1), displays: []))
    precondition(walks == 7)

    walks = 0
    // Docs with braille support on mirrors the document in the same field, which uvim reads.
    precondition(!standIn(value: "Hello world\nSecond line"))
    precondition(!standIn(value: "\u{200B}x"))
    // An empty editor that shows itself, such as a mail composer in a blank frame.
    precondition(!standIn(value: "", frame: CGRect(x: 684, y: 300, width: 625, height: 240)))
    precondition(!standIn(frame: CGRect(x: 684, y: -10117, width: 625, height: 20), displays: []))
    precondition(!standIn("AXTextField"))
    precondition(!standIn(value: nil))
    precondition(!standIn(frame: nil))
    precondition(walks == 0, "the walk is asked only after every read agrees")
    precondition(!standIn(blank: false) && walks == 1)

    // Docs' field answers every read and claims both writes, all for itself; the probe grants none of them, and no menu On revives one.
    func docsProbe(_ value: String) -> CapabilityProfile {
        CapabilityProfile.probed(
            text: true, caret: true, length: true, selectedText: true, standIn: standIn(value: value), settable: { (true, true) }
        )
    }
    precondition(docsProbe("Hello world\nSecond line").has(.writeSelection), "braille support mirrors the document")
    let config = Dictionary(uniqueKeysWithValues: Capability.allCases.map { ($0, ConfigChoice(override: .on)) })
    let resolved = CapabilityResolver.resolve(probed: docsProbe("\u{200B}\u{200B}"), config: config, learned: [])
    for capability in [Capability.readText, .readCaret, .readLength, .writeSelection, .insertText, .lineStartKey] {
        precondition(!resolved.profile.has(capability), "\(capability)")
    }
    // The Sim's field holds the document Docs draws, which the stand-in never shows; the keys still reach it.
    var docs = Sim(text: "one two\nthree", caret: 0, profile: resolved.profile)
    docs.emulatesKeys = true
    // ⌥→ stops at the word's end, as Cocoa's does, so the space stays.
    docs.type("dw")
    precondition(docs.text == " two\nthree" && docs.pasteboard == "one", docs.text.debugDescription)
}

func testEmptyNote() {
    let value = FieldReads.probeValue(nil, noValue: true, length: 0)
    let probed = CapabilityProfile.probed(
        text: value != nil, caret: true, length: true, selectedText: true, standIn: false, settable: { (true, true) }
    )
    let config: [Capability: ConfigChoice] = [.nativeMotions: ConfigChoice(seededOff: true)]
    let profile = CapabilityResolver.resolve(probed: probed, config: config, learned: []).profile
    var note = Sim(text: "", state: VimState(field: .entry), profile: profile)
    note.emulatesKeys = true
    note.type("Teh cat sat on the mat")
    note.feed("<Esc>")
    note.type("/sat")
    note.feed("<CR>")
    let match = note.selection
    note.type("ciwsits")
    note.feed("<Esc>")
    precondition(note.bells == 0 && match == 8..<9, "bells=\(note.bells) match=\(match)")
    precondition(note.text == "Teh cat sits on the mat" && note.pasteboard == nil)
    precondition(Capability.nativeKeys.allSatisfy(profile.has))

    let off = CapabilityResolver.resolve(probed: probed, config: [.readText: ConfigChoice(override: .off)], learned: [])
    precondition(!off.profile.has(.readText) && !off.profile.has(.wholeDocument))
    precondition(FieldReads.probeValue(nil, noValue: false, length: 0) == nil)
    precondition(FieldReads.probeValue(nil, noValue: true, length: nil) == nil)
    precondition(FieldReads.probeValue(nil, noValue: true, length: 3) == nil)
    precondition(FieldReads.probeValue("cat", noValue: false, length: nil) == "cat")
}
