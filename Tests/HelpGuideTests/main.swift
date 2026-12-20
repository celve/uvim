func step(trusted: Bool = true, tap: TapStanding = .installed, startedTrusted: Bool = true,
          handoverFailed: Bool = false, firstCommandDone: Bool = false) -> SetupStep {
    HelpGuide.step(trusted: trusted, tap: tap, startedTrusted: startedTrusted,
                   handoverFailed: handoverFailed, firstCommandDone: firstCommandDone)
}

precondition(step(trusted: false, tap: .waiting, startedTrusted: false) == .accessibility(.notGranted))
precondition(step(tap: .waiting, startedTrusted: false) == .accessibility(.starting), "granted, the tap attempt is next")
precondition(step(tap: .refused, startedTrusted: false) == .accessibility(.starting), "refused after an untrusted launch: the handover is under way")
precondition(step(tap: .refused, startedTrusted: false, handoverFailed: true) == .accessibility(.relaunchNeeded))
precondition(step(tap: .refused, startedTrusted: true) == .accessibility(.inputMonitoringOff), "refused with the grant from launch: Input Monitoring is off")
precondition(step() == .firstCommand)
precondition(step(firstCommandDone: true) == .done)
precondition(step(trusted: false, tap: .installed, firstCommandDone: true) == .accessibility(.notGranted), "a revoked grant reopens the checklist")

precondition(HelpGuide.opensAtLaunch(trusted: false, handedOver: false), "the window stands in for macOS's prompt")
precondition(HelpGuide.opensAtLaunch(trusted: true, handedOver: true), "a handed-over uvim still owes the first command")
precondition(!HelpGuide.opensAtLaunch(trusted: true, handedOver: false), "a set-up launch shows nothing")

precondition(HelpGuide.openingTab(.done) == .keys)
precondition(HelpGuide.openingTab(.firstCommand) == .getStarted)
precondition(HelpGuide.openingTab(.accessibility(.notGranted)) == .getStarted)

print("Help guide tests passed")
