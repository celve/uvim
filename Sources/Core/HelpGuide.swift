/// The Help window's three tabs, in the order the window shows them.
public enum HelpTab: String, CaseIterable, Sendable {
    case getStarted, keys, icons
}

/// Where Get Started's checklist stands: Install is always done, then Accessibility, then a first command.
public enum SetupStep: Equatable, Sendable {
    case accessibility(AccessStanding)
    case firstCommand
    case done
}

/// What still stands between uvim and its keyboard tap.
public enum AccessStanding: Equatable, Sendable {
    case notGranted
    /// Granted, and the tap is coming in place or a new uvim is taking over.
    case starting
    /// Refused with Accessibility granted from launch: Input Monitoring is switched off for uvim.
    case inputMonitoringOff
    /// The handover could not open a new uvim.
    case relaunchNeeded
}

public enum HelpGuide {
    public static func step(
        trusted: Bool, tap: TapStanding, startedTrusted: Bool, handoverFailed: Bool, firstCommandDone: Bool
    ) -> SetupStep {
        if trusted && tap == .installed { return firstCommandDone ? .done : .firstCommand }
        if !trusted { return .accessibility(.notGranted) }
        if handoverFailed { return .accessibility(.relaunchNeeded) }
        if tap == .refused && !tap.handsOver(startedTrusted: startedTrusted) { return .accessibility(.inputMonitoringOff) }
        return .accessibility(.starting)
    }

    /// Without the grant the window stands in for macOS's prompt; a handed-over uvim is mid-setup, with step 3 to go.
    public static func opensAtLaunch(trusted: Bool, handedOver: Bool) -> Bool {
        !trusted || handedOver
    }

    public static func openingTab(_ step: SetupStep) -> HelpTab {
        step == .done ? .keys : .getStarted
    }
}
