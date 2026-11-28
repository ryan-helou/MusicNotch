import AppKit

/// A music app the notch can read from and control.
enum Source: String, CaseIterable {
    case spotify = "com.spotify.client"
    case music = "com.apple.Music"

    var appName: String { self == .spotify ? "Spotify" : "Music" }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty
    }
}

struct Track: Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var artworkURL: URL?
    var duration: Double  // seconds
}

/// What one music app reported on a single poll.
struct Snapshot {
    var source: Source
    var isPlaying: Bool
    var track: Track
    var position: Double  // seconds
}

enum CommandKind {
    case playPause, next, previous

    var appleScript: String {
        switch self {
        case .playPause: "playpause"
        case .next: "next track"
        case .previous: "previous track"
        }
    }
}

/// Talks to Spotify / Music over AppleScript on one serial background queue.
///
/// On macOS 15.4+ Apple locked the private MediaRemote "now playing" API to its own
/// apps, so AppleScript is the dependable way to read the current track.
final class ScriptBridge: @unchecked Sendable {
    private let queue = DispatchQueue(label: "MusicNotch.scripts", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:]  // only touched on `queue`
    private static let sep = "|~|"

    /// Error -1743: the user has not allowed (or denied) Automation for that app.
    static let notPermittedCode = -1743

    private static func infoScript(for source: Source) -> String {
        let s = sep
        switch source {
        case .spotify:
            return """
            tell application "Spotify"
              if player state is stopped then return "stopped"
              set t to current track
              return (player state as string) & "\(s)" & (id of t) & "\(s)" & (name of t) & "\(s)" & (artist of t) & "\(s)" & (album of t) & "\(s)" & (artwork url of t) & "\(s)" & ((duration of t) / 1000 as string) & "\(s)" & (player position as string)
            end tell
            """
        case .music:
            return """
            tell application "Music"
              if player state is stopped then return "stopped"
              set t to current track
              return (player state as string) & "\(s)" & (persistent ID of t) & "\(s)" & (name of t) & "\(s)" & (artist of t) & "\(s)" & (album of t) & "\(s)" & "" & "\(s)" & (duration of t as string) & "\(s)" & (player position as string)
            end tell
            """
        }
    }

    /// Runs a script on the queue. Returns the result descriptor or the AppleScript error number.
    private func run(_ source: String) -> (NSAppleEventDescriptor?, Int?) {
        let script: NSAppleScript
        if let cached = compiled[source] {
            script = cached
        } else {
            guard let fresh = NSAppleScript(source: source) else { return (nil, -1) }
            var err: NSDictionary?
            fresh.compileAndReturnError(&err)
            if let err { return (nil, err[NSAppleScript.errorNumber] as? Int ?? -1) }
            compiled[source] = fresh
            script = fresh
        }
        var err: NSDictionary?
        let result = script.executeAndReturnError(&err)
        if let err { return (nil, err[NSAppleScript.errorNumber] as? Int ?? -1) }
        return (result, nil)
    }

    private static func number(_ s: String) -> Double {
        Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    /// Polls the given (already running) apps. Never launches an app.
    func poll(_ sources: [Source], completion: @escaping @Sendable ([Snapshot], Bool) -> Void) {
        queue.async {
            var snaps: [Snapshot] = []
            var denied = false
            for source in sources {
                let (desc, code) = self.run(Self.infoScript(for: source))
                if code == Self.notPermittedCode { denied = true }
                guard let text = desc?.stringValue else { continue }
                let f = text.components(separatedBy: Self.sep)
                guard f.count == 8 else { continue }
                let track = Track(
                    id: f[1], title: f[2], artist: f[3], album: f[4],
                    artworkURL: URL(string: f[5]), duration: Self.number(f[6])
                )
                snaps.append(Snapshot(source: source, isPlaying: f[0] == "playing",
                                      track: track, position: Self.number(f[7])))
            }
            completion(snaps, denied)
        }
    }

    func send(_ command: CommandKind, to source: Source, completion: @escaping @Sendable () -> Void) {
        queue.async {
            _ = self.run("tell application \"\(source.appName)\" to \(command.appleScript)")
            completion()
        }
    }

    /// Music.app has no artwork URL; read the image bytes straight off the current track.
    func musicArtwork(completion: @escaping @Sendable (Data?) -> Void) {
        queue.async {
            let (desc, _) = self.run("""
            tell application "Music"
              try
                return raw data of artwork 1 of current track
              end try
            end tell
            """)
            completion(desc?.data)
        }
    }
}

/// The single source of truth the notch UI renders from.
@MainActor
final class NowPlayingModel: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var source: Source?
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var needsPermission = false

    private var position: Double = 0
    private var positionDate = Date()
    private var artworkTrackID: String?
    private let bridge = ScriptBridge()
    private var timer: Timer?

    func start() {
        let center = DistributedNotificationCenter.default()
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    /// Playback position now, advanced locally between polls so the bar moves smoothly.
    func position(at date: Date) -> Double {
        guard let track else { return 0 }
        let p = isPlaying ? position + date.timeIntervalSince(positionDate) : position
        return min(max(p, 0), track.duration)
    }

    func refresh() {
        let running = Source.allCases.filter(\.isRunning)
        guard !running.isEmpty else { apply(nil, denied: false); return }
        bridge.poll(running) { snaps, denied in
            Task { @MainActor [weak self] in self?.apply(snaps, denied: denied) }
        }
    }

    private func apply(_ snaps: [Snapshot]?, denied: Bool) {
        needsPermission = denied
        // Prefer a playing app; when both play, stick with the one we were showing.
        let pick = snaps?.first { $0.isPlaying && $0.source == source }
            ?? snaps?.first(where: \.isPlaying)
            ?? snaps?.first { $0.source == source }
            ?? snaps?.first
        guard let pick else {
            track = nil; source = nil; isPlaying = false; artwork = nil; artworkTrackID = nil
            return
        }
        if track != pick.track { track = pick.track }
        source = pick.source
        isPlaying = pick.isPlaying
        position = pick.position
        positionDate = Date()
        loadArtworkIfNeeded(pick)
    }

    private func loadArtworkIfNeeded(_ snap: Snapshot) {
        let id = snap.track.id
        guard artworkTrackID != id else { return }
        artworkTrackID = id
        let deliver: @Sendable (Data?) -> Void = { data in
            Task { @MainActor [weak self] in
                guard let self, self.artworkTrackID == id else { return }
                self.artwork = data.flatMap(NSImage.init(data:))
            }
        }
        switch snap.source {
        case .spotify:
            guard let url = snap.track.artworkURL else { deliver(nil); return }
            URLSession.shared.dataTask(with: url) { data, _, _ in deliver(data) }.resume()
        case .music:
            bridge.musicArtwork(completion: deliver)
        }
    }

    func send(_ command: CommandKind) {
        guard let source else { return }
        if command == .playPause {
            // Flip immediately so the button feels instant; the next poll confirms it.
            position = position(at: Date()); positionDate = Date()
            isPlaying.toggle()
        }
        bridge.send(command, to: source) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                MainActor.assumeIsolated { [weak self] in self?.refresh() }
            }
        }
    }

    func openSourceApp() {
        guard let source,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.rawValue)
        else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}
