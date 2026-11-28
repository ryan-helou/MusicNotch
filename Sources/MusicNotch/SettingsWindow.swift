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
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 600),
                             styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Music Notch"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView(player: player))
            w.setContentSize(NSSize(width: 780, height: 600))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private enum Pane: String, CaseIterable, Identifiable {
    case general, behavior, appearance, player, about
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .general: "gearshape"
        case .behavior: "cursorarrow.motionlines"
        case .appearance: "paintpalette"
        case .player: "play.rectangle"
        case .about: "info.circle"
        }
    }
    var showsPreview: Bool { self == .appearance || self == .player || self == .behavior }
}

struct SettingsView: View {
    @ObservedObject var player: NowPlayingModel
    @ObservedObject private var settings = Settings.shared
    @State private var pane: Pane = .appearance

    var body: some View {
        HStack(spacing: 0) {
            List(Pane.allCases, selection: $pane) { pane in
                Label(pane.title, systemImage: pane.icon).tag(pane)
            }
            .listStyle(.sidebar)
            .frame(width: 190)
            .padding(.top, 28)

            Divider()

            VStack(spacing: 0) {
                if pane.showsPreview {
                    IslandPreview(player: player)
                        .padding([.horizontal, .top], 20)
                        .padding(.top, 18)
                }
                Form { content }
                    .formStyle(.grouped)
                    .scrollContentBackground(.hidden)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 780, minHeight: 600)
        .ignoresSafeArea(.container, edges: .top)
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .general: general
        case .behavior: behavior
        case .appearance: appearance
        case .player: playerPane
        case .about: about
        }
    }

    // MARK: General

    @ViewBuilder private var general: some View {
        Section {
            LaunchAtLoginToggle()
            Toggle("Show menu bar icon", isOn: $settings.showMenuBarIcon)
        } footer: {
            Text("With the icon hidden, open Music Notch again from Applications to get back here.")
        }
        Section("Display") {
            Picker("Show the island on", selection: $settings.display) {
                Text("Automatic (notch, else main)").tag("auto")
                Text("Main display").tag("main")
                Divider()
                ForEach(NSScreen.screens, id: \.localizedName) { screen in
                    Text(screen.localizedName).tag(screen.localizedName)
                }
            }
        }
        Section("Music") {
            Picker("Source", selection: $settings.source) {
                ForEach(SourcePreference.allCases) { Text($0.label).tag($0) }
            }
        }
    }

    // MARK: Behavior

    @ViewBuilder private var behavior: some View {
        Section("Opening") {
            Picker("Open the island on", selection: $settings.openTrigger) {
                ForEach(OpenTrigger.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            if settings.openTrigger == .hover {
                SliderRow(title: "Hover delay", value: $settings.hoverDelay, range: 0...1, step: 0.05,
                          format: { $0 == 0 ? "Instant" : String(format: "%.2fs", $0) })
            }
            SliderRow(title: "Close delay", value: $settings.closeDelay, range: 0...1.5, step: 0.05,
                      format: { $0 == 0 ? "Instant" : String(format: "%.2fs", $0) })
            Toggle("Haptic feedback on open", isOn: $settings.haptics)
        }
        Section("Song changes") {
            Toggle("Peek the new song's name", isOn: $settings.peekEnabled)
            if settings.peekEnabled {
                SliderRow(title: "Peek for", value: $settings.peekDuration, range: 1...8, step: 0.5,
                          format: { String(format: "%.1fs", $0) })
            }
        }
        Section {
            Toggle("Hide the island when nothing is playing", isOn: $settings.hideWhenIdle)
            Toggle("Clicking the cover opens the music app", isOn: $settings.coverOpensApp)
        }
    }

    // MARK: Appearance

    @ViewBuilder private var appearance: some View {
        Section("Color") {
            Picker("Accent", selection: $settings.accentMode) {
                ForEach(AccentMode.allCases) { Text($0.label).tag($0) }
            }
            if settings.accentMode == .custom {
                ColorPicker("Custom color", selection: Binding(
                    get: { Color(nsColor: settings.customAccent.nsColor) },
                    set: { settings.customAccent = RGBA(NSColor($0)) }
                ), supportsOpacity: false)
            }
            Toggle("Glow behind the player", isOn: $settings.glow)
            if settings.glow {
                SliderRow(title: "Glow strength", value: $settings.glowStrength, range: 0.2...2.5, step: 0.1,
                          format: { "\(Int($0 * 100))%" })
            }
        }
        Section("Shape") {
            Picker("Size", selection: $settings.size) {
                ForEach(IslandSize.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            SliderRow(title: "Corner roundness", value: $settings.roundness, range: 0.3...1.6, step: 0.05,
                      format: { "\(Int($0 * 100))%" })
            if !(NSScreen.screens.contains { $0.safeAreaInsets.top > 0 }) {
                SliderRow(title: "Island width (no notch)", value: $settings.pillWidth, range: 120...320,
                          step: 5, format: { "\(Int($0)) pt" })
            }
        }
        Section("Text") {
            Picker("Font", selection: $settings.textStyle) {
                ForEach(TextStyle.allCases) { Text($0.label).tag($0) }
            }
        }
        Section("Motion") {
            Picker("Animation speed", selection: $settings.animationSpeed) {
                ForEach(AnimationSpeed.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            SliderRow(title: "Bounce", value: $settings.bounce, range: 0...1, step: 0.05,
                      format: { $0 < 0.05 ? "None" : "\(Int($0 * 100))%" })
        }
    }

    // MARK: Player

    @ViewBuilder private var playerPane: some View {
        Section("Closed island") {
            Toggle("Album cover", isOn: $settings.collapsedCover)
            Toggle("Equalizer bars", isOn: $settings.collapsedBars)
        }
        Section("Open player") {
            Toggle("Equalizer bars", isOn: $settings.expandedBars)
            Toggle("Progress bar", isOn: $settings.showProgress)
            if settings.showProgress {
                Toggle("Elapsed and total time", isOn: $settings.showTimes)
            }
            Toggle("Source app (Spotify / Music)", isOn: $settings.showSource)
        }
        Section {
            Picker("Equalizer color", selection: $settings.barsColor) {
                ForEach(BarsColor.allCases) { Text($0.label).tag($0) }
            }
        }
    }

    // MARK: About

    @ViewBuilder private var about: some View {
        Section {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Music Notch").font(.title2.weight(.semibold))
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            Link("github.com/ryan-helou/MusicNotch",
                 destination: URL(string: "https://github.com/ryan-helou/MusicNotch")!)
        }
        Section {
            Button("Reset all settings", role: .destructive) { settings.resetAll() }
            Button("Quit Music Notch") { NSApp.terminate(nil) }
        }
    }
}

/// A labelled slider with its value shown on the right.
private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 20)
            Slider(value: $value, in: range, step: step).frame(width: 220)
            Text(format(value))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .trailing)
        }
    }
}

private struct LaunchAtLoginToggle: View {
    @State private var enabled = SMAppService.mainApp.status == .enabled
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Launch at login", isOn: Binding(get: { enabled }, set: { on in
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    error = nil
                } catch {
                    self.error = error.localizedDescription
                }
                enabled = SMAppService.mainApp.status == .enabled
            }))
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
    }
}

/// A live copy of the island on a fake desktop, so every change shows up as you make it.
private struct IslandPreview: View {
    @ObservedObject var player: NowPlayingModel
    @ObservedObject private var settings = Settings.shared
    @StateObject private var state = NotchState(mode: .expanded)
    @State private var shown: IslandMode = .expanded

    var body: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.36),
                                        Color(red: 0.42, green: 0.27, blue: 0.45)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().fill(.black.opacity(0.25)).frame(height: state.notchSize.height)
                NotchView(player: player, state: state)
                    .allowsHitTesting(false)
            }
            .frame(height: 230)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.08)))

            Picker("Preview", selection: $shown) {
                Text("Closed").tag(IslandMode.collapsed)
                Text("Song change").tag(IslandMode.peek)
                Text("Open").tag(IslandMode.expanded)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 300)
        }
        .onAppear(perform: syncNotch)
        .onReceive(settings.objectWillChange) { DispatchQueue.main.async(execute: syncNotch) }
        .onChange(of: shown) {
            withAnimation(shown == .collapsed ? settings.closeSpring : settings.openSpring) {
                state.mode = shown
            }
        }
    }

    private func syncNotch() {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
        if let screen {
            state.notchSize = NotchWindowController.notchSize(of: screen, pillWidth: settings.pillWidth)
        }
    }
}
