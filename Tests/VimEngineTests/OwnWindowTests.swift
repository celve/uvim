/// uvim's own windows are ignored but for the practice field, whose name buys nothing in another app and is not needed there.
func testOwnWindows() {
    precondition(OwnWindow.engages(pid: 7, own: 7, identifier: OwnWindow.practiceField), "the practice field")
    precondition(!OwnWindow.engages(pid: 7, own: 7, identifier: nil), "an unnamed field of uvim's own")
    precondition(!OwnWindow.engages(pid: 7, own: 7, identifier: "search"), "another field of uvim's own")
    precondition(OwnWindow.engages(pid: 8, own: 7, identifier: nil), "another app's field")
    precondition(OwnWindow.engages(pid: nil, own: 7, identifier: nil), "a field whose owner did not read")
}
