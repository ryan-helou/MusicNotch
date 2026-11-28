import AppKit

// MARK: - Snapshots (every look / feel / content option at once)

/// All the options a preset decides. Device things (display, menu bar icon, source, pill width) stay yours.
struct SettingsSnapshot: Codable, Equatable {
    var openTrigger: OpenTrigger = .hover
    var hoverDelay: Double = 0.0
    var closeDelay: Double = 0.25
    var peekEnabled: Bool = true
    var peekDuration: Double = 3.0
    var haptics: Bool = true
    var hideWhenIdle: Bool = true
    var coverOpensApp: Bool = true
    var accentMode: AccentMode = .artwork
    var customAccent: RGBA = RGBA(.systemPink)
    var glow: Bool = true
    var glowStrength: Double = 1.0
    var size: IslandSize = .regular
    var roundness: Double = 1.0
    var textStyle: TextStyle = .standard
    var animationSpeed: AnimationSpeed = .normal
    var bounce: Double = 0.58
    var islandStyle: IslandStyle = .glass
    var glassTint: Bool = true
    var glassDarkness: Double = 0.3
    var border: Bool = true
    var shadowStrength: Double = 1.0
    var coverRoundness: Double = 1.0
    var collapsedCover: Bool = true
    var collapsedBars: Bool = true
    var expandedBars: Bool = true
    var barsColor: BarsColor = .accent
    var showProgress: Bool = true
    var showTimes: Bool = true
    var showSource: Bool = true

    init() {}

    /// Tolerates presets saved by an older version that lack newer options.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try c.decodeIfPresent(OpenTrigger.self, forKey: .openTrigger) { openTrigger = v }
        if let v = try c.decodeIfPresent(Double.self, forKey: .hoverDelay) { hoverDelay = v }
        if let v = try c.decodeIfPresent(Double.self, forKey: .closeDelay) { closeDelay = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .peekEnabled) { peekEnabled = v }
        if let v = try c.decodeIfPresent(Double.self, forKey: .peekDuration) { peekDuration = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .haptics) { haptics = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .hideWhenIdle) { hideWhenIdle = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .coverOpensApp) { coverOpensApp = v }
        if let v = try c.decodeIfPresent(AccentMode.self, forKey: .accentMode) { accentMode = v }
        if let v = try c.decodeIfPresent(RGBA.self, forKey: .customAccent) { customAccent = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .glow) { glow = v }
        if let v = try c.decodeIfPresent(Double.self, forKey: .glowStrength) { glowStrength = v }
        if let v = try c.decodeIfPresent(IslandSize.self, forKey: .size) { size = v }
        if let v = try c.decodeIfPresent(Double.self, forKey: .roundness) { roundness = v }
        if let v = try c.decodeIfPresent(TextStyle.self, forKey: .textStyle) { textStyle = v }
        if let v = try c.decodeIfPresent(AnimationSpeed.self, forKey: .animationSpeed) { animationSpeed = v }
        if let v = try c.decodeIfPresent(Double.self, forKey: .bounce) { bounce = v }
        if let v = try c.decodeIfPresent(IslandStyle.self, forKey: .islandStyle) { islandStyle = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .glassTint) { glassTint = v }
        if let v = try c.decodeIfPresent(Double.self, forKey: .glassDarkness) { glassDarkness = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .border) { border = v }
        if let v = try c.decodeIfPresent(Double.self, forKey: .shadowStrength) { shadowStrength = v }
        if let v = try c.decodeIfPresent(Double.self, forKey: .coverRoundness) { coverRoundness = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .collapsedCover) { collapsedCover = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .collapsedBars) { collapsedBars = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .expandedBars) { expandedBars = v }
        if let v = try c.decodeIfPresent(BarsColor.self, forKey: .barsColor) { barsColor = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .showProgress) { showProgress = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .showTimes) { showTimes = v }
        if let v = try c.decodeIfPresent(Bool.self, forKey: .showSource) { showSource = v }
    }
}

extension Settings {
    func snapshot() -> SettingsSnapshot {
        var s = SettingsSnapshot()
        s.openTrigger = openTrigger
        s.hoverDelay = hoverDelay
        s.closeDelay = closeDelay
        s.peekEnabled = peekEnabled
        s.peekDuration = peekDuration
        s.haptics = haptics
        s.hideWhenIdle = hideWhenIdle
        s.coverOpensApp = coverOpensApp
        s.accentMode = accentMode
        s.customAccent = customAccent
        s.glow = glow
        s.glowStrength = glowStrength
        s.size = size
        s.roundness = roundness
        s.textStyle = textStyle
        s.animationSpeed = animationSpeed
        s.bounce = bounce
        s.islandStyle = islandStyle
        s.glassTint = glassTint
        s.glassDarkness = glassDarkness
        s.border = border
        s.shadowStrength = shadowStrength
        s.coverRoundness = coverRoundness
        s.collapsedCover = collapsedCover
        s.collapsedBars = collapsedBars
        s.expandedBars = expandedBars
        s.barsColor = barsColor
        s.showProgress = showProgress
        s.showTimes = showTimes
        s.showSource = showSource
        return s
    }

    func restore(_ s: SettingsSnapshot) {
        if openTrigger != s.openTrigger { openTrigger = s.openTrigger }
        if hoverDelay != s.hoverDelay { hoverDelay = s.hoverDelay }
        if closeDelay != s.closeDelay { closeDelay = s.closeDelay }
        if peekEnabled != s.peekEnabled { peekEnabled = s.peekEnabled }
        if peekDuration != s.peekDuration { peekDuration = s.peekDuration }
        if haptics != s.haptics { haptics = s.haptics }
        if hideWhenIdle != s.hideWhenIdle { hideWhenIdle = s.hideWhenIdle }
        if coverOpensApp != s.coverOpensApp { coverOpensApp = s.coverOpensApp }
        if accentMode != s.accentMode { accentMode = s.accentMode }
        if customAccent != s.customAccent { customAccent = s.customAccent }
        if glow != s.glow { glow = s.glow }
        if glowStrength != s.glowStrength { glowStrength = s.glowStrength }
        if size != s.size { size = s.size }
        if roundness != s.roundness { roundness = s.roundness }
        if textStyle != s.textStyle { textStyle = s.textStyle }
        if animationSpeed != s.animationSpeed { animationSpeed = s.animationSpeed }
        if bounce != s.bounce { bounce = s.bounce }
        if islandStyle != s.islandStyle { islandStyle = s.islandStyle }
        if glassTint != s.glassTint { glassTint = s.glassTint }
        if glassDarkness != s.glassDarkness { glassDarkness = s.glassDarkness }
        if border != s.border { border = s.border }
        if shadowStrength != s.shadowStrength { shadowStrength = s.shadowStrength }
        if coverRoundness != s.coverRoundness { coverRoundness = s.coverRoundness }
        if collapsedCover != s.collapsedCover { collapsedCover = s.collapsedCover }
        if collapsedBars != s.collapsedBars { collapsedBars = s.collapsedBars }
        if expandedBars != s.expandedBars { expandedBars = s.expandedBars }
        if barsColor != s.barsColor { barsColor = s.barsColor }
        if showProgress != s.showProgress { showProgress = s.showProgress }
        if showTimes != s.showTimes { showTimes = s.showTimes }
        if showSource != s.showSource { showSource = s.showSource }
    }
}
