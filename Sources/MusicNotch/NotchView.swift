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

struct NotchView: View {
    @ObservedObject var player: NowPlayingModel
    @ObservedObject var state: NotchState

    private var notch: CGSize { state.notchSize }
    private var size: CGSize {
        state.isExpanded ? Layout.expandedSize(notch: notch)
                         : Layout.collapsedSize(notch: notch, hasTrack: player.track != nil)
    }

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(topRadius: state.isExpanded ? Layout.expandedTopRadius : Layout.collapsedTopRadius,
                       bottomRadius: state.isExpanded ? Layout.expandedBottomRadius : Layout.collapsedBottomRadius)
                .fill(.black)
                .shadow(color: .black.opacity(state.isExpanded ? 0.45 : 0), radius: 12, y: 4)

            if state.isExpanded {
                ExpandedContent(player: player, notchHeight: notch.height)
                    .padding(.horizontal, Layout.expandedTopRadius)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            } else if player.track != nil {
                CollapsedContent(player: player, notch: notch)
                    .padding(.horizontal, Layout.collapsedTopRadius)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: state.isExpanded)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: player.track != nil)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Collapsed: art in the left wing, live bars in the right

private struct CollapsedContent: View {
    @ObservedObject var player: NowPlayingModel
    let notch: CGSize

    var body: some View {
        let art = notch.height - 10
        HStack(spacing: 0) {
            Artwork(image: player.artwork, size: art, corner: 5)
                .frame(width: Layout.wing(notchHeight: notch.height), alignment: .center)
            Spacer(minLength: notch.width)
            Bars(isPlaying: player.isPlaying, height: art * 0.6)
                .frame(width: Layout.wing(notchHeight: notch.height), alignment: .center)
        }
        .frame(height: notch.height)
    }
}

// MARK: - Expanded: art, title, progress, controls

private struct ExpandedContent: View {
    @ObservedObject var player: NowPlayingModel
    let notchHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notchHeight)  // the strip hidden behind the camera
            Group {
                if let track = player.track {
                    playing(track)
                } else if player.needsPermission {
                    message("Allow Music Notch to control your music app",
                            action: "Open Automation settings", perform: player.openAutomationSettings)
                } else {
                    message("Nothing playing", detail: "Play something in Spotify or Music")
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
            .frame(maxHeight: .infinity)
        }
        .contextMenu {
            Button("Quit Music Notch") { NSApp.terminate(nil) }
        }
    }

    private func playing(_ track: Track) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                Button(action: player.openSourceApp) {
                    Artwork(image: player.artwork, size: 64, corner: 14)
                }
                .buttonStyle(.plain)
                .help("Open \(player.source?.appName ?? "app")")

                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(track.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                Bars(isPlaying: player.isPlaying, height: 18)
            }

            Progress(player: player, duration: track.duration)

            HStack(spacing: 40) {
                ControlButton(symbol: "backward.fill", size: 18) { player.send(.previous) }
                ControlButton(symbol: player.isPlaying ? "pause.fill" : "play.fill", size: 26) {
                    player.send(.playPause)
                }
                ControlButton(symbol: "forward.fill", size: 18) { player.send(.next) }
            }
        }
    }

    private func message(_ title: String, detail: String? = nil, action: String? = nil,
                         perform: (() -> Void)? = nil) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            if let detail {
                Text(detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
            }
            if let action, let perform {
                Button(action, action: perform).buttonStyle(.borderedProminent).controlSize(.small)
            }
        }
    }
}

private struct Progress: View {
    @ObservedObject var player: NowPlayingModel
    let duration: Double

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let pos = player.position(at: context.date)
            HStack(spacing: 8) {
                Text(Self.format(pos))
                Capsule()
                    .fill(.white.opacity(0.2))
                    .frame(height: 4)
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule().fill(.white)
                                .frame(width: geo.size.width * (duration > 0 ? pos / duration : 0))
                        }
                    }
                Text(Self.format(duration))
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
    }

    static func format(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 36)
                .background(Circle().fill(.white.opacity(hovering ? 0.12 : 0)).frame(width: 40, height: 40))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner).fill(.white.opacity(0.12))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.45))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// Little equalizer bars: they dance while playing and rest flat when paused.
private struct Bars: View {
    let isPlaying: Bool
    let height: CGFloat
    private let phases: [Double] = [0, 1.7, 0.9, 2.6]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(phases.indices, id: \.self) { i in
                    let level = isPlaying ? 0.35 + 0.65 * abs(sin(t * (3.1 + Double(i) * 0.7) + phases[i])) : 0.2
                    Capsule().fill(.white).frame(width: 3, height: max(3, height * level))
                }
            }
            .frame(height: height)
        }
    }
}
