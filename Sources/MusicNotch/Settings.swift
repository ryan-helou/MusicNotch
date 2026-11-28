import AppKit
import Combine
import SwiftUI

// MARK: - Choices

enum SourcePreference: String, Codable, CaseIterable, Identifiable {
    case automatic, spotify, music
    var id: Self { self }
    var label: String {
        switch self {
        case .automatic: "Automatic"
        case .spotify: "Spotify only"
        case .music: "Apple Music only"
        }
    }
}

enum OpenTrigger: String, Codable, CaseIterable, Identifiable {
    case hover, click
    var id: Self { self }
    var label: String { self == .hover ? "Hover" : "Click" }
}

enum AccentMode: String, Codable, CaseIterable, Identifiable {
    case artwork, white, custom
    var id: Self { self }
    var label: String {
        switch self {
        case .artwork: "From album cover"
        case .white: "White"
        case .custom: "Custom"
        }
    }
}

enum IslandSize: String, Codable, CaseIterable, Identifiable {
    case compact, regular, large
    var id: Self { self }
    var label: String { rawValue.capitalized }
    var scale: CGFloat {
        switch self {
        case .compact: 0.85
        case .regular: 1
        case .large: 1.18
        }
    }
}

enum AnimationSpeed: String, Codable, CaseIterable, Identifiable {
    case relaxed, normal, snappy
    var id: Self { self }
    var label: String { self == .normal ? "Default" : rawValue.capitalized }
    var factor: Double {
        switch self {
        case .relaxed: 1.35
        case .normal: 1
        case .snappy: 0.7
        }
    }
}

enum TextStyle: String, Codable, CaseIterable, Identifiable {
    case standard, rounded, serif, mono
    var id: Self { self }
    var label: String {
        switch self {
        case .standard: "Default"
        case .rounded: "Rounded"
        case .serif: "Serif"
        case .mono: "Monospaced"
        }
    }
    var design: Font.Design {
        switch self {
        case .standard: .default
        case .rounded: .rounded
        case .serif: .serif
        case .mono: .monospaced
        }
    }
}

enum IslandStyle: String, Codable, CaseIterable, Identifiable {
    case solid, glass
    var id: Self { self }
    var label: String { rawValue.capitalized }
}

enum VolumeTarget: String, Codable, CaseIterable, Identifiable {
    case app, system
    var id: Self { self }
    var label: String { self == .app ? "Music app" : "Whole Mac" }
}

enum BarsColor: String, Codable, CaseIterable, Identifiable {
    case accent, white
    var id: Self { self }
    var label: String { self == .accent ? "Accent color" : "White" }
}

/// "auto" = the notched display, else the main one; "main" = whichever has the menu bar;
/// anything else is a display's name.
typealias DisplayChoice = String

struct RGBA: Codable, Equatable {
    var r, g, b, a: Double

    init(_ color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? .white
        r = c.redComponent; g = c.greenComponent; b = c.blueComponent; a = c.alphaComponent
    }

    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

// MARK: - The settings

final class Settings: ObservableObject, @unchecked Sendable {
    static let shared = Settings()

    // General
    @Published var showMenuBarIcon: Bool = Settings.load("showMenuBarIcon", true) { didSet { save("showMenuBarIcon", showMenuBarIcon) } }
    @Published var display: DisplayChoice = Settings.load("display", "auto") { didSet { save("display", display) } }
    @Published var source: SourcePreference = Settings.load("source", .automatic) { didSet { save("source", source) } }

    // Behaviour
    @Published var openTrigger: OpenTrigger = Settings.load("openTrigger", .hover) { didSet { save("openTrigger", openTrigger) } }
    @Published var hoverDelay: Double = Settings.load("hoverDelay", 0.0) { didSet { save("hoverDelay", hoverDelay) } }
    @Published var closeDelay: Double = Settings.load("closeDelay", 0.25) { didSet { save("closeDelay", closeDelay) } }
    @Published var peekEnabled: Bool = Settings.load("peekEnabled", true) { didSet { save("peekEnabled", peekEnabled) } }
    @Published var peekDuration: Double = Settings.load("peekDuration", 3.0) { didSet { save("peekDuration", peekDuration) } }
    @Published var haptics: Bool = Settings.load("haptics", true) { didSet { save("haptics", haptics) } }
    @Published var hideWhenIdle: Bool = Settings.load("hideWhenIdle", true) { didSet { save("hideWhenIdle", hideWhenIdle) } }
    @Published var coverOpensApp: Bool = Settings.load("coverOpensApp", true) { didSet { save("coverOpensApp", coverOpensApp) } }

    // Appearance
    @Published var accentMode: AccentMode = Settings.load("accentMode", .artwork) { didSet { save("accentMode", accentMode) } }
    @Published var customAccent: RGBA = Settings.load("customAccent", RGBA(.systemPink)) { didSet { save("customAccent", customAccent) } }
    @Published var glow: Bool = Settings.load("glow", true) { didSet { save("glow", glow) } }
    @Published var glowStrength: Double = Settings.load("glowStrength", 1.0) { didSet { save("glowStrength", glowStrength) } }
    @Published var size: IslandSize = Settings.load("size", .regular) { didSet { save("size", size) } }
    @Published var roundness: Double = Settings.load("roundness", 1.0) { didSet { save("roundness", roundness) } }
    @Published var textStyle: TextStyle = Settings.load("textStyle", .standard) { didSet { save("textStyle", textStyle) } }
    @Published var animationSpeed: AnimationSpeed = Settings.load("animationSpeed", .normal) { didSet { save("animationSpeed", animationSpeed) } }
    @Published var bounce: Double = Settings.load("bounce", 0.58) { didSet { save("bounce", bounce) } }
    /// On screens without a notch, the island's width as a percent of the screen width.
    @Published var pillWidthPercent: Double = Settings.load("pillWidthPercent", 12.0) { didSet { save("pillWidthPercent", pillWidthPercent) } }
    @Published var islandStyle: IslandStyle = Settings.load("islandStyle", .glass) { didSet { save("islandStyle", islandStyle) } }
    @Published var glassTint: Bool = Settings.load("glassTint", true) { didSet { save("glassTint", glassTint) } }
    @Published var glassDarkness: Double = Settings.load("glassDarkness", 0.3) { didSet { save("glassDarkness", glassDarkness) } }
    @Published var border: Bool = Settings.load("border", true) { didSet { save("border", border) } }
    @Published var shadowStrength: Double = Settings.load("shadowStrength", 1.0) { didSet { save("shadowStrength", shadowStrength) } }
    @Published var coverRoundness: Double = Settings.load("coverRoundness", 1.0) { didSet { save("coverRoundness", coverRoundness) } }

    // What shows
    @Published var collapsedCover: Bool = Settings.load("collapsedCover", true) { didSet { save("collapsedCover", collapsedCover) } }
    @Published var collapsedBars: Bool = Settings.load("collapsedBars", true) { didSet { save("collapsedBars", collapsedBars) } }
    @Published var expandedBars: Bool = Settings.load("expandedBars", true) { didSet { save("expandedBars", expandedBars) } }
    @Published var barsColor: BarsColor = Settings.load("barsColor", .accent) { didSet { save("barsColor", barsColor) } }
    @Published var showProgress: Bool = Settings.load("showProgress", true) { didSet { save("showProgress", showProgress) } }
    @Published var showTimes: Bool = Settings.load("showTimes", true) { didSet { save("showTimes", showTimes) } }
    @Published var showSource: Bool = Settings.load("showSource", true) { didSet { save("showSource", showSource) } }
    @Published var showVolume: Bool = Settings.load("showVolume", false) { didSet { save("showVolume", showVolume) } }
    @Published var volumeTarget: VolumeTarget = Settings.load("volumeTarget", .app) { didSet { save("volumeTarget", volumeTarget) } }
    @Published var scrollVolume: Bool = Settings.load("scrollVolume", true) { didSet { save("scrollVolume", scrollVolume) } }

    /// Presets you saved yourself.
    @Published var userPresets: [Preset] = Settings.load("userPresets", []) { didSet { save("userPresets", userPresets) } }

    func resetAll() {
        showVolume = false
        volumeTarget = .app
        scrollVolume = true
        islandStyle = .glass
        glassTint = true
        glassDarkness = 0.3
        border = true
        shadowStrength = 1.0
        coverRoundness = 1.0
        showMenuBarIcon = true
        display = "auto"
        source = .automatic
        openTrigger = .hover
        hoverDelay = 0.0
        closeDelay = 0.25
        peekEnabled = true
        peekDuration = 3.0
        haptics = true
        hideWhenIdle = true
        coverOpensApp = true
        accentMode = .artwork
        customAccent = RGBA(.systemPink)
        glow = true
        glowStrength = 1.0
        size = .regular
        roundness = 1.0
        textStyle = .standard
        animationSpeed = .normal
        bounce = 0.58
        pillWidthPercent = 12.0
        collapsedCover = true
        collapsedBars = true
        expandedBars = true
        barsColor = .accent
        showProgress = true
        showTimes = true
        showSource = true
    }

    private static func load<T: Codable>(_ key: String, _ fallback: T) -> T {
        guard let data = UserDefaults.standard.data(forKey: key),
              let value = try? JSONDecoder().decode(T.self, from: data) else { return fallback }
        return value
    }

    private func save<T: Codable>(_ key: String, _ value: T) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    // Derived values the island uses.

    var openSpring: Animation {
        .spring(response: 0.44 * animationSpeed.factor, dampingFraction: 1 - bounce * 0.45)
    }

    var closeSpring: Animation {
        .spring(response: 0.36 * animationSpeed.factor, dampingFraction: 0.9)
    }

    func accent(artwork: NSColor) -> NSColor {
        switch accentMode {
        case .artwork: artwork
        case .white: .white
        case .custom: customAccent.nsColor
        }
    }
}
