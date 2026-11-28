import AppKit

/// A complete setup: every look, feel and content option decided at once.
struct Preset: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var blurb: String
    var swatch: [RGBA]
    var values: SettingsSnapshot
    var builtIn = false
}

private func rgb(_ r: Double, _ g: Double, _ b: Double) -> RGBA {
    RGBA(NSColor(srgbRed: r, green: g, blue: b, alpha: 1))
}

/// Starts from the defaults, then decides the rest, so every field is set explicitly.
private func preset(_ id: String, _ name: String, _ blurb: String, _ swatch: [RGBA],
                    _ build: (inout SettingsSnapshot) -> Void) -> Preset {
    var v = SettingsSnapshot()
    build(&v)
    return Preset(id: id, name: name, blurb: blurb, swatch: swatch, values: v, builtIn: true)
}

enum BuiltInPresets {
    static let all: [Preset] = [
        preset("classic", "Classic", "Black, like the hardware. Cover-coloured accents.",
               [rgb(0.02, 0.02, 0.03), rgb(0.2, 0.2, 0.22)]) { v in
            v.islandStyle = .solid; v.border = false; v.accentMode = .artwork
            v.glow = true; v.glowStrength = 1; v.size = .regular; v.textStyle = .standard
        },
        preset("glass", "Glass", "Frosted Liquid Glass tinted by the cover.",
               [rgb(0.85, 0.88, 0.95), rgb(0.45, 0.5, 0.6)]) { v in
            v.islandStyle = .glass; v.glassTint = true; v.glassDarkness = 0.3; v.border = true
            v.glowStrength = 0.8; v.roundness = 1.1
        },
        preset("aurora", "Aurora", "Thin glass, big glow, rounded type.",
               [rgb(0.3, 0.9, 0.7), rgb(0.5, 0.3, 1)]) { v in
            v.islandStyle = .glass; v.glassTint = true; v.glassDarkness = 0.15; v.border = true
            v.glow = true; v.glowStrength = 2.2; v.textStyle = .rounded; v.bounce = 0.7
            v.roundness = 1.2; v.peekDuration = 4
        },
        preset("minimal", "Minimal", "Small, white, nothing extra.",
               [rgb(0.93, 0.93, 0.94), rgb(0.68, 0.68, 0.7)]) { v in
            v.islandStyle = .solid; v.accentMode = .white; v.glow = false; v.border = false
            v.size = .compact; v.collapsedBars = false; v.expandedBars = false
            v.showSource = false; v.showTimes = false; v.animationSpeed = .snappy
            v.bounce = 0.2; v.roundness = 0.8; v.peekDuration = 2
        },
        preset("neon", "Neon", "Electric cyan, monospaced, snappy.",
               [rgb(0.2, 0.95, 0.85), rgb(1, 0.2, 0.7)]) { v in
            v.islandStyle = .solid; v.accentMode = .custom; v.customAccent = rgb(0.2, 0.95, 0.85)
            v.glow = true; v.glowStrength = 2.4; v.border = true; v.textStyle = .mono
            v.animationSpeed = .snappy; v.bounce = 0.45; v.coverRoundness = 0.4; v.roundness = 0.7
        },
        preset("soft", "Soft", "Large, round and slow. Calm glass.",
               [rgb(1, 0.76, 0.72), rgb(0.76, 0.7, 1)]) { v in
            v.islandStyle = .glass; v.glassTint = false; v.glassDarkness = 0.45; v.border = true
            v.textStyle = .rounded; v.roundness = 1.6; v.coverRoundness = 1.5
            v.animationSpeed = .relaxed; v.bounce = 0.8; v.size = .large
        },
        preset("focus", "Focus", "Opens only when you click. No interruptions.",
               [rgb(0.16, 0.2, 0.3), rgb(0.05, 0.06, 0.1)]) { v in
            v.islandStyle = .solid; v.accentMode = .white; v.glow = false; v.border = false
            v.openTrigger = .click; v.peekEnabled = false; v.haptics = false
            v.collapsedBars = false; v.showSource = false; v.hideWhenIdle = true
        },
        preset("party", "Party", "Huge, glowing, bouncy. Every song gets a moment.",
               [rgb(1, 0.35, 0.2), rgb(0.9, 0.1, 0.8)]) { v in
            v.islandStyle = .glass; v.glassTint = true; v.glassDarkness = 0.1; v.border = true
            v.glow = true; v.glowStrength = 2.5; v.size = .large; v.bounce = 1
            v.animationSpeed = .snappy; v.peekDuration = 5; v.shadowStrength = 1.6
        },
        preset("studio", "Studio", "Warm amber, serif type, unhurried.",
               [rgb(1, 0.68, 0.25), rgb(0.35, 0.18, 0.08)]) { v in
            v.islandStyle = .solid; v.accentMode = .custom; v.customAccent = rgb(1, 0.68, 0.25)
            v.textStyle = .serif; v.animationSpeed = .relaxed; v.bounce = 0.3
            v.glow = true; v.glowStrength = 0.6; v.coverRoundness = 0.6; v.border = true
        },
    ]
}

extension Settings {
    func apply(_ preset: Preset) { restore(preset.values) }

    /// Whether the current setup is exactly this preset (tweak anything and it stops matching).
    func isActive(_ preset: Preset) -> Bool { snapshot() == preset.values }

    func saveCurrent(named name: String, accent: NSColor) {
        let c = accent.usingColorSpace(.sRGB) ?? .white
        let dark = NSColor(srgbRed: c.redComponent * 0.35, green: c.greenComponent * 0.35,
                           blue: c.blueComponent * 0.35, alpha: 1)
        let p = Preset(id: UUID().uuidString, name: name.isEmpty ? "My preset" : name,
                       blurb: "Saved \(Date().formatted(date: .abbreviated, time: .omitted))",
                       swatch: [RGBA(c), RGBA(dark)], values: snapshot())
        userPresets.append(p)
    }

    func updateUserPreset(_ preset: Preset) {
        guard let i = userPresets.firstIndex(where: { $0.id == preset.id }) else { return }
        userPresets[i].values = snapshot()
    }

    func rename(_ preset: Preset, to name: String) {
        guard let i = userPresets.firstIndex(where: { $0.id == preset.id }), !name.isEmpty else { return }
        userPresets[i].name = name
    }

    func delete(_ preset: Preset) { userPresets.removeAll { $0.id == preset.id } }
}
