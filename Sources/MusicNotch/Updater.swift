import AppKit
import Combine
import Sparkle

/// Auto-updates through Sparkle. Checks the GitHub release feed once a day, downloads new
/// versions in the background and installs them as soon as no music is playing, so the
/// island never vanishes mid-song.
@MainActor
final class Updater: NSObject, ObservableObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    static let shared = Updater()

    private var controller: SPUStandardUpdaterController!
    private var installNow: (() -> Void)?
    private var bag: Set<AnyCancellable> = []
    weak var player: NowPlayingModel? {
        didSet {
            player?.$isPlaying.receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.installIfIdle() }
                .store(in: &bag)
        }
    }

    @Published var automaticallyUpdates: Bool {
        didSet {
            controller.updater.automaticallyChecksForUpdates = automaticallyUpdates
            controller.updater.automaticallyDownloadsUpdates = automaticallyUpdates
        }
    }

    var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private override init() {
        automaticallyUpdates = true
        super.init()
        // `swift run` has no bundle and no feed; Sparkle would only complain.
        let bundled = Bundle.main.bundleURL.pathExtension == "app"
        controller = SPUStandardUpdaterController(startingUpdater: bundled, updaterDelegate: self,
                                                  userDriverDelegate: self)
        automaticallyUpdates = controller.updater.automaticallyChecksForUpdates
    }

    @objc func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    // MARK: Install when idle

    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                             immediateInstallationBlock: @escaping () -> Void) -> Bool {
        MainActor.assumeIsolated {
            installNow = immediateInstallationBlock
            installIfIdle()
        }
        return true
    }

    private func installIfIdle() {
        guard let install = installNow, player?.isPlaying != true else { return }
        installNow = nil
        install()  // Sparkle replaces the app and relaunches it
    }

    // MARK: Background app

    /// Music Notch has no Dock icon, so bring update windows to the front when they appear.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool,
                                                               forUpdate update: SUAppcastItem,
                                                               state: SPUUserUpdateState) {
        MainActor.assumeIsolated { NSApp.activate(ignoringOtherApps: true) }
    }
}
