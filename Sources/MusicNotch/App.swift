import AppKit
import ServiceManagement
import Combine

@main
enum MusicNotchApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)  // no Dock icon; the notch is the whole UI
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let player = NowPlayingModel()
    private var notch: NotchWindowController?
    private var statusItem: NSStatusItem?
    private var bag: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        SettingsWindowController.shared.player = player
        Updater.shared.player = player
        // Know what's already in the chosen Spotify playlist before the player first opens.
        if let id = PlaylistAdder.shared.spotifyTarget?.id { PlaylistAdder.shared.loadSpotify(id) }
        notch = NotchWindowController(player: player)
        player.start()
        setUpStatusItem()
        enableLaunchAtLoginOnFirstRun()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.notch?.reposition() }
        }
        if CommandLine.arguments.contains("--settings") {
            // Give launch a beat to finish, or the window opens behind everything.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.openSettings() }
        }
    }

    /// Opening the app again (Finder, Spotlight) while it runs brings up Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "Music Notch")
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Check for Updates…", action: #selector(Updater.checkForUpdates),
                     keyEquivalent: "").target = Updater.shared
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Music Notch", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
        statusItem = item

        item.isVisible = Settings.shared.showMenuBarIcon
        Settings.shared.objectWillChange.receive(on: RunLoop.main)
            .sink { [weak self] in self?.statusItem?.isVisible = Settings.shared.showMenuBarIcon }
            .store(in: &bag)
    }

    /// A notch app should come back after a restart, so turn on launch at login once, on the
    /// first run. After that it's the user's call (Settings, General).
    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didSetUpLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if SMAppService.mainApp.status != .enabled { try? SMAppService.mainApp.register() }
    }

    @objc private func openSettings() {
        notch?.collapse()
        SettingsWindowController.shared.show()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
