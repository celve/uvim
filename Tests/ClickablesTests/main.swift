let now = ContinuousClock.now
let expired = AXReader(deadline: now, messagingTimeout: 0.1)
let active = AXReader(deadline: now + .seconds(60), messagingTimeout: 0.1)
precondition(expired.pastDeadline, "stop reads at the scan deadline")
precondition(!active.pastDeadline, "an expired scan must not stop another scan")

testClassification()
testWebContent()
testClipping()
testWindowsAbove()
testOverlays()
testDuplicates()
testStops()
print("Clickables tests passed")
