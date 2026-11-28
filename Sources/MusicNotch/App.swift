import AppKit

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

    func applicationDidFinishLaunching(_ notification: Notification) {
        notch = NotchWindowController(player: player)
        player.start()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.notch?.reposition() }
        }
    }
}
