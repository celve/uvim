import Darwin

let now = ContinuousClock.now
let expired = AXReader(pid: getpid(), deadline: now, messagingTimeout: 0.1)
let active = AXReader(pid: getpid(), deadline: now + .seconds(60), messagingTimeout: 0.1)
precondition(expired.pastDeadline, "stop reads at the scan deadline")
precondition(!active.pastDeadline, "an expired scan must not stop another scan")

print("Clickables tests passed")
