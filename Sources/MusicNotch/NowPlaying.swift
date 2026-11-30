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

    func seek(to seconds: Double, on source: Source, completion: @escaping @Sendable () -> Void) {
        queue.async {
            let value = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), seconds)
            _ = self.run("tell application \"\(source.appName)\" to set player position to \(value)")
            completion()
        }
    }

    private static func volumeTarget(_ source: Source?, _ target: VolumeTarget) -> String? {
        if target == .system { return nil }
        return source?.appName
    }

    /// 0...100, or nil if it couldn't be read.
    func volume(of source: Source?, target: VolumeTarget, completion: @escaping @Sendable (Int?) -> Void) {
        queue.async {
            let script = Self.volumeTarget(source, target).map { "tell application \"\($0)\" to sound volume" }
                ?? "output volume of (get volume settings)"
            let (desc, _) = self.run(script)
            completion(desc.map { Int($0.int32Value) })
        }
    }

    func setVolume(_ value: Int, on source: Source?, target: VolumeTarget, completion: @escaping @Sendable () -> Void) {
        queue.async {
            let v = min(max(value, 0), 100)
            let script = Self.volumeTarget(source, target).map { "tell application \"\($0)\" to set sound volume to \(v)" }
                ?? "set volume output volume \(v)"
            _ = self.run(script)
            completion()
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
    /// The artwork's most vivid colour, used to tint the bars, progress and glow.
    @Published private(set) var accent: NSColor = .white
    /// Bumps each time the song changes to a different one (drives the "peek" animation).
    @Published private(set) var trackChangeID = 0
    /// 0...1 for whichever volume the settings point at (music app or whole Mac).
    @Published private(set) var volume: Double = 0.5
    private var volumeTouched = Date.distantPast
    private var volumeInFlight = false
    private var pendingVolume: Double?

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
        // A music app opening or quitting changes what there is to show.
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                guard let id, Source(rawValue: id) != nil else { return }
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    /// Seconds between polls. Spotify and Music announce play, pause and track changes, and the
    /// island refreshes when you open it, so polling only has to catch what they don't announce
    /// (seeks and volume made in the app). Fast while playing, slow while paused, never with no
    /// music app open. Every poll also wakes the music app, so idle polling costs it battery too.
    static func pollInterval(isPlaying: Bool, appRunning: Bool) -> TimeInterval? {
        guard appRunning else { return nil }
        return isPlaying ? 2 : 30
    }

    private func schedulePolling(appRunning: Bool) {
        let interval = Self.pollInterval(isPlaying: isPlaying, appRunning: appRunning)
        guard interval != timer?.timeInterval else { return }
        timer?.invalidate()
        timer = interval.map { interval in
            let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            t.tolerance = interval / 5  // lets macOS batch the wake-ups
            return t
        }
    }

    /// Playback position now, advanced locally between polls so the bar moves smoothly.
    func position(at date: Date) -> Double {
        guard let track else { return 0 }
        let p = isPlaying ? position + date.timeIntervalSince(positionDate) : position
        return min(max(p, 0), track.duration)
    }

    func refresh() {
        let running = Source.allCases.filter { source in
            switch Settings.shared.source {
            case .automatic: source.isRunning
            case .spotify: source == .spotify && source.isRunning
            case .music: source == .music && source.isRunning
            }
        }
        guard !running.isEmpty else { apply(nil, denied: false); schedulePolling(appRunning: false); return }
        bridge.poll(running) { snaps, denied in
            Task { @MainActor [weak self] in
                self?.apply(snaps, denied: denied)
                self?.schedulePolling(appRunning: true)
            }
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
            if track != nil { track = nil }
            source = nil; isPlaying = false; artwork = nil; artworkTrackID = nil; accent = .white
            return
        }
        if track != pick.track {
            if let old = track, old.id != pick.track.id { trackChangeID += 1 }
            track = pick.track
        }
        source = pick.source
        isPlaying = pick.isPlaying
        position = pick.position
        positionDate = Date()
        loadArtworkIfNeeded(pick)
        if Settings.shared.showVolume || Settings.shared.scrollVolume { refreshVolume() }
    }

    private func loadArtworkIfNeeded(_ snap: Snapshot) {
        let id = snap.track.id
        guard artworkTrackID != id else { return }
        artworkTrackID = id
        let deliver: @Sendable (Data?) -> Void = { data in
            let image = data.flatMap(NSImage.init(data:))
            let accent = image.map(Palette.vividColor(of:)) ?? .white
            Task { @MainActor [weak self] in
                guard let self, self.artworkTrackID == id else { return }
                self.artwork = image
                self.accent = accent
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

    func setVolume(_ value: Double) {
        volume = min(max(value, 0), 1)
        volumeTouched = Date()
        pendingVolume = volume
        flushVolume()
    }

    /// Sends only the latest value; a fast drag would otherwise queue dozens of AppleScript calls.
    private func flushVolume() {
        guard !volumeInFlight, let v = pendingVolume else { return }
        let target = Settings.shared.volumeTarget
        guard target == .system || source != nil else { return }
        pendingVolume = nil
        volumeInFlight = true
        bridge.setVolume(Int((v * 100).rounded()), on: source, target: target) {
            Task { @MainActor [weak self] in
                self?.volumeInFlight = false
                self?.flushVolume()
            }
        }
    }

    private func refreshVolume() {
        // Don't let a poll yank the slider back while you're dragging it.
        guard Date().timeIntervalSince(volumeTouched) > 1.5 else { return }
        bridge.volume(of: source, target: Settings.shared.volumeTarget) { value in
            Task { @MainActor [weak self] in
                guard let self, let value, Date().timeIntervalSince(self.volumeTouched) > 1.5 else { return }
                let v = Double(value) / 100
                if abs(v - self.volume) > 0.005 { self.volume = v }
            }
        }
    }

    func seek(to seconds: Double) {
        guard let source else { return }
        position = seconds; positionDate = Date()
        objectWillChange.send()
        bridge.seek(to: seconds, on: source) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                MainActor.assumeIsolated { [weak self] in self?.refresh() }
            }
        }
    }

    var sourceIcon: NSImage? {
        guard let source,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.rawValue)
        else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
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

/// Picks the colour that best represents a cover: the hue family that covers the most of it
/// (weighted by how vivid each pixel is), not the single most vivid pixel, so a small bright
/// detail doesn't win over the cover's real colour. Brightened so it reads on black.
/// Grey covers fall back to white.
enum Palette {
    static func vividColor(of image: NSImage) -> NSColor {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .white }
        return vividColor(of: cg)
    }

    static func vividColor(of cg: CGImage) -> NSColor {
        let side = 24
        var px = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &px, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return .white }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        // 18 hue families of 20°. Each keeps its total weight and a weighted average colour.
        struct Bin { var weight: CGFloat = 0; var x: CGFloat = 0; var y: CGFloat = 0; var s: CGFloat = 0; var b: CGFloat = 0 }
        var bins = [Bin](repeating: Bin(), count: 18)
        for i in stride(from: 0, to: px.count, by: 4) {
            let c = NSColor(red: CGFloat(px[i]) / 255, green: CGFloat(px[i + 1]) / 255,
                            blue: CGFloat(px[i + 2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            guard s > 0.2, b > 0.22 else { continue }
            let w = s * s * b
            let k = min(Int(h * 18), 17)
            // Hue is circular, so average it as an angle.
            bins[k].weight += w
            bins[k].x += cos(h * 2 * .pi) * w; bins[k].y += sin(h * 2 * .pi) * w
            bins[k].s += s * w; bins[k].b += b * w
        }
        // Neighbouring families blur together (orange next to red), so score each with its neighbours.
        let scored = bins.indices.map { k in
            (k, bins[k].weight + 0.5 * (bins[(k + 17) % 18].weight + bins[(k + 1) % 18].weight))
        }
        guard let (best, _) = scored.max(by: { $0.1 < $1.1 }), bins[best].weight > 0 else { return .white }
        let bin = bins[best]
        // Too little colour overall: a grey or black-and-white cover.
        guard bin.weight > CGFloat(side * side) * 0.012 else { return .white }
        var hue = atan2(bin.y, bin.x) / (2 * .pi)
        if hue < 0 { hue += 1 }
        let sat = bin.s / bin.weight, bright = bin.b / bin.weight
        return NSColor(hue: hue, saturation: min(max(sat, 0.45), 0.85), brightness: max(bright, 0.9), alpha: 1)
    }
}
