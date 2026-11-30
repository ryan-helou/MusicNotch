import SwiftUI

/// The notch outline: concave flares where it meets the top edge, rounded bottom corners.
/// Corners are "continuous" like Apple's hardware: the curve eases in over more length than a
/// circular arc would, so there's no visible point where straight edge turns into curve.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    /// Convex top corners, for an island floating below the edge (then `topRadius` is 0).
    var capRadius: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { .init(.init(topRadius, bottomRadius), capRadius) }
        set { topRadius = newValue.first.first; bottomRadius = newValue.first.second; capRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let t = topRadius
        let left = r.minX + t, right = r.maxX - t
        let k: CGFloat = 0.26  // how far the control points sit from the corner (lower = tighter)
        // A continuous corner spends ~1.3x its radius on each side easing into the curve. A
        // full capsule can't, so the corners never take more than half the height or width.
        let halfW = (right - left) / 2, halfH = max(r.height - t, 0) / 2
        let c = min(capRadius * 1.3, halfW, halfH)
        let b = min(bottomRadius * 1.3, halfW, halfH * (c > 0 ? 1 : 2))
        // Round ends need circular quarter arcs (k = 0.45); squarer corners get the softer ease.
        let kc: CGFloat = c >= halfH - 0.5 ? 0.45 : k
        let kb: CGFloat = b >= halfH - 0.5 ? 0.45 : k
        var p = Path()
        if c > 0 {
            p.move(to: CGPoint(x: left, y: r.minY + c))
            p.addCurve(to: CGPoint(x: left + c, y: r.minY),
                       control1: CGPoint(x: left, y: r.minY + c * kc),
                       control2: CGPoint(x: left + c * kc, y: r.minY))
            p.addLine(to: CGPoint(x: right - c, y: r.minY))
            p.addCurve(to: CGPoint(x: right, y: r.minY + c),
                       control1: CGPoint(x: right - c * kc, y: r.minY),
                       control2: CGPoint(x: right, y: r.minY + c * kc))
            p.addLine(to: CGPoint(x: right, y: r.maxY - b))
            p.addCurve(to: CGPoint(x: right - b, y: r.maxY),
                       control1: CGPoint(x: right, y: r.maxY - b * kb),
                       control2: CGPoint(x: right - b * kb, y: r.maxY))
            p.addLine(to: CGPoint(x: left + b, y: r.maxY))
            p.addCurve(to: CGPoint(x: left, y: r.maxY - b),
                       control1: CGPoint(x: left + b * kb, y: r.maxY),
                       control2: CGPoint(x: left, y: r.maxY - b * kb))
            p.closeSubpath()
            return p
        }
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        // Top-left flare: leaves the top edge flat, turns down into the side.
        p.addCurve(to: CGPoint(x: left, y: r.minY + t),
                   control1: CGPoint(x: r.minX + t * 0.62, y: r.minY),
                   control2: CGPoint(x: left, y: r.minY + t * 0.38))
        p.addLine(to: CGPoint(x: left, y: r.maxY - b))
        p.addCurve(to: CGPoint(x: left + b, y: r.maxY),
                   control1: CGPoint(x: left, y: r.maxY - b * kb),
                   control2: CGPoint(x: left + b * kb, y: r.maxY))
        p.addLine(to: CGPoint(x: right - b, y: r.maxY))
        p.addCurve(to: CGPoint(x: right, y: r.maxY - b),
                   control1: CGPoint(x: right - b * kb, y: r.maxY),
                   control2: CGPoint(x: right, y: r.maxY - b * kb))
        p.addLine(to: CGPoint(x: right, y: r.minY + t))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY),
                   control1: CGPoint(x: right, y: r.minY + t * 0.38),
                   control2: CGPoint(x: r.maxX - t * 0.62, y: r.minY))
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
                        corner: (mode == .expanded ? 14 * Layout.scale
                                 : Layout.floating ? artFrame.width / 2 : 5) * settings.coverRoundness,
                        glow: mode == .expanded && settings.glow ? accent : nil,
                        dimmed: mode == .expanded && !player.isPlaying)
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
        .padding(.top, Layout.floating ? Layout.floatGap : 0)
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
        let radii = Layout.radii(mode, height: notch.height)
        let shape = NotchShape(topRadius: radii.top, bottomRadius: radii.bottom, capRadius: radii.cap)
        return ZStack {
            if usesGlass {
                GlassFill(shape: shape, tint: settings.glassTint && hasTrack ? accent : nil)
                shape.fill(.black.opacity(settings.glassDarkness))
            } else {
                shape.fill(.black)
            }
        }
        .overlay {
            // The cover itself, blown up and blurred into a slow-drifting wash of its colours,
            // like Apple Music's player: every song gets its own light. Falls back to a plain
            // radial glow until the artwork has loaded.
            ZStack {
                if let art = player.artwork {
                    AmbientArtwork(image: art, isPlaying: player.isPlaying, size: size)
                        .opacity(0.9 * settings.glowStrength)
                        .transition(.opacity.animation(.easeInOut(duration: 0.6)))
                        .id(ObjectIdentifier(art))
                } else {
                    RadialGradient(colors: [accent.opacity(0.32 * settings.glowStrength),
                                            accent.opacity(0.08 * settings.glowStrength), .clear],
                                   center: UnitPoint(x: artFrame.midX / max(size.width, 1),
                                                     y: artFrame.midY / max(size.height, 1)),
                                   startRadius: 0, endRadius: 260)
                }
                // Keeps white text readable on bright covers.
                LinearGradient(colors: [.black.opacity(0.18), .black.opacity(0.42)], startPoint: .top, endPoint: .bottom)
            }
            .opacity(mode == .expanded && hasTrack && settings.glow ? 1 : 0)
            .clipShape(shape)
            .allowsHitTesting(false)
        }
        .overlay {
            // Hairline highlight, brighter at the bottom where light would catch a glass edge.
            shape.stroke(LinearGradient(colors: [.white.opacity(0.02), .white.opacity(usesGlass ? 0.35 : 0.18)],
                                        startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .opacity(settings.border ? (mode != .collapsed ? 1 : Layout.floating ? 0.6 : 0) : 0)
        }
        .shadow(color: .black.opacity((mode == .collapsed ? (Layout.floating ? 0.25 : 0) : 0.5) * settings.shadowStrength),
                radius: mode == .collapsed ? 4 : 16, y: mode == .collapsed ? 1 : 6)
    }

    /// Where the cover sits in each mode, in island coordinates.
    private var artFrame: CGRect {
        let wing = Layout.wing(notchHeight: notch.height)
        switch mode {
        case .collapsed, .peek:
            // Floating: the cover sits concentric inside the capsule's round end.
            let pad: CGFloat = Layout.floating ? 3 : 5
            let a = notch.height - 2 * pad
            let inset: CGFloat = mode == .peek ? 10 : 0
            let x = Layout.floating ? inset + pad : top + inset + (wing - a) / 2
            return CGRect(x: x, y: pad, width: a, height: a)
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
            if Layout.floating {
                return (size.width - inset - 3 - (notch.height - 6) / 2, notch.height / 2, (notch.height - 6) * 0.6)
            }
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
    var dimmed = false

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
        .overlay(Color.black.opacity(dimmed ? 0.28 : 0))
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        // A hairline inner edge, so dark covers don't melt into a dark island.
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous)
            .strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
        .shadow(color: (glow ?? .clear).opacity(dimmed ? 0.2 : 0.45), radius: 14, y: 4)
        .animation(.easeInOut(duration: 0.3), value: dimmed)
        .animation(.easeInOut(duration: 0.35), value: image)
    }
}

/// The cover, enlarged, blurred and saturated, turning slowly while music plays.
private struct AmbientArtwork: View {
    let image: NSImage
    let isPlaying: Bool
    let size: CGSize

    var body: some View {
        let side = max(size.width, size.height) * 1.5
        // Blur once into a bitmap; only the cheap rotation and offset change per frame.
        let wash = Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            .frame(width: side, height: side)
            .saturation(1.5)
            .blur(radius: 42, opaque: true)
            .drawingGroup()
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !isPlaying)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            wash
                .rotationEffect(.degrees((t * 4).truncatingRemainder(dividingBy: 360)))
                .offset(x: CGFloat(sin(t / 7)) * side * 0.06, y: CGFloat(cos(t / 9)) * side * 0.05)
                .frame(width: size.width, height: size.height)
        }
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
                    let level = isPlaying ? 0.3 + 0.7 * abs(wave) : 0.3
                    // Lit from the top: a lighter tip fading into the colour.
                    Capsule()
                        .fill(color)
                        .overlay(LinearGradient(colors: [.white.opacity(0.45), .clear],
                                                startPoint: .top, endPoint: .bottom).clipShape(Capsule()))
                        .frame(width: 3, height: max(3, height * level))
                }
            }
            .frame(height: height)
            // At rest they dim to a quiet row of short bars, not a "more" button.
            .opacity(isPlaying ? 1 : 0.4)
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
