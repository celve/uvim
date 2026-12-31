import CoreGraphics

func testClassification() {
    let controls = FixtureScan("controls")
    let kinds: [String: Clickable.Kind] = [
        "button": .button, "link": .link, "checkbox": .checkbox, "popup": .menu, "menu button": .menu, "menu item": .menu,
        "menu bar item": .menu, "radio": .control, "tab": .tab, "disclosure": .control, "slider": .control, "stepper": .control,
        "color well": .control, "text field": .field, "text area": .field, "combo box": .field, "password": .field, "row": .row, "cell": .row,
    ]
    for (name, kind) in kinds { precondition(controls.targets[name]?.kind == kind, "a role alone makes \(name) a \(kind)") }
    precondition(
        controls.calls.actions == ["pressable image", "icon with a menu", "plain group", "plain label", "pressable label"],
        "only a role that leaves it open costs a call for actions"
    )
    controls.expect(["pressable image", "icon with a menu", "pressable label"], "another role is a target by its actions")
    controls.reject(["plain group"], "a group with no action is not a target")
    controls.reject(["plain label"], "a label's own menu does not make it a target")
    controls.reject(["outline", "roleless"], "a container is never a target, whatever it lists")
    controls.expect(["enabled button"], "an enabled button is a target")
    controls.reject(["disabled button"], "a disabled element is not a target")
    controls.expect(["small button"], "4 by 4 points is enough")
    controls.reject(["tiny button"], "under 4 points a side is too small")
    controls.reject(["frameless button"], "an element with no frame cannot be clicked")
    precondition(!controls.calls.read.contains("page button"), "a scroll bar's own buttons are not read")

    let save = controls.targets["save"]!
    precondition(save.title == "Save" && save.role == "AXButton" && save.frame == CGRect(x: 300, y: 600, width: 60, height: 30))
    precondition(controls.targets["password"]?.subrole == "AXSecureTextField", "a password field stays recognizable")
    precondition(controls.scan.window == CGRect(x: 100, y: 100, width: 800, height: 600))
    precondition(controls.scan.stats.stop == .complete && controls.scan.stats.nodes == controls.calls.read.count)
    precondition(controls.scan.stats.extraReads == controls.calls.actions.count)
    precondition(controls.scan.node(ClickableID(epoch: save.id.epoch - 1, index: 0)) == nil, "an ID from another epoch names nothing")
}

func testWebContent() {
    let page = FixtureScan("web-page")
    page.expect(["toolbar button", "link", "card", "image", "pressable row", "tree row", "frame button"], "web targets")
    precondition(page.targets["tree row"]?.kind == .row && !page.calls.actions.contains("tree row"), "a web tree's row is an item, press or not")
    page.reject(["table row", "table cell"], "a web table's row needs a press")
    page.reject(["div", "heading", "focusable div"], "every web node lists AXShowMenu, so it says nothing")
    page.reject(["pressable div"], "a web group needs focus as well as a press")
    precondition(page.calls.focusable == ["pressable div", "card"], "only a web group with a press is asked for focus")
    precondition(page.targets["pressable row"]?.kind == .row)
    precondition(page.targets["link"]!.inWebContent && !page.targets["toolbar button"]!.inWebContent)
    precondition(Set(page.scrollAreas.keys) == ["page", "frame page"], "a web area with no scroll area around it scrolls")
    page.reject(["outside its frame"], "a web area clips its content")

    let wrapped = FixtureScan("wrapped-pages")
    precondition(
        Set(wrapped.scrollAreas.keys) == ["page in an empty wrapper", "page in a frameless wrapper", "usable wrapper", "nested scroll"],
        "a page scrolls itself unless the scroll area around it is listed"
    )
    let nested = FixtureScan("nested-scrolls")
    precondition(
        Set(nested.scrollAreas.keys) == ["outer", "inner", "grouped page", "frame in the page"], "a scroll area its inner ones leave no room in goes"
    )
    nested.hit("inner", 350, 350, "an inner scroll area is hit in its middle")
    nested.hit("outer", 350, 150, "scrolling an outer area misses the one inside it")
    wrapped.expect(["first link", "second link", "third link"], "a page's targets show whatever its wrapper reports")
}

func testPageSearch() {
    func scan(_ page: FixtureScan.Page) -> FixtureScan { FixtureScan("chromium-page", page: page) }
    func expectSame(_ found: FixtureScan, as walked: FixtureScan, _ rule: String) {
        precondition(Set(found.targets.keys) == Set(walked.targets.keys), "\(rule): found \(found.targets.keys.sorted())")
        precondition(Set(found.scrollAreas.keys) == Set(walked.scrollAreas.keys), "\(rule): scroll areas")
        for (name, target) in walked.targets {
            precondition(found.targets[name]!.hitPoint == target.hitPoint && found.targets[name]!.kind == target.kind, "\(rule): \(name)")
        }
    }
    let walked = scan(.init(isSearched: false)), searched = scan(.init())
    let expected: Set = [
        "close", "back", "home", "editor", "mention", "card link", "card menu", "channel", "leave", "section", "thumbnail", "later", "frame link",
        "read-only field", "mute link", "file link", "folder link",
    ]
    precondition(Set(walked.targets.keys) == expected, "a walk of the page finds \(walked.targets.keys.sorted())")
    expectSame(searched, as: walked, "a search finds what the walk does")
    searched.hit("editor", 270, 220, "a click on an editor misses the link in its middle")
    precondition(searched.calls.searches == ["page"] && searched.scrollAreas.count == 2, "a page is searched once, its frames with it")
    let skipped: Set = ["header", "home text", "paragraph", "card body", "channel name", "far below"]
    precondition(skipped.isDisjoint(with: searched.calls.read) && skipped.isSubset(of: walked.calls.read), "a search saves the rest")

    let full = scan(.init(isBasic: false, isSearched: false)), asked = scan(.init(isBasic: false))
    full.expect(["title", "card", "photo", "file size", "folder", "choice"], "a page that lists presses says what a script makes clickable")
    expectSame(asked, as: full, "a search finds that too, and what no search finds in a table or a list box")
    scan(.init(isBasic: false, only: ["title", "mute link"])).expect(["title"], "a link that lists no press says nothing of the rest")
    for count in [nil, 0, 99] {
        for name in asked.calls.counted {
            expectSame(scan(.init(isBasic: false, count: { $0 == name ? count : $1 })), as: full, "\(count ?? -1) results in \(name)")
        }
        let wrong = scan(.init(isBasic: false, count: { _, _ in count }))
        expectSame(wrong, as: full, "\(count ?? -1) results in each")
        precondition(wrong.calls.counted.count == 2 && skipped.isSubset(of: wrong.calls.read), "a wrong count has the page walked, and its frame")
    }
    expectSame(scan(.init(isBasic: false, isAnswered: false)), as: full, "a page whose search goes unanswered is walked")

    let webKit = FixtureScan("wrapped-pages", page: .init())
    precondition(webKit.calls.searches.isEmpty && webKit.targets == FixtureScan("wrapped-pages").targets, "only Chromium's pages are searched")
}

/// A chat like Slack's: rooms, a message list drawn as nothing below the page with its rows above it, a thread, code and a frame.
func testSections() {
    let sections: Set = ["rooms", "messages box", "people", "popup", "thread box", "code", "frame table"], all = sections.union(["view", "frame"])
    let plain = FixtureScan("sections", page: .init()), chat = FixtureScan("sections", page: .init(), findsSections: true)
    precondition(Set(chat.panes.keys) == all, "each part of a page once, no row and no message: \(chat.panes.keys.sorted())")
    precondition(chat.scan.panes.map(\.isSection) == [false, false] + sections.map { _ in true }, "the pages first")
    precondition(plain.panes.isEmpty && plain.calls.searches == ["page"], "nothing is asked for a scan that wants none")
    precondition(chat.targets == plain.targets && chat.scrollAreas == plain.scrollAreas && chat.scan.clickables == plain.scan.clickables, "and the rest is the same")
    precondition(Array(chat.calls.read.prefix(plain.calls.read.count)) == plain.calls.read, "sections come after all else")
    precondition(chat.scrollAreas["view"]!.hitPoint == CGPoint(x: 600, y: 420) && chat.panes["view"]!.hitPoint == CGPoint(x: 540, y: 640), "the page is hit beside them: \(chat.scrollAreas["view"]!.hitPoint) \(chat.panes["view"]!.hitPoint)")
    let walked = FixtureScan("sections", page: .init(isSearched: false), findsSections: true)
    precondition(Set(walked.panes.keys).isSuperset(of: all.subtracting(["messages box"])), "a walk finds them too: \(walked.panes.keys.sorted())")

    let webKit = FixtureScan("webkit-sections", findsSections: true)
    precondition(Set(webKit.panes.keys) == ["view", "sidebar", "plain", "filling frame"], "a pane before the larger list in it, no row, and no section that a frame fills: \(webKit.panes.keys.sorted())")
    let lines = FixtureScan("webkit-sections", findsSections: true, keeping: "last lines").panes["last lines"]
    precondition(lines?.visible == [CGRect(x: 300, y: 40, width: 300, height: 40)], "a chosen one with no box to stand for it, while some of it shows")
    precondition(FixtureScan("webkit-sections", findsSections: true, keeping: "filled").panes["filled"] == nil, "nor one that is chosen")
    precondition(webKit.calls.searches.isEmpty && webKit.panes["plain"]!.visible == [CGRect(x: 850, y: 40, width: 300, height: 760)])

    let slack = FixtureScan("../Corpus/slack", findsSections: true).scan.panes.filter(\.isSection).map(\.frame)
    precondition(slack == [CGRect(x: 430, y: 285, width: 270, height: 659), CGRect(x: 700, y: 275, width: 856, height: 543)], "Slack's rooms and messages")

    for stop in plain.calls.count...chat.calls.count {
        let cut = FixtureScan("sections", stopAfter: stop, page: .init(), findsSections: true)
        precondition(cut.scan.stats.stop == .budget && cut.targets == plain.targets && Set(cut.panes.keys).isSubset(of: all.union(["tall message", "next message", "thread"])), "a stop loses sections only")
    }
    let cover = Occluder(number: 1, window: CGRect(x: 0, y: 0, width: 240, height: 800), drawn: [CGRect(x: 0, y: 0, width: 240, height: 800)], unknown: [], isSameApp: false)
    precondition(FixtureScan("sections", occluders: [cover], page: .init(), findsSections: true).panes["rooms"] == nil, "a covered one is not listed")

    func kept(_ name: String, hitAt point: CGPoint, only: [String]? = nil) -> ScrollArea? {
        FixtureScan("sections", page: .init(only: only), findsSections: true, keeping: name, hitAt: point).panes[name]
    }
    precondition(kept("card", hitAt: .zero)?.hitPoint == CGPoint(x: 1020, y: 530), "a chosen one that has shrunk is hit where it is, not beside it")
    precondition(kept("thread", hitAt: .zero) != nil, "and stays when a larger one has come around it")
    let inThread = CGPoint(x: 1000, y: 150)
    let away = kept("reply scrolled away", hitAt: inThread)
    precondition(away?.hitPoint == inThread && away?.visible == [CGRect(x: 840, y: 40, width: 360, height: 300)], "one scrolled out of its pane, where it was hit")
    precondition(kept("reply scrolled away", hitAt: CGPoint(x: 1000, y: 400)) == nil, "but nowhere outside that pane")
    precondition(kept("folded list", hitAt: inThread) == nil, "and not one that was folded where it stood")
    for gone in ["frame table", "reply scrolled away"] { precondition(kept(gone, hitAt: inThread, only: ["rooms box"]) == nil, "nor one of a page that is gone") }

    /// The thread box is squeezed out of view where it was hit, and `other` has grown over its place.
    func squeezed(role: String, under other: String, in box: String = "dock") -> FixtureScan {
        FixtureScan("sections", page: .init(), findsSections: true, keeping: "thread box", hitAt: CGPoint(x: 1020, y: 190)) {
            $0["thread box"]!.role = role
            $0["thread box"]!.focusable = role == "AXGroup"
            $0["thread box"]!.children = []
            $0["thread box"]!.frame = CGRect(x: 840, y: 40, width: 360, height: 1)
            for name in [other, "lines"] { $0[name]!.frame = CGRect(x: 840, y: 41, width: 360, height: 459) }
            $0["dock"]!.focusable = box != "dock"
        }
    }
    for scan in [squeezed(role: "AXGroup", under: "code"), squeezed(role: "AXList", under: "code"), squeezed(role: "AXList", under: "frame")] {
        precondition(scan.panes["thread box"] == nil && scan.scan.stats.isKeptBlocked, "no box stands for one whose place another pane has taken")
    }
    let group = FixtureScan("sections", page: .init(), findsSections: true, keeping: "thread box", hitAt: CGPoint(x: 1020, y: 190)) {
        $0["thread box"]!.children = []
        $0["thread box"]!.frame = CGRect(x: 840, y: 40, width: 360, height: 1)
    }
    precondition(group.panes["thread box"] == nil && !group.scan.stats.isKeptBlocked, "and none for anything but a list")
    let hidden = squeezed(role: "AXList", under: "code", in: "a dock that takes the focus")
    precondition(hidden.panes["code"] != nil && hidden.scan.stats.isKeptBlocked, "also where that box would be a section itself")
    let beside = FixtureScan("sections", page: .init(), findsSections: true, keeping: "reply scrolled away", hitAt: inThread)
    precondition(beside.panes["thread"] != nil && !beside.scan.stats.isKeptBlocked, "a plain list beside it is of the same pane, and keeps its label")
    let focusable = FixtureScan("sections", page: .init(), findsSections: true, keeping: "reply scrolled away", hitAt: inThread) { $0["thread"]!.focusable = true }
    precondition(focusable.panes["reply scrolled away"] == nil && focusable.scan.stats.isKeptBlocked, "one that takes the focus is a pane of its own")
}

func testMissingPage() {
    let page = FixtureScan("chromium-page").scan, building = FixtureScan("chromium-page", page: .init(isBuilding: true)).scan
    let dialog = FixtureScan("chromium-dialog").scan
    precondition(building.stats.lacksPage && building.stats.stop == .complete, "Chromium's window with no page in it lacks one")
    precondition(!page.stats.lacksPage && !FixtureScan("controls").scan.stats.lacksPage)
    precondition(!dialog.stats.lacksPage, "a dialog Chromium draws has no page to wait for")

    func wait(_ walks: [Scan<String>]) -> (scan: Scan<String>, walks: Int) {
        var left = walks[...]
        return (TreeWalk.untilPage(walk: { left.removeFirst() }, pause: { !left.isEmpty }), walks.count - left.count)
    }
    let found = wait([building, building, page, page])
    precondition(found.walks == 3 && found.scan.stats.stop == .complete && !found.scan.stats.lacksPage, "a page is waited for")
    precondition(wait([page, page]).walks == 1, "a page that is there is not")
    precondition(wait([building]).scan.stats.stop == .budget, "a window without its page is not complete")
    for limits in [ScanLimits(nodes: 3), ScanLimits(depth: 1)] {
        let capped = FixtureScan("chromium-page", limits: limits).scan, kept = wait([capped, page])
        precondition(capped.stats.lacksPage && kept.walks == 1 && kept.scan.stats.stop == capped.stats.stop, "a walk stopped by a cap is not repeated")
    }

    for stop in 1...3 {
        let cut = FixtureScan("chromium-page", stopAfter: stop, page: .init(isBuilding: true, timesOut: true)).scan, late = wait([building, cut]).scan
        precondition(cut.clickables.isEmpty && !building.clickables.isEmpty)
        precondition(late.clickables == building.clickables && late.stats.stop == .budget && late.stats.lacksPage, "a walk cut at \(stop) loses nothing")
    }
    let cutInPage = FixtureScan("chromium-page", stopAfter: 10).scan
    precondition(wait([building, cutInPage]).scan.clickables == cutInPage.clickables, "part of a page is better than none")
    precondition(wait([building, dialog]).scan.clickables == dialog.clickables, "a whole walk is newer, however little it found")
}

func testClipping() {
    let clips = FixtureScan("clips")
    clips.expect(["document"], "a document taller than its viewport is visible")
    clips.hit("document", 270, 220, "the hit point is in the viewport")
    clips.expect(["peeking"], "half visible is enough")
    clips.hit("peeking", 200, 310, "the hit point is the middle of the visible part")
    clips.reject(["sliver"], "under a quarter visible is not a target")
    clips.reject(["clipped by the outer"], "the outer scroll area clips what the inner one shows")
    clips.reject(["clipped by the inner"], "the inner scroll area clips too")
    clips.expect(["pane button"], "a pane shows its own button")
    clips.reject(["overflowing"], "a split pane clips its content")
    clips.hit("edge button", 880, 415, "the window clips")
    clips.reject(["off-screen button"], "the screen clips")
    clips.expect(["in empty group", "in frameless group"], "a container with no usable frame neither prunes nor clips")
    clips.reject(["empty button"], "an empty frame is no target")
    clips.expect(["beyond its group"], "a plain group does not clip")
    precondition(clips.calls.read.contains("above") && !clips.calls.read.contains("above button"), "a subtree scrolled away is not read")
    precondition(!clips.calls.read.contains("in off-window group"), "a subtree outside the window is not read")
    precondition(Set(clips.scrollAreas.keys) == ["scroll", "inner scroll"])
    clips.hit("inner scroll", 240, 270, "a scroll area is hit in its visible part")
    precondition(clips.scrollAreas["inner scroll"]!.visible == [CGRect(x: 140, y: 220, width: 200, height: 100)], "the outer one clips it")
    precondition(clips.scrollAreas["scroll"]!.visible == [clips.scrollAreas["scroll"]!.frame], "an area shows where those inside it do")

    let displays = FixtureScan("displays")
    displays.hit("across both", 1000, 215, "an element across two displays is whole")
    displays.reject(["below the short one"], "a point no display shows is not visible")
}

func testWindowsAbove() {
    let covered = FixtureScan("covered")
    covered.hit("clear", 170, 140, "an uncovered button is hit in the middle")
    covered.hit("left half", 325, 140, "a partly covered button is hit where it shows")
    covered.hit("middle", 135, 320, "a button covered in the middle is hit beside the cover")
    covered.reject(["covered"], "a covered button is not a target")
    covered.reject(["mostly covered"], "a sliver beside a window is not a target")
    precondition(!covered.calls.actions.contains("covered image"), "a covered element costs no call for actions")
    precondition(covered.scrollAreas["scroll"] != nil)
    covered.hit("scroll", 195, 450, "a window below covers nothing")
    FixtureScan("covered", occluders: []).expect(["covered", "mostly covered"], "only the windows above cover them")
}

/// A window covers all of the larger pane but an L of 90,000 square points; the smaller one shows its 160,000.
func testScrollSpots() {
    let areas = FixtureScan("panes").scan.scrollAreas
    precondition(areas.count == 2)
    for pointer in [nil, CGPoint(x: 300, y: 300)] {
        precondition(ScrollSpot(among: areas, pointer: pointer)?.point == CGPoint(x: 850, y: 310), "the pane that shows most scrolls, also when the pointer is on the cover")
    }
    let beside = CGPoint(x: 560, y: 300)
    precondition(ScrollSpot(among: areas, pointer: beside).map { $0.point == beside && $0.height == 500 } == true, "beside the cover its own pane does")
}

func testOverlays() {
    for occluders in [nil, [Occluder]()] {
        let overlays = FixtureScan("overlays", occluders: occluders)
        overlays.reject(["under the sheet", "beside the sheet"], "a sheet blocks the window")
        precondition(overlays.scrollAreas.isEmpty, "a sheet blocks a scroll area")
        overlays.expect(["sheet button", "first item", "second item"], "an overlay's own window does not cover its targets")
        overlays.reject(["sheet popup"], "a menu covers the sheet it opened from")
        overlays.expect(["in the popover", "past the window"], "a popover reaches outside its window")
        let page = FixtureScan("covered-wrapper", occluders: occluders)
        precondition(Set(page.scrollAreas.keys) == ["page"], "a page scrolls itself when a popover covers the scroll area around it")
    }

    func pane(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, isSameApp: Bool) -> Occluder {
        let frame = CGRect(x: x, y: y, width: width, height: height)
        return Occluder(number: 1, window: frame, drawn: [frame], unknown: [], isSameApp: isSameApp)
    }
    let popover = pane(200, 200, 240, 200, isSameApp: true), menu = pane(205, 205, 90, 90, isSameApp: true)
    let panel = pane(300, 120, 400, 300, isSameApp: false)
    let behind = FixtureScan("popover", occluders: [menu, popover, panel])
    behind.expect(["popover button", "menu item", "far button"], "a window behind a popover does not cover it")
    precondition(behind.scrollAreas["popover scroll"] != nil, "nor its scroll areas")
    behind.reject(["beside the popover"], "a window behind a popover still covers the window under both")
    func windows(_ numbers: [Int?], confirmed: Int?) -> (isTold: Bool, numbers: [[Int]?]) {
        var scan = behind.scan
        let isTold = scan.identify(numbers) { node, point in
            precondition(node == "far button" && point == behind.targets[node]!.hitPoint, "only a window without a number is asked about, at a target of its own")
            return confirmed
        }
        return (isTold, ["menu item", "popover button", "far button"].map { scan.windows(of: behind.targets[$0]!.id) })
    }
    precondition(windows([11, 12, 13, 14], confirmed: nil) == (true, [[11], [12], [14]]), "each target is in the window that drew it")
    precondition(windows([11, 12, nil, 14], confirmed: nil) == (true, [[11], [12], [14]]), "a window that drew no target needs no number")
    precondition(windows([11, 12, 13, nil], confirmed: 15) == (true, [[11], [12], [15]]), "a window without one has the one that is confirmed")
    precondition(windows([11, 12, 13, nil], confirmed: nil) == (false, [[11], [12], []]), "and none when none is")
    precondition(behind.scan.windows(of: behind.targets["far button"]!.id) == nil, "a scan without a list of windows says so")
    var scrolls = FixtureScan("panes").scan
    precondition(scrolls.clickables.isEmpty && !scrolls.identify([nil, nil]) { _, _ in nil }, "a scroll area's window is asked for too")
    let inFront = FixtureScan("popover", occluders: [panel, menu, popover])
    inFront.reject(["popover button", "beside the popover"], "a window in front of a popover covers it")
    precondition(inFront.scrollAreas["popover scroll"] == nil, "and its scroll areas")
    let between = FixtureScan("popover", occluders: [menu, pane(200, 200, 240, 200, isSameApp: false), popover])
    between.expect(["menu item"], "what covers a popover may be behind the menu it opened")
    between.reject(["popover button"], "another app's window over a popover is never taken for its own, however alike")
    let sibling = pane(180, 180, 280, 240, isSameApp: true)
    FixtureScan("popover", occluders: [menu, sibling, popover]).reject(["popover button"], "the app's window that fits best is the popover's")
    let inset = Occluder(number: 1, window: popover.window, drawn: [popover.window.insetBy(dx: 13, dy: 13)], unknown: [], isSameApp: true)
    let edge = FixtureScan("popover", occluders: [menu, inset])
    edge.expect(["at the popover's edge", "popover button"], "a popover hides what it draws over, not its whole frame")
    FixtureScan("popover", occluders: []).reject(["at the popover's edge"], "one with no window of its own hides its frame")
    FixtureScan("popover", occluders: [popover, menu]).expect(["menu item"], "a window behind what opened a menu is not the menu's")
    let inWindow = FixtureScan("popover", occluders: [popover, panel])
    inWindow.expect(["menu item"], "a menu with no window of its own is as high as what it opened from")
    let apart = pane(405, 405, 10, 10, isSameApp: true)
    let unlike = Occluder(number: 1, window: popover.window, drawn: [], unknown: [popover.window], isSameApp: true)
    let twins = FixtureScan("twins", occluders: [unlike, apart])
    twins.expect(["button", "same button in the popover", "row", "button in the row's popover"], "targets of different windows are never one")
    let order = FixtureScan("overlays").calls.read
    precondition(order.firstIndex(of: "sheet button")! < order.firstIndex(of: "popover")!, "an overlay's contents are read first")
}

func testSheets() {
    for occluders in [nil, [Occluder]()] {
        let sheet = FixtureScan("sheet", occluders: occluders)
        sheet.reject(["beside the sheet"], "a sheet blocks its whole window")
        precondition(sheet.scrollAreas.isEmpty, "a window behind a sheet does not scroll")
        sheet.expect(["inner button"], "a sheet's own controls work")
        sheet.reject(["sheet button"], "a sheet blocks the sheet it opened from")
        sheet.expect(["minimize", "zoom"], "a window with a sheet can be minimized and zoomed")
        sheet.expect(["popover button"], "a popover beside a sheet works")
    }
}

func testLabels() {
    let labels = FixtureScan("labels")
    labels.expect(["label"], "a button that is all a row holds stays")
    labels.reject(["labelled row", "labelled cell"], "and the row it labels goes")
    labels.expect(["named row", "eject", "row of buttons", "first", "second", "wide row", "install"], "a row with more in it acts apart from its buttons")
    labels.expect(["tree row", "web button"], "a web row acts apart from its button")
    labels.expect(["opener row", "popover button", "page row", "button on the page"], "a button in a row's popover or page does not label it")
    labels.expect(["named outer row", "inner label"], "a label takes only its own row")
    labels.reject(["inner row"], "and does so in a nested outline")
    labels.expect(["toggle row", "toggle"], "a row's only checkbox acts apart from it")
    labels.expect(["half covered row"], "a row stays when its label is covered")
    labels.expect(["row with a full button", "checkbox in the button"], "a row does not give way to a button with no room left")
    labels.reject(["card row"], "a row in a card gives way to its label too")
    labels.hit("card", 120, 466, "but a click on the card still misses the row")
    labels.expect(["empty search"], "a search field stays")
    labels.reject(["magnifier"], "and its magnifier is the field")
    labels.expect(["bare magnifier", "magnifier in view"], "a magnifier stays when the field is covered")
    labels.expect(["editor", "magnifier in the editor"], "a magnifier gives way to its own field only")
    labels.reject(["covered search", "search under a popover", "search in the editor"], "a covered field is not a target")
    labels.expect(["filled search", "one end", "other end"], "of two buttons in a search field either may clear it")
    labels.expect(["mirrored search", "far button"], "nor is one at the far end known for a magnifier")
    labels.expect(["menu search", "recent searches"], "a magnifier's menu acts apart from the field")
    precondition(labels.calls.actions.isDisjoint(with: ["one end", "other end", "label", "eject"]), "no other button costs a call for actions")
}

func testHeadings() {
    let sidebar = FixtureScan("headings")
    sidebar.expect(["item", "item with icon", "indented item"], "a sidebar's items stay beside its headings")
    sidebar.reject(["heading", "heading cell"], "a short row whose text starts before the items' is a heading")
    sidebar.reject(["pressable heading", "pressable text"], "a heading's text goes with it")
    sidebar.reject(["heading with a button"], "a heading may hold a button")
    sidebar.expect(["add"], "which stays")
    sidebar.reject(["spacer", "empty spacer"], "a short row with nothing to show is a spacer")
    sidebar.expect(["short item with a triangle", "short label", "short item"], "a short row that looks like an item is one")
    sidebar.expect(["short branch", "tall leaf"], "a disclosure triangle marks an item, wherever its text starts")
    sidebar.expect(["short note", "tall note"], "text a point further left is no heading")
    sidebar.expect(["one script", "taller script"], "nor is a row a little shorter")
    sidebar.expect(["folder", "file"], "rows of one height are items, however indented")
    sidebar.expect(["caption", "picture"], "an item with no label says nothing of a shorter row")
    sidebar.reject(["only heading in view"], "an item scrolled away says nothing")
    sidebar.expect(["item in view"], "one in view does")
    let cut = FixtureScan("headings", stopAfter: sidebar.calls.count - 1)
    precondition(cut.scan.stats.stop == .budget)
    cut.expect(["heading", "empty spacer"], "a walk cut short takes no row for a heading")
}

func testDuplicates() {
    let duplicates = FixtureScan("duplicates")
    duplicates.expect(["link"], "the outermost of nested targets stays")
    duplicates.reject(["link image", "link button"], "what a link wraps is the link")
    duplicates.expect(["row", "row checkbox", "row action"], "a row's own controls act apart from it")
    duplicates.reject(["row cell", "row name"], "a row's cells and native text are the row")
    duplicates.hit("row", 215, 195, "a click on a row misses its checkbox")
    duplicates.expect(["button row"], "a row stays when its middle is a button")
    duplicates.reject(["row button"], "a button under the row's hit point is the row's action")
    duplicates.expect(["filling button"], "of near-identical frames the specific role stays")
    duplicates.reject(["selectable row"], "of near-identical frames the vaguer role goes")
    duplicates.expect(["card", "card link", "card icon"], "targets off a card's middle act apart from it")
    duplicates.expect(["tab", "tab close"], "a tab's close button acts apart from it")
    duplicates.reject(["same group"], "near-identical frames need not be nested")
    duplicates.expect(["editor", "editor link", "editor button"], "links in an editor act apart from it")
    duplicates.hit("editor", 270, 420, "a click on an editor misses the link in its middle")

    let packed = FixtureScan("packed")
    precondition(
        Set(packed.targets.keys) == ["only checkbox", "first checkbox", "slider", "outer group", "inner row", "inner button"],
        "a target its inner ones leave no room to click goes, and only for those kept"
    )
}

func testStops() {
    let cycle = FixtureScan("cycle")
    precondition(cycle.scan.stats.stop == .complete && cycle.calls.read.count == 5, "a cycle ends, and each element is read once")

    let all = FixtureScan("cycle", limits: ScanLimits(nodes: 5, depth: 3))
    precondition(all.scan.stats.stop == .complete, "a tree that fits the caps is complete")
    let capped = FixtureScan("cycle", limits: ScanLimits(nodes: 4))
    precondition(capped.scan.stats.stop == .nodeCap && capped.calls.read.count == 4, "the node cap stops the walk")
    capped.expect(["button"], "the node cap keeps what was found")
    let shallow = FixtureScan("cycle", limits: ScanLimits(depth: 1))
    precondition(shallow.scan.stats.stop == .depthCap && !shallow.calls.read.contains("deep group"), "the depth cap stops a branch")
    shallow.expect(["button"], "the depth cap keeps the rest of the tree")

    let late = FixtureScan("cycle", stopAfter: 4)
    precondition(late.scan.stats.stop == .budget && late.calls.read.count == 3, "the deadline stops the walk")
    precondition(late.scan.stats.elapsed == .seconds(1))
    late.expect(["button"], "a budget stop keeps the targets found so far")

    let calls: [(stopAfter: Int, actions: Int, focusable: Int)] = [(4, 0, 0), (5, 1, 0), (6, 1, 1)]
    for call in calls {
        let last = FixtureScan("last-element", stopAfter: call.stopAfter)
        precondition(last.scan.stats.stop == .budget, "a deadline passed on the last element is still a budget stop")
        precondition(
            last.calls.actions.count == call.actions && last.calls.focusable.count == call.focusable, "no call starts after the deadline"
        )
        precondition(last.scan.stats.extraReads == call.actions + call.focusable)
        last.expect(["link"], "a budget stop during an element's calls keeps the earlier targets")
    }
}
