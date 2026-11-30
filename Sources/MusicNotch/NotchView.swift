import SwiftUI

/// The notch outline: concave flares where it meets the top edge, rounded bottom corners.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + topRadius, y: r.minY + topRadius),
                       control: CGPoint(x: r.minX + topRadius, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + topRadius, y: r.maxY - bottomRadius))
        p.addQuadCurve(to: CGPoint(x: r.minX + topRadius + bottomRadius, y: r.maxY),
                       control: CGPoint(x: r.minX + topRadius, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - topRadius - bottomRadius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - topRadius, y: r.maxY - bottomRadius),
                       control: CGPoint(x: r.maxX - topRadius, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - topRadius, y: r.minY + topRadius))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY),
                       control: CGPoint(x: r.maxX - topRadius, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Fade + blur + a hint of scale: content materialises instead of just appearing.
private struct BlurFade: ViewModifier {
    let amount: CGFloat
    func body(content: Content) -> some View {
        content
            .blur(radius: amount * 10)
            .opacity(1 - amount)
            .scaleEffect(1 - amount * 0.05, anchor: .top)
    }
}

private extension AnyTransition {
    static var blurFade: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: BlurFade(amount: 1), identity: BlurFade(amount: 0))
                .animation(.easeOut(duration: 0.28).delay(0.07)),
            removal: .modifier(active: BlurFade(amount: 1), identity: BlurFade(amount: 0))
                .animation(.easeIn(duration: 0.12))
        )
    }
}

private typealias Metrics = Layout

struct NotchView: View {
    @ObservedObject var player: NowPlayingModel
    @ObservedObject var state: NotchState
    @ObservedObject private var settings = Settings.shared

    private var notch: CGSize { state.notchSize }
    private var mode: IslandMode { state.mode }
    private var hasTrack: Bool { player.track != nil }
    private var size: CGSize { Layout.size(mode, notch: notch, hasTrack: hasTrack) }
    private var top: CGFloat { Layout.radii(mode).top }
    private var accent: Color { Color(nsColor: settings.accent(artwork: player.accent)) }
    private var barsColor: Color { settings.barsColor == .accent ? accent : .white }
    private var showCover: Bool { mode == .expanded || settings.collapsedCover }
    private var showBars: Bool { mode == .expanded ? settings.expandedBars : settings.collapsedBars }
    private var hiddenIdle: Bool { mode == .collapsed && !hasTrack && settings.hideWhenIdle }

    var body: some View {
        ZStack(alignment: .topLeading) {
            background

            Group {
                switch mode {
                case .expanded:
                    ExpandedContent(player: player, notchHeight: notch.height)
                        .padding(.horizontal, top + Metrics.padding)
                case .peek:
                    PeekContent(player: player, notchHeight: notch.height)
                        .padding(.horizontal, top + 16)
                case .collapsed:
                    EmptyView()
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .transition(.blurFade)
            .id(mode)

            // The artwork and bars are single views that glide between their spots,
            // so the cover visibly grows out of the notch instead of cross-fading.
            if hasTrack {
                Artwork(image: player.artwork, size: artFrame.width,
                        corner: (mode == .expanded ? 14 * Layout.scale : 5) * settings.coverRoundness,
                        glow: mode == .expanded && settings.glow ? accent : nil)
                    .scaleEffect(mode == .expanded && !player.isPlaying ? 0.92 : 1)
                    .opacity(showCover ? 1 : 0)
                    .position(x: artFrame.midX, y: artFrame.midY)
                    .onTapGesture { if settings.coverOpensApp { player.openSourceApp() } }
                    .help(mode == .expanded && settings.coverOpensApp ? "Open \(player.source?.appName ?? "app")" : "")

                Bars(isPlaying: player.isPlaying, height: barsCenter.height, color: barsColor)
                    .frame(width: Metrics.barsWidth)
                    .opacity(showBars ? 1 : 0)
                    .position(x: barsCenter.x, y: barsCenter.y)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(settings.openSpring, value: hasTrack)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: player.isPlaying)
        .animation(.easeInOut(duration: 0.6), value: player.accent)
        .opacity(hiddenIdle ? 0 : 1)
        .animation(.easeInOut(duration: 0.3), value: hiddenIdle)
        .fontDesign(settings.textStyle.design)
        .environment(\.colorScheme, .dark)
        .contextMenu {
            Button("Settings…") { SettingsWindowController.shared.show() }
            Divider()
            Button("Quit Music Notch") { NSApp.terminate(nil) }
        }
    }

    /// Glass everywhere except a closed island on a real notch, which must stay black to hide the camera.
    private var usesGlass: Bool {
        settings.islandStyle == .glass && !(mode == .collapsed && state.hasNotch)
    }

    private var background: some View {
        let radii = Layout.radii(mode)
        let shape = NotchShape(topRadius: radii.top, bottomRadius: radii.bottom)
        return ZStack {
            if usesGlass {
                GlassFill(shape: shape, tint: settings.glassTint && hasTrack ? accent : nil)
                shape.fill(.black.opacity(settings.glassDarkness))
            } else {
                shape.fill(.black)
            }
        }
        .overlay {
            // A soft wash of the cover's colour behind the expanded player.
            RadialGradient(colors: [accent.opacity(0.32 * settings.glowStrength),
                                    accent.opacity(0.08 * settings.glowStrength), .clear],
                           center: UnitPoint(x: artFrame.midX / max(size.width, 1),
                                             y: artFrame.midY / max(size.height, 1)),
                           startRadius: 0, endRadius: 260)
                .opacity(mode == .expanded && hasTrack && settings.glow ? 1 : 0)
                .clipShape(shape)
        }
        .overlay {
            // Hairline highlight, brighter at the bottom where light would catch a glass edge.
            shape.stroke(LinearGradient(colors: [.white.opacity(0.02), .white.opacity(usesGlass ? 0.35 : 0.18)],
                                        startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .opacity(settings.border && mode != .collapsed ? 1 : 0)
        }
        .shadow(color: .black.opacity(mode == .collapsed ? 0 : 0.5 * settings.shadowStrength),
                radius: 16, y: 6)
    }

    /// Where the cover sits in each mode, in island coordinates.
    private var artFrame: CGRect {
        let wing = Layout.wing(notchHeight: notch.height)
        switch mode {
        case .collapsed, .peek:
            let a = notch.height - 10
            let inset: CGFloat = mode == .peek ? 10 : 0
            return CGRect(x: top + inset + (wing - a) / 2, y: 5, width: a, height: a)
        case .expanded:
            return CGRect(x: top + Metrics.padding, y: Layout.contentTop(notch.height),
                          width: Metrics.bigArt, height: Metrics.bigArt)
        }
    }

    private var barsCenter: (x: CGFloat, y: CGFloat, height: CGFloat) {
        let wing = Layout.wing(notchHeight: notch.height)
        switch mode {
        case .collapsed, .peek:
            let inset: CGFloat = mode == .peek ? 10 : 0
            return (size.width - top - inset - wing / 2, notch.height / 2, (notch.height - 10) * 0.6)
        case .expanded:
            return (size.width - top - Metrics.padding - Metrics.barsWidth / 2,
                    Layout.contentTop(notch.height) + 16 * Layout.scale, 18 * Layout.scale)
        }
    }
}

// MARK: - Peek: the new song's name, under the notch, for a few seconds

private struct PeekContent: View {
    @ObservedObject var player: NowPlayingModel
    let notchHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)
            if let track = player.track {
                HStack(spacing: 6) {
                    Text(track.title).foregroundStyle(.white).fontWeight(.semibold)
                    Text(track.artist).foregroundStyle(.white.opacity(0.55))
                }
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity)
                .padding(.top, 5)
            }
        }
    }
}

// MARK: - Expanded: title, progress, controls (the cover and bars float above)

private struct ExpandedContent: View {
    @ObservedObject var player: NowPlayingModel
    @ObservedObject private var settings = Settings.shared
    let notchHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: Layout.contentTop(notchHeight))  // skips the camera strip when there is one
            if let track = player.track {
                playing(track)
            } else if player.needsPermission {
                message("Allow Music Notch to control your music app",
                        action: "Open Automation settings", perform: player.openAutomationSettings)
            } else {
                message("Nothing playing", detail: "Play something in Spotify or Music")
            }
        }
    }

    private func playing(_ track: Track) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Color.clear.frame(width: Metrics.bigArt, height: Metrics.bigArt)
                VStack(alignment: .leading, spacing: 3) {
                    Marquee(text: track.title, font: .system(size: 15 * Layout.scale, weight: .semibold),
                            color: .white)
                    Marquee(text: track.artist, font: .system(size: 13 * Layout.scale),
                            color: .white.opacity(0.6))
                    if settings.showSource { SourceLabel(player: player).padding(.top, 3) }
                }
                Color.clear.frame(width: settings.expandedBars ? Metrics.barsWidth : 0)
            }
            .frame(height: Metrics.bigArt)

            if settings.showProgress {
                Scrubber(player: player, duration: track.duration, showTimes: settings.showTimes,
                         accent: Color(nsColor: settings.accent(artwork: player.accent)))
                    .padding(.top, 10)
            }

            HStack(spacing: 34) {
                ControlButton(symbol: "backward.fill", size: 18) { player.send(.previous) }
                ControlButton(symbol: player.isPlaying ? "pause.fill" : "play.fill", size: 26, wide: true) {
                    player.send(.playPause)
                }
                ControlButton(symbol: "forward.fill", size: 18) { player.send(.next) }
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .leading) {
                if let source = player.source { AddToPlaylistButton(track: track, source: source) }
            }
            .overlay(alignment: .trailing) {
                Button { SettingsWindowController.shared.show() } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.35))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .help("Music Notch settings")
            }
            .padding(.top, 2)

            if settings.showVolume {
                VolumeRow(player: player, accent: Color(nsColor: settings.accent(artwork: player.accent)))
                    .padding(.top, 4)
            }
        }
    }

    private func message(_ title: String, detail: String? = nil, action: String? = nil,
                         perform: (() -> Void)? = nil) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "music.note")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.35))
                .padding(.bottom, 4)
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            if let detail {
                Text(detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
            }
            if let action, let perform {
                Button(action, action: perform).buttonStyle(.borderedProminent).controlSize(.small)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 26)
    }
}

/// Adds the playing song to the playlist picked in Settings, or takes it back out when it's
/// already there (the tick). Hidden until a playlist is picked.
private struct AddToPlaylistButton: View {
    let track: Track
    let source: Source
    @ObservedObject private var adder = PlaylistAdder.shared
    @State private var busy = false
    @State private var failure: String?

    var body: some View {
        if let target = adder.target(for: source) {
            let done = adder.isAdded(track, source: source)
            Button {
                guard !busy else { return }
                busy = true; failure = nil
                Task {
                    do { try await adder.toggle(track, source: source) } catch { failure = error.localizedDescription }
                    busy = false
                    if failure != nil {
                        try? await Task.sleep(for: .seconds(3))
                        failure = nil
                    }
                }
            } label: {
                Group {
                    if busy {
                        ProgressView().controlSize(.mini).tint(.white)
                    } else {
                        Image(systemName: failure != nil ? "exclamationmark.circle" : done ? "checkmark.circle.fill" : "plus.circle")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(failure != nil ? .orange : .white.opacity(done ? 0.9 : 0.45))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .help(failure ?? (done ? "In \(target.name). Click to remove" : "Add to \(target.name)"))
            .animation(.snappy, value: done)
            .task(id: target.id + "|" + track.id) { await adder.checkMembership(track, source: source) }
        }
    }
}

private struct SourceLabel: View {
    @ObservedObject var player: NowPlayingModel

    var body: some View {
        if let source = player.source {
            HStack(spacing: 4) {
                if let icon = player.sourceIcon {
                    Image(nsImage: icon).resizable().frame(width: 12, height: 12)
                }
                Text(source.appName)
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.4))
        }
    }
}

/// Progress bar you can click or drag to seek. Thickens and shows a knob on hover.
private struct Scrubber: View {
    @ObservedObject var player: NowPlayingModel
    let duration: Double
    var showTimes = true
    var accent: Color = .white
    @State private var dragFraction: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.isPlaying || dragFraction != nil)) { ctx in
            let pos = dragFraction.map { $0 * duration } ?? player.position(at: ctx.date)
            let fraction = duration > 0 ? pos / duration : 0
            let active = hovering || dragFraction != nil
            HStack(spacing: 10) {
                if showTimes { Text(Self.format(pos)).frame(width: 34, alignment: .trailing) }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.16))
                        Capsule().fill(accent)
                            .frame(width: max(0, geo.size.width * fraction))
                        Circle().fill(.white)
                            .frame(width: 11, height: 11)
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .offset(x: geo.size.width * fraction - 5.5)
                            .scaleEffect(active ? 1 : 0.01)
                            .opacity(active ? 1 : 0)
                    }
                    .frame(height: active ? 6 : 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { dragFraction = min(max($0.location.x / geo.size.width, 0), 1) }
                        .onEnded { _ in
                            if let f = dragFraction { player.seek(to: f * duration) }
                            dragFraction = nil
                        })
                }
                .frame(height: 16)
                if showTimes { Text(Self.format(duration)).frame(width: 34, alignment: .leading) }
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: active)
        }
        .onHover { hovering = $0 }
    }

    static func format(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Shrinks on press and springs back.
private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.82 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

private struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    var wide = false
    let action: () -> Void
    @State private var hovering = false
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace.downUp))
                .symbolEffect(.bounce, value: wide ? 0 : taps)
                .frame(width: wide ? 50 : 42, height: 38)
                .background(Circle().fill(.white.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// One line of text that scrolls when it doesn't fit: rests 2s, glides left, loops.
private struct Marquee: View {
    let text: String
    let font: Font
    let color: Color
    @State private var textWidth: CGFloat = 0
    @State private var start = Date()

    private let gap: CGFloat = 40
    private let speed: Double = 30  // points per second
    private let rest: Double = 2

    var body: some View {
        Text(text).font(font).lineLimit(1).opacity(0)  // sets the line height
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                GeometryReader { geo in
                    let overflow = textWidth > geo.size.width + 1
                    TimelineView(.animation(minimumInterval: 1 / 60, paused: !overflow)) { ctx in
                        let travel = Double(textWidth + gap) / speed
                        let t = ctx.date.timeIntervalSince(start).truncatingRemainder(dividingBy: travel + rest)
                        let x = overflow && t > rest ? -CGFloat((t - rest) * speed) : 0
                        HStack(spacing: gap) {
                            label
                            if overflow { label }
                        }
                        .fixedSize()
                        .offset(x: x)
                    }
                    .frame(width: geo.size.width, alignment: .leading)
                    .mask {
                        LinearGradient(stops: [
                            .init(color: overflow ? .clear : .black, location: 0),
                            .init(color: .black, location: 0.04),
                            .init(color: .black, location: 0.9),
                            .init(color: overflow ? .clear : .black, location: 1),
                        ], startPoint: .leading, endPoint: .trailing)
                    }
                }
                .clipped()
            }
            .background(
                label.fixedSize().hidden().background(GeometryReader { g in
                    Color.clear.preference(key: WidthKey.self, value: g.size.width)
                })
            )
            .onPreferenceChange(WidthKey.self) { textWidth = $0 }
            .onChange(of: text) { start = Date() }
    }

    private var label: some View {
        Text(text).font(font).foregroundStyle(color).lineLimit(1)
    }

    private struct WidthKey: PreferenceKey {
        static let defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }
}

private struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let corner: CGFloat
    let glow: Color?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(.white.opacity(0.12))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .shadow(color: (glow ?? .clear).opacity(0.45), radius: 14, y: 4)
        .animation(.easeInOut(duration: 0.35), value: image)
    }
}

/// Little equalizer bars in the cover's colour: they dance while playing, rest when paused.
private struct Bars: View {
    let isPlaying: Bool
    let height: CGFloat
    let color: Color
    private let phases: [Double] = [0, 1.7, 0.9, 2.6]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(phases.indices, id: \.self) { i in
                    let wave = 0.5 * sin(t * (3.1 + Double(i) * 0.7) + phases[i])
                        + 0.5 * sin(t * (5.3 - Double(i) * 0.4) + phases[i] * 1.3)
                    let level = isPlaying ? 0.3 + 0.7 * abs(wave) : 0.18
                    Capsule().fill(color).frame(width: 3, height: max(3, height * level))
                }
            }
            .frame(height: height)
            .animation(.easeOut(duration: 0.25), value: isPlaying)
        }
    }
}

/// Frosted glass in the island's shape: Liquid Glass on macOS 26, a behind-window blur before.
struct GlassFill<S: Shape>: View {
    let shape: S
    let tint: Color?

    var body: some View {
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(tint.map { Glass.regular.tint($0.opacity(0.35)) } ?? .regular, in: shape)
        } else {
            BehindWindowBlur().clipShape(shape)
                .overlay(shape.fill((tint ?? .clear).opacity(0.18)))
        }
    }
}

struct BehindWindowBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// Speaker, slider, speaker. Click the speaker to mute and click again to restore.
private struct VolumeRow: View {
    @ObservedObject var player: NowPlayingModel
    let accent: Color
    @State private var beforeMute: Double?
    @State private var dragging = false
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if player.volume > 0.01 { beforeMute = player.volume; player.setVolume(0) }
                else { player.setVolume(beforeMute ?? 0.5); beforeMute = nil }
            } label: {
                Image(systemName: player.volume < 0.01 ? "speaker.slash.fill" : "speaker.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 18)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(PressStyle())
            .help(player.volume < 0.01 ? "Unmute" : "Mute")

            GeometryReader { geo in
                let active = dragging || hovering
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.16))
                    Capsule().fill(accent).frame(width: max(0, geo.size.width * player.volume))
                    Circle().fill(.white)
                        .frame(width: 11, height: 11)
                        .shadow(color: .black.opacity(0.4), radius: 2)
                        .offset(x: geo.size.width * player.volume - 5.5)
                        .scaleEffect(active ? 1 : 0.01)
                        .opacity(active ? 1 : 0)
                }
                .frame(height: active ? 6 : 4)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { dragging = true; player.setVolume($0.location.x / geo.size.width) }
                    .onEnded { _ in dragging = false })
                .animation(.spring(response: 0.25, dampingFraction: 0.75), value: active)
            }
            .frame(height: 16)
            .onHover { hovering = $0 }

            Image(systemName: "speaker.wave.3.fill", variableValue: player.volume)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22)
        }
        .foregroundStyle(.white.opacity(0.55))
        .padding(.horizontal, 2)
    }
}
