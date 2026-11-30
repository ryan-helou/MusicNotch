import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    var player: NowPlayingModel?
    private var window: NSWindow?

    func show() {
        if window == nil, let player {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 720),
                             styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Music Notch"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView(player: player))
            w.setContentSize(NSSize(width: 900, height: 720))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - Root

private enum Tab: String, CaseIterable, Identifiable {
    case presets, look, feel, content, general
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .presets: "square.stack.3d.up"
        case .look: "paintbrush.pointed"
        case .feel: "hand.tap"
        case .content: "square.grid.2x2"
        case .general: "gearshape"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var player: NowPlayingModel
    @ObservedObject private var settings = Settings.shared
    @AppStorage("settingsTab") private var tab: Tab = .presets
    @State private var previewMode: IslandMode = .expanded

    private var accent: Color { Color(nsColor: settings.accent(artwork: player.accent)) }

    var body: some View {
        ZStack {
            Backdrop(image: player.artwork, accent: accent, dim: 0.5)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                HeroPreview(player: player, mode: $previewMode)
                PillPicker(selection: $tab, options: Tab.allCases.map { ($0, $0.title, $0.icon) }, large: true)
                ScrollView {
                    tabContent
                        .padding(.bottom, 24)
                        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: tab)
                }
                .scrollIndicators(.never)
            }
            .padding(.horizontal, 22)
            .padding(.top, 4)
        }
        .overlay(alignment: .bottom) { undoToast }
        .frame(minWidth: 900, minHeight: 720)
        .tint(accent)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var tabContent: some View {
        switch tab {
        case .presets: presets
        case .look: look
        case .feel: feel
        case .content: contentTab
        case .general: general
        }
    }

    // MARK: Presets

    @State private var undo: (name: String, values: SettingsSnapshot)?
    @State private var undoWork: DispatchWorkItem?
    @State private var naming = false
    @State private var newName = ""
    @State private var renaming: Preset?
    @State private var renameText = ""

    private var presets: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Text("A preset decides every look, feel and content option at once. Pick one, then tweak anything.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                GlassButton("Save current", icon: "plus") { newName = ""; naming = true }
            }
            .padding(.horizontal, 4)

            sectionTitle("Built in")
            presetGrid(BuiltInPresets.all)

            sectionTitle("Yours")
            if settings.userPresets.isEmpty {
                EmptyPresetTile { newName = ""; naming = true }
            } else {
                presetGrid(settings.userPresets)
            }
        }
        .alert("Save current setup", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") {
                withAnimation(.spring(response: 0.4)) {
                    settings.saveCurrent(named: newName, accent: settings.accent(artwork: player.accent))
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves every look, feel and content option so you can switch back to it any time.")
        }
        .alert("Rename preset", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") { if let r = renaming { settings.rename(r, to: renameText) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.55))
            .textCase(.uppercase)
            .tracking(0.6)
            .padding(.leading, 4)
            .padding(.bottom, -6)
    }

    private func presetGrid(_ items: [Preset]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
            ForEach(items) { p in
                PresetTile(preset: p, active: settings.isActive(p), artwork: player.artwork) { pick(p) }
                    .contextMenu {
                        if !p.builtIn {
                            Button("Update with current settings") { settings.updateUserPreset(p) }
                            Button("Rename…") { renameText = p.name; renaming = p }
                            Divider()
                            Button("Delete", role: .destructive) { withAnimation { settings.delete(p) } }
                        }
                    }
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
    }

    private func pick(_ p: Preset) {
        let before = settings.snapshot()
        guard before != p.values else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
            settings.apply(p)
            undo = (p.name, before)
        }
        undoWork?.cancel()
        let work = DispatchWorkItem { withAnimation(.easeOut(duration: 0.25)) { undo = nil } }
        undoWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    private var undoToast: some View {
        Group {
            if let undo {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
                    Text("Switched to \(undo.name)").font(.system(size: 13, weight: .medium))
                    Button("Undo") {
                        withAnimation(.spring(response: 0.4)) { settings.restore(undo.values); self.undo = nil }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
                }
                .padding(.horizontal, 18).frame(height: 40)
                .glassSurface(radius: 20, tint: .black.opacity(0.2))
                .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
                .padding(.bottom, 22)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // MARK: Look

    private var look: some View {
        Columns {
            GlassCard("Style", icon: "drop") {
                PillPicker(selection: $settings.islandStyle,
                           options: [(.solid, "Solid", "circle.fill"), (.glass, "Glass", "drop.halffull")])
                if settings.islandStyle == .glass {
                    ToggleRow("Tint with accent color", isOn: $settings.glassTint)
                    SliderRow("Darkness", value: $settings.glassDarkness, in: 0...0.85, format: percent)
                }
                ToggleRow("Edge highlight", isOn: $settings.border)
                SliderRow("Shadow", value: $settings.shadowStrength, in: 0...2, format: percent)
            }
            GlassCard("Color", icon: "paintpalette") {
                AccentSwatches(player: player)
                ToggleRow("Glow behind the player", isOn: $settings.glow)
                if settings.glow {
                    SliderRow("Glow strength", value: $settings.glowStrength, in: 0.2...2.5, format: percent)
                }
            }
        } right: {
            GlassCard("Shape", icon: "square.on.circle") {
                PillPicker(selection: $settings.size, options: IslandSize.allCases.map { ($0, $0.label, nil) })
                SliderRow("Island corners", value: $settings.roundness, in: 0.3...1.6, format: percent)
                SliderRow("Cover corners", value: $settings.coverRoundness, in: 0...1.6, format: percent)
                if !(NSScreen.screens.contains { $0.safeAreaInsets.top > 0 }) {
                    SliderRow("Island width", value: $settings.pillWidthPercent, in: 0...25,
                              format: { $0 < 0.5 ? "Just cover + bars" : "\(Int($0.rounded()))% of screen" })
                }
            }
            GlassCard("Font", icon: "textformat") {
                HStack(spacing: 8) {
                    ForEach(TextStyle.allCases) { style in
                        FontTile(style: style, selected: settings.textStyle == style) {
                            withAnimation(.spring(response: 0.3)) { settings.textStyle = style }
                        }
                    }
                }
            }
        }
    }

    // MARK: Feel

    private var feel: some View {
        Columns {
            GlassCard("Opening", icon: "cursorarrow.rays") {
                PillPicker(selection: $settings.openTrigger,
                           options: [(.hover, "Hover", "cursorarrow"), (.click, "Click", "cursorarrow.click")])
                if settings.openTrigger == .hover {
                    SliderRow("Hover delay", value: $settings.hoverDelay, in: 0...1, format: seconds)
                }
                SliderRow("Close delay", value: $settings.closeDelay, in: 0...1.5, format: seconds)
                ToggleRow("Haptic tap on open", caption: "On Force Touch trackpads", isOn: $settings.haptics)
            }
        } right: {
            GlassCard("Motion", icon: "wind") {
                PillPicker(selection: $settings.animationSpeed,
                           options: AnimationSpeed.allCases.map { ($0, $0.label, nil) })
                SliderRow("Bounce", value: $settings.bounce, in: 0...1,
                          format: { $0 < 0.05 ? "None" : "\(Int($0 * 100))%" })
            }
            GlassCard("Song changes", icon: "music.note.list") {
                ToggleRow("Peek the new song's name", isOn: $settings.peekEnabled)
                if settings.peekEnabled {
                    SliderRow("Show for", value: $settings.peekDuration, in: 1...8,
                              format: { String(format: "%.1fs", $0) })
                }
            }
        }
    }

    // MARK: Content

    private var contentTab: some View {
        Columns {
            GlassCard("Closed island", icon: "capsule") {
                ToggleRow("Album cover", isOn: $settings.collapsedCover)
                ToggleRow("Equalizer", isOn: $settings.collapsedBars)
            }
            GlassCard("Equalizer color", icon: "waveform") {
                PillPicker(selection: $settings.barsColor,
                           options: [(.accent, "Accent", nil), (.white, "White", nil)])
            }
            GlassCard("Volume", icon: "speaker.wave.2") {
                PillPicker(selection: $settings.volumeTarget,
                           options: VolumeTarget.allCases.map { ($0, $0.label, nil) })
                ToggleRow("Scroll on the island to change it", isOn: $settings.scrollVolume)
            }
            GlassCard("When nothing plays", icon: "moon.zzz") {
                ToggleRow("Hide the island", isOn: $settings.hideWhenIdle)
            }
        } right: {
            GlassCard("Open player", icon: "rectangle.expand.vertical") {
                ToggleRow("Equalizer", isOn: $settings.expandedBars)
                ToggleRow("Progress bar", caption: "Drag it to seek", isOn: $settings.showProgress)
                if settings.showProgress {
                    ToggleRow("Times", isOn: $settings.showTimes)
                }
                ToggleRow("Source app", caption: "Spotify or Music", isOn: $settings.showSource)
                ToggleRow("Volume slider", caption: "Click the speaker to mute", isOn: $settings.showVolume)
                ToggleRow("Click cover to open the app", isOn: $settings.coverOpensApp)
            }
        }
    }

    // MARK: General

    private var general: some View {
        Columns {
            GlassCard("App", icon: "app.badge") {
                LaunchAtLoginRow()
                ToggleRow("Menu bar icon", caption: "Hidden? Open the app again to get here",
                          isOn: $settings.showMenuBarIcon)
                UpdatesRow()
            }
            GlassCard("Music source", icon: "music.note") {
                PillPicker(selection: $settings.source,
                           options: [(.automatic, "Auto", nil), (.spotify, "Spotify", nil), (.music, "Music", nil)])
            }
            GlassCard("Display", icon: "display") {
                Picker("Show on", selection: $settings.display) {
                    Text("Automatic").tag("auto")
                    Text("Main display").tag("main")
                    ForEach(NSScreen.screens, id: \.localizedName) { Text($0.localizedName).tag($0.localizedName) }
                }
                .font(.system(size: 13))
            }
        } right: {
            GlassCard("Add to playlist", icon: "text.badge.plus") {
                PlaylistSettings()
            }
            GlassCard("About", icon: "info.circle") {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Music Notch").font(.system(size: 15, weight: .semibold))
                        Text("Version \(Updater.shared.version)")
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    }
                    Spacer()
                    GlassButton("Check for updates", icon: "arrow.down.circle") { Updater.shared.checkForUpdates() }
                }
                Link(destination: URL(string: "https://github.com/ryan-helou/MusicNotch")!) {
                    Label("github.com/ryan-helou/MusicNotch", systemImage: "arrow.up.right.square")
                        .font(.system(size: 12.5))
                }
                HStack {
                    GlassButton("Reset everything", icon: "arrow.counterclockwise") {
                        withAnimation { settings.resetAll() }
                    }
                    GlassButton("Quit", icon: "power") { NSApp.terminate(nil) }
                }
            }
        }
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    private func seconds(_ v: Double) -> String { v < 0.01 ? "Instant" : String(format: "%.2fs", v) }
}

// MARK: - Glass building blocks

/// Blurred album art behind everything, so every glass card has colour to frost.
private struct Backdrop: View {
    let image: NSImage?
    let accent: Color
    var dim: Double

    var body: some View {
        // Everything sits in an overlay so the fill image can never make the layout bigger.
        Color.black
            .overlay {
                ZStack {
                    if let image {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                            .scaleEffect(1.4)
                            .blur(radius: 60)
                            .saturation(1.4)
                            .transition(.opacity)
                    }
                    Circle().fill(accent.opacity(0.55)).frame(width: 420).blur(radius: 120).offset(x: -260, y: -200)
                    Circle().fill(Color.purple.opacity(0.35)).frame(width: 380).blur(radius: 130).offset(x: 300, y: 240)
                    Color.black.opacity(dim)
                }
            }
            .animation(.easeInOut(duration: 0.8), value: image)
            .clipped()
    }
}

extension View {
    /// The frosted card look: Liquid Glass on macOS 26, a material before.
    @ViewBuilder func glassSurface(radius: CGFloat, tint: Color = .clear) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular.tint(tint), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.05)],
                                                           startPoint: .topLeading, endPoint: .bottomTrailing)))
        }
    }
}

private struct GlassCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    init(_ title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title; self.icon = icon; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
                .textCase(.uppercase)
                .tracking(0.6)
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(radius: 22, tint: .black.opacity(0.12))
    }
}

/// Two masonry columns of cards.
private struct Columns<L: View, R: View>: View {
    @ViewBuilder let left: L
    @ViewBuilder let right: R

    init(@ViewBuilder left: () -> L, @ViewBuilder right: () -> R) {
        self.left = left(); self.right = right()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 14) { left }
            VStack(spacing: 14) { right }
        }
    }
}

private struct ToggleRow: View {
    let title: String
    var caption: String?
    @Binding var isOn: Bool

    init(_ title: String, caption: String? = nil, isOn: Binding<Bool>) {
        self.title = title; self.caption = caption; _isOn = isOn
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let caption {
                    Text(caption).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn.animation(.spring(response: 0.3, dampingFraction: 0.8)))
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { isOn.toggle() } }
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, format: @escaping (Double) -> String) {
        self.title = title; _value = value; self.range = range; self.format = format
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(title).font(.system(size: 13, weight: .medium))
                Spacer()
                Text(format(value))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.5))
            }
            Slider(value: $value, in: range).controlSize(.small)
        }
    }
}

/// A row of capsules with a sliding glass highlight on the chosen one.
private struct PillPicker<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String, String?)]
    var large = false
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.0) { value, label, icon in
                let selected = value == selection
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) { selection = value }
                } label: {
                    HStack(spacing: 6) {
                        if let icon { Image(systemName: icon).font(.system(size: large ? 12 : 11, weight: .semibold)) }
                        Text(label).font(.system(size: large ? 13 : 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.6))
                    .padding(.horizontal, large ? 16 : 10)
                    .frame(maxWidth: large ? nil : .infinity)
                    .frame(height: large ? 34 : 30)
                    .background {
                        if selected {
                            Capsule().fill(.white.opacity(0.2))
                                .overlay(Capsule().strokeBorder(.white.opacity(0.25)))
                                .matchedGeometryEffect(id: "pill", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(.black.opacity(0.25)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.08)))
        .fixedSize(horizontal: large, vertical: false)
    }
}

private struct GlassButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    init(_ title: String, icon: String, action: @escaping () -> Void) {
        self.title = title; self.icon = icon; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .padding(.horizontal, 14).frame(height: 32)
                .background(Capsule().fill(.white.opacity(0.12)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Cover, white, a row of colours, and a picker for anything else.
private struct AccentSwatches: View {
    @ObservedObject var player: NowPlayingModel
    @ObservedObject private var settings = Settings.shared
    private let presets: [NSColor] = [.systemPink, .systemRed, .systemOrange, .systemYellow, .systemGreen,
                                      .systemMint, .systemCyan, .systemBlue, .systemIndigo, .systemPurple]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                swatch(selected: settings.accentMode == .artwork, help: "From the album cover") {
                    settings.accentMode = .artwork
                } fill: {
                    if let art = player.artwork { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill) }
                    else { AngularGradient(colors: [.pink, .orange, .yellow, .green, .blue, .purple, .pink], center: .center) }
                }
                swatch(selected: settings.accentMode == .white, help: "White") { settings.accentMode = .white } fill: {
                    Color.white
                }
                Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 20)
                ColorPicker("", selection: Binding(
                    get: { Color(nsColor: settings.customAccent.nsColor) },
                    set: { settings.customAccent = RGBA(NSColor($0)); settings.accentMode = .custom }
                ), supportsOpacity: false)
                .labelsHidden()
                .help("Any colour")
            }
            HStack(spacing: 8) {
                ForEach(presets, id: \.self) { color in
                    let rgba = RGBA(color)
                    swatch(selected: settings.accentMode == .custom && settings.customAccent == rgba, help: "") {
                        settings.customAccent = rgba; settings.accentMode = .custom
                    } fill: { Color(nsColor: color) }
                }
            }
        }
    }

    private func swatch<F: View>(selected: Bool, help: String, action: @escaping () -> Void,
                                 @ViewBuilder fill: () -> F) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { action() }
        } label: {
            fill()
                .frame(width: 24, height: 24)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.25)))
                .padding(3)
                .overlay(Circle().strokeBorder(.white, lineWidth: selected ? 2 : 0))
                .scaleEffect(selected ? 1.08 : 1)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct FontTile: View {
    let style: TextStyle
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text("Aa").font(.system(size: 22, weight: .semibold, design: style.design))
                Text(style.label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.55))
            }
            .frame(maxWidth: .infinity).frame(height: 62)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white.opacity(selected ? 0.18 : 0.05)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(selected ? 0.5 : 0.1), lineWidth: selected ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

/// A preset as a card: its colours, a tiny island drawn the way the preset draws it, its name in its font.
private struct PresetTile: View {
    let preset: Preset
    let active: Bool
    let artwork: NSImage?
    let action: () -> Void
    @State private var hovering = false

    private var v: SettingsSnapshot { preset.values }
    private var accent: Color {
        switch v.accentMode {
        case .custom: Color(nsColor: v.customAccent.nsColor)
        case .white: .white
        case .artwork:
            // The swatch's lead colour, unless it's too dark to read on a black island.
            if let c = preset.swatch.first, 0.3 * c.r + 0.59 * c.g + 0.11 * c.b > 0.35 {
                Color(nsColor: c.nsColor)
            } else {
                .white
            }
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .top) {
                    LinearGradient(colors: preset.swatch.map { Color(nsColor: $0.nsColor) },
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    miniIsland.padding(.top, 14)
                }
                .frame(height: 86)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                HStack(alignment: .firstTextBaseline) {
                    Text(preset.name).font(.system(size: 14, weight: .semibold, design: v.textStyle.design))
                    Spacer()
                    if active {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text(preset.blurb)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(10)
            .padding(.bottom, 2)
            .glassSurface(radius: 22, tint: .white.opacity(active ? 0.12 : 0))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(active ? 0.65 : 0), lineWidth: 1.5))
            .scaleEffect(hovering ? 1.025 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.spring(response: 0.3)) { hovering = h } }
        .animation(.spring(response: 0.35), value: active)
    }

    private var miniIsland: some View {
        let shape = Capsule()
        return HStack(spacing: 3) {
            Group {
                if v.accentMode == .artwork, let artwork {
                    Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color.white.opacity(0.75)
                }
            }
            .frame(width: 17, height: 17)
            .clipShape(RoundedRectangle(cornerRadius: 4.5 * v.coverRoundness, style: .continuous))
            .opacity(v.collapsedCover ? 1 : 0)
            Spacer()
            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(v.barsColor == .white ? .white : accent).frame(width: 2.5, height: [8, 13, 6][i])
                }
            }
            .opacity(v.collapsedBars ? 1 : 0)
        }
        .padding(.horizontal, 6)
        .frame(width: v.size == .compact ? 88 : v.size == .large ? 112 : 100, height: 28)
        .background {
            if v.islandStyle == .glass {
                shape.fill(.ultraThinMaterial).overlay(shape.fill(.black.opacity(v.glassDarkness * 0.6)))
            } else {
                shape.fill(.black)
            }
        }
        .overlay(shape.strokeBorder(.white.opacity(v.border ? 0.3 : 0)))
        .shadow(color: accent.opacity(v.glow ? 0.25 * v.glowStrength : 0), radius: 10)
    }
}

private struct EmptyPresetTile: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle").font(.system(size: 18))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Save your current setup").font(.system(size: 13, weight: .semibold))
                    Text("Tweak the other tabs, then save it here to switch back any time.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }
}

private struct LaunchAtLoginRow: View {
    @State private var enabled = SMAppService.mainApp.status == .enabled
    @State private var error: String?

    var body: some View {
        ToggleRow("Launch at login", caption: error, isOn: Binding(get: { enabled }, set: { on in
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
            enabled = SMAppService.mainApp.status == .enabled
        }))
    }
}

private struct UpdatesRow: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        ToggleRow("Update automatically", caption: "Installs new versions when no music is playing",
                  isOn: $updater.automaticallyUpdates)
    }
}

/// Pick where the + button in the open player sends songs, per music app.
private struct PlaylistSettings: View {
    @ObservedObject private var adder = PlaylistAdder.shared
    @ObservedObject private var spotify = PlaylistAdder.shared.spotify
    @State private var showHelp = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("A + button in the open player adds the song to the playlist you pick here.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)

            sectionTitle("Spotify")
            if spotify.isConnected {
                HStack {
                    Text("Connected as \(spotify.accountName ?? "you")").font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Button("Disconnect") { spotify.disconnect() }.buttonStyle(.link).font(.system(size: 12))
                }
                PlaylistPicker(source: .spotify, selection: $adder.spotifyTarget)
            } else {
                TextField("Spotify client ID", text: $spotify.clientID)
                    .textFieldStyle(.roundedBorder).font(.system(size: 12.5, design: .monospaced))
                HStack {
                    GlassButton(spotify.connecting ? "Waiting for browser…" : "Connect Spotify",
                                icon: "link") { spotify.connect() }
                        .disabled(spotify.connecting)
                    Button(showHelp ? "Hide steps" : "How do I get one?") {
                        withAnimation(.snappy) { showHelp.toggle() }
                    }
                    .buttonStyle(.link).font(.system(size: 12))
                }
                if showHelp { help }
            }
            if let error = spotify.lastError {
                Text(error).font(.system(size: 11.5)).foregroundStyle(.orange)
            }

            sectionTitle("Apple Music")
            PlaylistPicker(source: .music, selection: $adder.musicTarget)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 13, weight: .semibold))
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Spotify only lets apps edit playlists through a free developer app of your own (needs Premium):")
            Text("1. Open developer.spotify.com/dashboard and click Create app.")
            Text("2. Any name. Redirect URI: \(SpotifyAuth.redirectURI)")
            Text("3. Tick Web API, save, then copy the Client ID here.")
            HStack {
                Button("Open the dashboard") {
                    NSWorkspace.shared.open(URL(string: "https://developer.spotify.com/dashboard")!)
                }
                Button("Copy redirect URI") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(SpotifyAuth.redirectURI, forType: .string)
                }
            }
            .buttonStyle(.link)
        }
        .font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6))
        .textSelection(.enabled)
    }
}

/// A menu of the playlists you can add to in one app, loaded when shown.
private struct PlaylistPicker: View {
    let source: Source
    @Binding var selection: PlaylistRef?
    @State private var playlists: [PlaylistRef] = []
    @State private var note: String?
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Picker("Playlist", selection: $selection) {
                    Text("None (hide the button)").tag(PlaylistRef?.none)
                    // Keep the saved choice listed even before the list loads.
                    if let s = selection, !playlists.contains(s) { Text(s.name).tag(PlaylistRef?.some(s)) }
                    ForEach(playlists) { Text($0.name).tag(PlaylistRef?.some($0)) }
                }
                .font(.system(size: 13))
                Button { load() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Reload playlists").disabled(loading)
            }
            if let note { Text(note).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.5)) }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard source.isRunning || source == .spotify else {
            note = "Open Music to list its playlists"; return
        }
        loading = true
        Task {
            do {
                playlists = try await PlaylistAdder.shared.playlists(for: source)
                note = playlists.isEmpty ? "No playlists you can add to" : nil
            } catch {
                note = error.localizedDescription
            }
            loading = false
        }
    }
}

// MARK: - Live preview

/// The real island, live, on a fake desktop made from the album art.
private struct HeroPreview: View {
    @ObservedObject var player: NowPlayingModel
    @Binding var mode: IslandMode
    @ObservedObject private var settings = Settings.shared
    @StateObject private var state = NotchState(mode: .expanded)

    var body: some View {
        ZStack(alignment: .top) {
            Backdrop(image: player.artwork, accent: Color(nsColor: settings.accent(artwork: player.accent)), dim: 0.05)
            Rectangle().fill(.black.opacity(0.2)).frame(height: state.notchSize.height)
            NotchView(player: player, state: state)
                .allowsHitTesting(false)
        }
        .frame(height: 250)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.14)))
        .overlay(alignment: .bottomTrailing) {
            PillPicker(selection: $mode, options: [(.collapsed, "Closed", nil), (.peek, "Peek", nil),
                                                   (.expanded, "Open", nil)])
                .frame(width: 260)
                .glassSurface(radius: 20)
                .padding(12)
        }
        .overlay(alignment: .bottomLeading) {
            Label("Live preview", systemImage: "eye")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal, 10).frame(height: 26)
                .glassSurface(radius: 13)
                .padding(14)
        }
        .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
        .onAppear(perform: syncNotch)
        .onReceive(settings.objectWillChange) { DispatchQueue.main.async(execute: syncNotch) }
        .onChange(of: mode) {
            withAnimation(mode == .collapsed ? settings.closeSpring : settings.openSpring) { state.mode = mode }
        }
    }

    private func syncNotch() {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
        guard let screen else { return }
        state.notchSize = NotchWindowController.notchSize(of: screen, widthPercent: settings.pillWidthPercent)
        state.hasNotch = screen.safeAreaInsets.top > 0
        Layout.hasCamera = state.hasNotch
    }
}
