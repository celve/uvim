import Combine
import Core
import Foundation
import Sparkle

/// Sparkle behind the menu: checks the GitHub feed and installs what it finds.
@MainActor
final class Updater: NSObject, ObservableObject {
    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var automaticallyChecksForUpdates = false
    /// Found by a scheduled check away from launch, when Sparkle would open its alert behind
    /// whatever the user is doing: uvim has no window to raise.
    @Published private(set) var pendingVersion: String?
    @Published private(set) var receivesBetaUpdates = Prefs.receivesBetaUpdates
    @Published private(set) var sessionInProgress = false
    /// A beta Sparkle has downloaded or set to install on quit: no channel change reaches it, and this process
    /// is the last that can hold it, since quitting installs or drops it.
    @Published private(set) var holdsBeta = false

    private var controller: SPUStandardUpdaterController!

    /// nil unless the bundle names both a feed and a key, which project.yml gives to Release
    /// only — Sparkle would greet a build missing either with a "failed to start" alert.
    static func start() -> Updater? {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let feed = info["SUFeedURL"] as? String, !feed.isEmpty,
              let key = info["SUPublicEDKey"] as? String, !key.isEmpty
        else { return nil }
        return Updater()
    }

    private override init() {
        super.init()
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: self, userDriverDelegate: self
        )
        controller.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
        // Sparkle also writes this itself, when the user answers its second-launch prompt.
        controller.updater.publisher(for: \.automaticallyChecksForUpdates)
            .assign(to: &$automaticallyChecksForUpdates)
        controller.updater.publisher(for: \.sessionInProgress)
            .assign(to: &$sessionInProgress)
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        controller.updater.automaticallyChecksForUpdates = enabled
    }

    /// Sparkle keeps an update it has offered, downloaded or staged whatever the channels say later.
    var canChangeChannel: Bool { !sessionInProgress && !holdsBeta }

    func setReceivesBetaUpdates(_ enabled: Bool) {
        guard canChangeChannel, enabled != receivesBetaUpdates else { return }
        Prefs.receivesBetaUpdates = enabled
        receivesBetaUpdates = enabled
        controller.updater.checkForUpdatesInBackground()
    }
}

extension Updater: SPUUpdaterDelegate {
    /// Sparkle asks at every check, so the menu's choice applies from the next one.
    nonisolated func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        Prefs.updateChannels
    }

    nonisolated func updater(
        _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        hold(item)
        return false
    }

    nonisolated func updater(
        _ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate updateItem: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        if choice == .dismiss, state.stage != .notDownloaded { hold(updateItem) }
    }

    private nonisolated func hold(_ item: SUAppcastItem) {
        guard item.channel != nil else { return }
        MainActor.assumeIsolated { holdsBeta = true }
    }
}

// Sparkle calls its user-driver delegate on the main thread.
extension Updater: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Near launch Sparkle raises its alert itself; a later find waits in the menu.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        guard !handleShowingUpdate else { return }
        let version = update.displayVersionString
        MainActor.assumeIsolated { pendingVersion = version }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { pendingVersion = nil }
    }
}
