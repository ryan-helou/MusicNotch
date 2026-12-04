import AppKit
import CryptoKit
import Network

/// A playlist songs can be added to.
struct PlaylistRef: Codable, Hashable, Identifiable {
    var id: String
    var name: String
}

enum PlaylistError: LocalizedError {
    case notConnected, failed(String)
    var errorDescription: String? {
        switch self {
        case .notConnected: "Connect Spotify in Settings first"
        case .failed(let why): why
        }
    }
}

/// The add-to-playlist button: which playlist each music app adds to, and doing the adding.
/// Music.app is driven over AppleScript. Spotify's AppleScript can't touch playlists, so that
/// goes through the Spotify Web API, signed in with the user's own client ID (see SpotifyAuth).
@MainActor
final class PlaylistAdder: ObservableObject {
    static let shared = PlaylistAdder()

    @Published var musicTarget: PlaylistRef? = load("playlistTarget.music") { didSet { save("playlistTarget.music", musicTarget) } }
    @Published var spotifyTarget: PlaylistRef? = load("playlistTarget.spotify") {
        didSet {
            save("playlistTarget.spotify", spotifyTarget)
            if let id = spotifyTarget?.id { loadSpotify(id) }
        }
    }
    /// What's known to be in each target playlist ("playlistID|trackID"), so the button shows a
    /// tick for songs already there, even ones added before this launch.
    @Published private(set) var inPlaylist: Set<String> = []
    /// The last-read contents of each Spotify playlist, kept on disk so the tick is right the
    /// moment the app starts, before the fresh read lands.
    private static var cacheFile: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Music Notch", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("playlist-cache.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.cacheFile),
           let cached = try? JSONDecoder().decode([String: [String]].self, from: data) {
            for (playlist, uris) in cached { inPlaylist.formUnion(uris.map { playlist + "|" + $0 }) }
        }
    }

    private func saveCache() {
        var byPlaylist: [String: [String]] = [:]
        for key in inPlaylist {
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            if parts.count == 2, parts[1].hasPrefix("spotify:") { byPlaylist[parts[0], default: []].append(parts[1]) }
        }
        if let data = try? JSONEncoder().encode(byPlaylist) { try? data.write(to: Self.cacheFile, options: .atomic) }
    }

    /// Reads of a Spotify playlist's contents: in flight, and when each last finished.
    private var spotifyLoads: [String: Task<Void, Never>] = [:]
    private var spotifyLoadedAt: [String: Date] = [:]

    let spotify = SpotifyAuth()
    private let queue = DispatchQueue(label: "MusicNotch.playlists", qos: .userInitiated)

    func target(for source: Source) -> PlaylistRef? {
        source == .spotify ? spotifyTarget : musicTarget
    }

    func isAdded(_ track: Track, source: Source) -> Bool {
        guard let t = target(for: source) else { return false }
        return inPlaylist.contains(t.id + "|" + track.id)
    }

    /// Adds the song, or takes it back out if it's already there.
    func toggle(_ track: Track, source: Source) async throws {
        guard let t = target(for: source) else { return }
        let key = t.id + "|" + track.id
        // A read that started before this change would undo it when it lands.
        spotifyLoads[t.id]?.cancel()
        if inPlaylist.contains(key) {
            switch source {
            case .spotify: try await spotify.removeFromPlaylist(t.id, uri: track.id)
            case .music: try await musicRemove(track.id, from: t.id)
            }
            inPlaylist.remove(key)
        } else {
            switch source {
            case .spotify: try await spotify.addToPlaylist(t.id, uri: track.id)
            case .music: try await musicAdd(to: t.id)
            }
            inPlaylist.insert(key)
        }
        if source == .spotify { saveCache() }
    }

    /// Finds out whether the song is already in the target playlist. Quiet on failure: the
    /// button just shows +, and a real error surfaces when it's clicked.
    func checkMembership(_ track: Track, source: Source) async {
        guard let t = target(for: source) else { return }
        switch source {
        case .spotify:
            loadSpotify(t.id)
        case .music:
            let key = t.id + "|" + track.id
            if (try? await musicContains(track.id, in: t.id)) == true { inPlaylist.insert(key) } else { inPlaylist.remove(key) }
        }
    }

    /// Reads the whole Spotify playlist in the background. Not tied to the button being on
    /// screen: a big playlist takes several requests, longer than the island usually stays open.
    /// Re-read every 2 minutes at most, to catch songs added in the Spotify app.
    func loadSpotify(_ playlistID: String) {
        guard spotify.isConnected, spotifyLoads[playlistID] == nil else { return }
        if let at = spotifyLoadedAt[playlistID], Date().timeIntervalSince(at) < 120 { return }
        spotifyLoads[playlistID] = Task { [weak self] in
            guard let self else { return }
            defer { self.spotifyLoads[playlistID] = nil }
            guard let uris = try? await self.spotify.playlistURIs(playlistID) else { return }
            let prefix = playlistID + "|"
            self.inPlaylist = self.inPlaylist.filter { !$0.hasPrefix(prefix) }
                .union(uris.map { prefix + $0 })
            self.spotifyLoadedAt[playlistID] = Date()
            self.saveCache()
        }
    }

    func playlists(for source: Source) async throws -> [PlaylistRef] {
        switch source {
        case .spotify: try await spotify.editablePlaylists()
        case .music: try await musicPlaylists()
        }
    }

    // MARK: Music.app

    private static let sep = "|~|"

    private func musicPlaylists() async throws -> [PlaylistRef] {
        let text = try await runScript("""
        tell application "Music"
          set out to ""
          repeat with p in (every user playlist whose smart is false)
            set out to out & (persistent ID of p) & "\(Self.sep)" & (name of p) & linefeed
          end repeat
          return out
        end tell
        """)
        return text.split(separator: "\n").compactMap { line in
            let f = line.components(separatedBy: Self.sep)
            return f.count == 2 ? PlaylistRef(id: f[0], name: f[1]) : nil
        }
    }

    private func musicAdd(to playlistID: String) async throws {
        let id = playlistID.replacingOccurrences(of: "\"", with: "")
        _ = try await runScript("""
        tell application "Music"
          duplicate current track to (first user playlist whose persistent ID is "\(id)")
        end tell
        """)
    }

    private func musicContains(_ trackID: String, in playlistID: String) async throws -> Bool {
        let (p, t) = (playlistID.replacingOccurrences(of: "\"", with: ""), trackID.replacingOccurrences(of: "\"", with: ""))
        return try await runScript("""
        tell application "Music"
          return exists (some track of (first user playlist whose persistent ID is "\(p)") whose persistent ID is "\(t)")
        end tell
        """) == "true"
    }

    /// Removes it from the playlist only; it stays in your library.
    private func musicRemove(_ trackID: String, from playlistID: String) async throws {
        let (p, t) = (playlistID.replacingOccurrences(of: "\"", with: ""), trackID.replacingOccurrences(of: "\"", with: ""))
        _ = try await runScript("""
        tell application "Music"
          delete (every track of (first user playlist whose persistent ID is "\(p)") whose persistent ID is "\(t)")
        end tell
        """)
    }

    private func runScript(_ source: String) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                var err: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&err)
                if let err {
                    let message = err[NSAppleScript.errorMessage] as? String ?? "Music couldn't add it"
                    cont.resume(throwing: PlaylistError.failed(message))
                } else {
                    cont.resume(returning: result?.stringValue ?? "")
                }
            }
        }
    }

    // MARK: Storage

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func save<T: Encodable>(_ key: String, _ value: T?) {
        if let value, let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

/// Signs in to Spotify (OAuth with PKCE, no client secret) and calls the Web API.
///
/// Spotify only lets an app in "development mode" serve 5 people, so each person makes their
/// own free app at developer.spotify.com and pastes its client ID into Settings.
@MainActor
final class SpotifyAuth: ObservableObject {
    static let port: UInt16 = 43117
    static let redirectURI = "http://127.0.0.1:43117/callback"
    private static let scopes = "playlist-read-private playlist-read-collaborative playlist-modify-private playlist-modify-public"

    @Published var clientID: String = UserDefaults.standard.string(forKey: "spotifyClientID") ?? "" {
        didSet { UserDefaults.standard.set(clientID.trimmingCharacters(in: .whitespaces), forKey: "spotifyClientID") }
    }
    @Published private(set) var accountName: String? = UserDefaults.standard.string(forKey: "spotifyAccountName")
    @Published private(set) var connecting = false
    @Published var lastError: String?

    var isConnected: Bool { tokens != nil }

    private struct Tokens: Codable {
        var access: String
        var refresh: String
        var expires: Date
    }

    /// Kept in a private file rather than the Keychain: releases are ad-hoc signed, so the
    /// Keychain would ask for your password again after every update. The token can only
    /// read and edit playlists.
    private static var tokenFile: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Music Notch", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return dir.appendingPathComponent("spotify-token.json")
    }

    private var tokens: Tokens? = {
        guard let data = try? Data(contentsOf: SpotifyAuth.tokenFile) else { return nil }
        return try? JSONDecoder().decode(Tokens.self, from: data)
    }() {
        didSet {
            if let tokens, let data = try? JSONEncoder().encode(tokens) {
                try? data.write(to: Self.tokenFile, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.tokenFile.path)
            } else {
                try? FileManager.default.removeItem(at: Self.tokenFile)
            }
        }
    }

    private var listener: NWListener?

    // MARK: Sign in

    func connect() {
        let id = clientID.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty else { lastError = "Paste your Spotify client ID first"; return }
        lastError = nil
        connecting = true

        let verifier = Self.randomString(64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let state = Self.randomString(16)

        do {
            try listen { [weak self] query in
                guard let self else { return }
                Task { @MainActor in await self.finish(query: query, verifier: verifier, state: state) }
            }
        } catch {
            connecting = false
            lastError = "Couldn't listen for Spotify's reply (port \(Self.port) busy?)"
            return
        }

        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [
            .init(name: "client_id", value: id), .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: Self.redirectURI), .init(name: "scope", value: Self.scopes),
            .init(name: "code_challenge_method", value: "S256"), .init(name: "code_challenge", value: challenge),
            .init(name: "state", value: state),
        ]
        NSWorkspace.shared.open(c.url!)
    }

    func disconnect() {
        tokens = nil
        accountName = nil
        UserDefaults.standard.removeObject(forKey: "spotifyAccountName")
        PlaylistAdder.shared.spotifyTarget = nil
    }

    private func finish(query: [String: String], verifier: String, state: String) async {
        stopListening()
        defer { connecting = false }
        guard query["state"] == state else { lastError = "Sign-in didn't match. Try again."; return }
        guard let code = query["code"] else {
            lastError = query["error"] == "access_denied" ? "Sign-in was cancelled" : "Spotify said: \(query["error"] ?? "no code")"
            return
        }
        do {
            tokens = try await tokenRequest([
                "grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirectURI,
                "client_id": clientID, "code_verifier": verifier,
            ], keepingRefresh: nil)
            let me = try await api("GET", "/me")
            let name = (me["display_name"] as? String) ?? (me["id"] as? String)
            accountName = name
            UserDefaults.standard.set(name, forKey: "spotifyAccountName")
            UserDefaults.standard.set(me["id"] as? String, forKey: "spotifyUserID")
            NSApp.activate(ignoringOtherApps: true)
        } catch {
            tokens = nil
            lastError = error.localizedDescription
        }
    }

    /// Waits on 127.0.0.1 for the browser to come back with ?code=…, then shows a "done" page.
    private func listen(_ onCallback: @escaping @Sendable ([String: String]) -> Void) throws {
        stopListening()
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .init(rawValue: Self.port)!)
        let l = try NWListener(using: params)
        l.newConnectionHandler = { conn in
            conn.start(queue: .global())
            conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                guard path.hasPrefix("/callback") else { conn.cancel(); return }
                let items = URLComponents(string: "http://x" + path)?.queryItems ?? []
                let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
                let ok = query["code"] != nil
                let body = """
                <html><body style="font: 15px -apple-system; text-align: center; padding-top: 80px; background: #111; color: #eee">
                <h2>\(ok ? "Spotify is connected" : "Spotify didn't connect")</h2>
                <p>You can close this tab and go back to Music Notch.</p></body></html>
                """
                let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in conn.cancel() })
                onCallback(query)
            }
        }
        l.start(queue: .global())
        listener = l
        // Don't hold the port forever if the browser tab is abandoned.
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.connecting else { return }
                self.stopListening(); self.connecting = false
            }
        }
    }

    private func stopListening() { listener?.cancel(); listener = nil }

    // MARK: Web API

    func editablePlaylists() async throws -> [PlaylistRef] {
        let me = UserDefaults.standard.string(forKey: "spotifyUserID")
        var out: [PlaylistRef] = []
        var path: String? = "/me/playlists?limit=50"
        while let p = path, out.count < 1000 {
            let page = try await api("GET", p)
            for item in page["items"] as? [[String: Any]] ?? [] {
                guard let id = item["id"] as? String, let name = item["name"] as? String else { continue }
                let owner = (item["owner"] as? [String: Any])?["id"] as? String
                // Spotify only lets you add to playlists you own or collaborate on.
                if owner == me || (item["collaborative"] as? Bool) == true {
                    out.append(PlaylistRef(id: id, name: name))
                }
            }
            path = (page["next"] as? String).map { $0.replacingOccurrences(of: "https://api.spotify.com/v1", with: "") }
        }
        return out
    }

    func removeFromPlaylist(_ playlistID: String, uri: String) async throws {
        _ = try await api("DELETE", "/playlists/\(playlistID)/items", body: ["items": [["uri": uri]]])
    }

    /// Every song URI in a playlist you own or collaborate on. Spotify serves 50 per request,
    /// so after the first page (which says how many there are) the rest load 8 at a time.
    func playlistURIs(_ playlistID: String) async throws -> [String] {
        let pageSize = 50
        func page(_ offset: Int) async throws -> (uris: [String], total: Int) {
            let json = try await api("GET", "/playlists/\(playlistID)/items?limit=\(pageSize)&offset=\(offset)"
                                     + "&fields=total,items(item(uri),track(uri))")
            let uris = (json["items"] as? [[String: Any]] ?? []).compactMap { entry -> String? in
                // `item` since Feb 2026; `track` before.
                let item = (entry["item"] as? [String: Any]) ?? (entry["track"] as? [String: Any])
                return item?["uri"] as? String
            }
            return (uris, json["total"] as? Int ?? uris.count)
        }
        let first = try await page(0)
        let offsets = Array(stride(from: pageSize, to: min(first.total, 10_000), by: pageSize))
        var rest: [Int: [String]] = [:]
        for batch in stride(from: 0, to: offsets.count, by: 8) {
            try await withThrowingTaskGroup(of: (Int, [String]).self) { group in
                for offset in offsets[batch..<min(batch + 8, offsets.count)] {
                    group.addTask { (offset, try await page(offset).uris) }
                }
                for try await (offset, uris) in group { rest[offset] = uris }
            }
        }
        return first.uris + offsets.flatMap { rest[$0] ?? [] }
    }

    func addToPlaylist(_ playlistID: String, uri: String) async throws {
        guard uri.hasPrefix("spotify:track:") || uri.hasPrefix("spotify:episode:") else {
            throw PlaylistError.failed("Local files can't go in a Spotify playlist")
        }
        _ = try await api("POST", "/playlists/\(playlistID)/items", body: ["uris": [uri]])
    }

    private func api(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        guard var t = tokens else { throw PlaylistError.notConnected }
        if t.expires < Date().addingTimeInterval(60) {
            t = try await tokenRequest(["grant_type": "refresh_token", "refresh_token": t.refresh, "client_id": clientID],
                                       keepingRefresh: t.refresh)
            tokens = t
        }
        var req = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
        req.httpMethod = method
        req.setValue("Bearer \(t.access)", forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(status) else {
            let message = ((json["error"] as? [String: Any])?["message"] as? String) ?? "HTTP \(status)"
            if status == 401 { tokens = nil; accountName = nil }
            if status == 403 { throw PlaylistError.failed("Spotify refused (\(message)). Is the Spotify account on your app's user list?") }
            throw PlaylistError.failed("Spotify: \(message)")
        }
        return json
    }

    private func tokenRequest(_ form: [String: String], keepingRefresh: String?) async throws -> Tokens {
        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents()
        c.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (response as? HTTPURLResponse)?.statusCode == 200, let access = json["access_token"] as? String else {
            let why = json["error_description"] as? String ?? json["error"] as? String ?? "sign-in failed"
            if keepingRefresh != nil { tokens = nil; accountName = nil }
            throw PlaylistError.failed("Spotify: \(why)")
        }
        let expiresIn = json["expires_in"] as? Double ?? 3600
        return Tokens(access: access, refresh: json["refresh_token"] as? String ?? keepingRefresh ?? "",
                      expires: Date().addingTimeInterval(expiresIn))
    }

    private static func randomString(_ length: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in chars.randomElement(using: &rng)! })
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

