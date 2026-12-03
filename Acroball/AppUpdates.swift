import AppKit
import Sparkle

@MainActor
final class AppUpdates: SPUStandardUserDriver, SPUUpdaterDelegate {
    private let workspace: Workspace
    private var updater: SPUUpdater?
    private var configurationError: Error?
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init(hostBundle: .main, delegate: nil)
    }

    func launch() {
        guard updater == nil else { return }
        let engine = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
        updater = engine
        do {
            try engine.start()
            engine.checkForUpdatesInBackground()
        } catch { configurationError = error }
    }

    func checkManually() {
        if let configurationError {
            NSAlert(error: configurationError).runModal()
        } else if workspace.availableUpdate != nil {
            workspace.showsSidebar = true
        } else if updater?.canCheckForUpdates == true {
            updater?.checkForUpdates()
        }
    }

    override func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        // The result belongs in the sidebar. Sparkle provides manual error and no-update feedback.
    }

    override func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                                  reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard !appcastItem.isInformationOnlyUpdate else { reply(.dismiss); return }
        workspace.availableUpdate = appcastItem.displayVersionString
        workspace.installUpdate = { [weak self] in
            self?.clearOffer()
            reply(.install)
        }
    }

    override func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        do {
            try UpdateSession.save(workspace, to: UpdateSession.location, build: build)
            reply(.install)
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Couldn’t save the open documents for restart."
            alert.runModal()
            reply(.dismiss)
        }
    }

    override func dismissUpdateInstallation() {
        clearOffer()
        super.dismissUpdateInstallation()
    }

    private func clearOffer() {
        workspace.installUpdate = nil
        workspace.availableUpdate = nil
    }

    func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate updateItem: SUAppcastItem) -> Bool { false }
}
