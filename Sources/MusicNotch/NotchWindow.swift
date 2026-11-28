import AppKit
import Combine
import SwiftUI

enum IslandMode {
    case collapsed  // art + bars beside the camera
    case peek       // a song just changed: briefly show its name under the notch
    case expanded   // full player, on hover
}

/// Sizes shared by the window (hit-testing) and the SwiftUI view (drawing).
enum Layout {
    static let margin: CGFloat = 30  // room around the island for its shadow

    static func wing(notchHeight h: CGFloat) -> CGFloat { h + 6 }

    static func radii(_ mode: IslandMode) -> (top: CGFloat, bottom: CGFloat) {
        switch mode {
        case .collapsed: (6, 10)
        case .peek: (8, 16)
        case .expanded: (14, 32)
        }
    }

    static func size(_ mode: IslandMode, notch: CGSize, hasTrack: Bool) -> CGSize {
        let top = radii(mode).top
        let wings = hasTrack ? 2 * wing(notchHeight: notch.height) : 0
        switch mode {
        case .collapsed:
            return CGSize(width: notch.width + wings + 2 * top, height: notch.height)
        case .peek:
            return CGSize(width: notch.width + wings + 90 + 2 * top, height: notch.height + 30)
        case .expanded:
            return CGSize(width: max(410, notch.width + 150) + 2 * top, height: notch.height + 172)
        }
    }

    static let openSpring = Animation.spring(response: 0.44, dampingFraction: 0.74)
    static let closeSpring = Animation.spring(response: 0.36, dampingFraction: 0.9)
}

@MainActor
final class NotchState: ObservableObject {
    @Published var mode: IslandMode = .collapsed
    @Published var notchSize = CGSize(width: 185, height: 32)
    var isExpanded: Bool { mode == .expanded }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Lets the first click on a button work even though the panel never activates the app.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class NotchWindowController {
    private let panel: NotchPanel
    private let state = NotchState()
    private let player: NowPlayingModel
    private var monitors: [Any] = []
    private var screen: NSScreen?
    private var bag: Set<AnyCancellable> = []
    private var collapseWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?
    /// Dev aid for screenshots; lets go by itself after a few seconds so it can't get stuck.
    private var pinExpanded = CommandLine.arguments.contains("--pin-expanded")

    init(player: NowPlayingModel) {
        self.player = player
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 3)  // above the menu bar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true  // clicks pass through until you hover the notch
        panel.contentView = FirstMouseHostingView(rootView: NotchView(player: player, state: state))

        reposition()
        panel.orderFrontRegardless()

        // Dev aid: `open -a "Music Notch" --args --pin-expanded` keeps the island open.
        if pinExpanded {
            setMode(.expanded)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                self?.pinExpanded = false
                self?.setMode(.collapsed)
            }
        }

        // Mouse-moved monitors need no special permission (only key monitoring does).
        let handler: (NSEvent) -> Void = { [weak self] _ in self?.mouseMoved() }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: {
            handler($0); return $0
        }) { monitors.append(l) }
        // Clicking anywhere else closes the island right away.
        if let c = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            guard let self, self.state.mode != .collapsed else { return }
            self.pinExpanded = false
            self.setMode(.collapsed)
        }) { monitors.append(c) }

        player.$trackChangeID.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.peek() }
            .store(in: &bag)
    }

    /// The built-in display has the notch; fall back to the main screen on Macs without one.
    func reposition() {
        let target = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
        guard let target else { return }
        screen = target
        state.notchSize = Self.notchSize(of: target)

        let expanded = Layout.size(.expanded, notch: state.notchSize, hasTrack: true)
        let size = CGSize(width: expanded.width + 2 * Layout.margin, height: expanded.height + Layout.margin)
        let frame = target.frame
        panel.setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height,
                              width: size.width, height: size.height), display: true)
    }

    private static func notchSize(of screen: NSScreen) -> CGSize {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            return CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
        }
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        return CGSize(width: 180, height: max(menuBar, 24))
    }

    /// The on-screen rect the island occupies in a mode (AppKit coordinates, origin bottom-left).
    private func islandRect(_ mode: IslandMode) -> CGRect {
        guard let screen else { return .zero }
        let size = Layout.size(mode, notch: state.notchSize, hasTrack: player.track != nil)
        return CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    private func mouseMoved() {
        if pinExpanded { return }
        let mouse = NSEvent.mouseLocation
        if state.isExpanded {
            if islandRect(.expanded).insetBy(dx: -10, dy: -10).contains(mouse) {
                collapseWork?.cancel(); collapseWork = nil
            } else if collapseWork == nil {
                // A short grace period so brushing past the edge doesn't snap it shut.
                let work = DispatchWorkItem { [weak self] in
                    self?.collapseWork = nil
                    self?.setMode(.collapsed)
                }
                collapseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
            }
        } else {
            // A little extra height so slamming the cursor into the top edge still counts.
            var hot = islandRect(state.mode == .peek ? .peek : .collapsed).insetBy(dx: -4, dy: 0)
            hot.size.height += 2
            if hot.contains(mouse) { setMode(.expanded) }
        }
    }

    private func peek() {
        guard state.mode == .collapsed, player.track != nil else { return }
        setMode(.peek)
        peekWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state.mode == .peek else { return }
            self.setMode(.collapsed)
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private func setMode(_ mode: IslandMode) {
        guard state.mode != mode else { return }
        if mode == .expanded {
            peekWork?.cancel()
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            player.refresh()
        }
        withAnimation(mode == .collapsed ? Layout.closeSpring : Layout.openSpring) {
            state.mode = mode
        }
        panel.ignoresMouseEvents = mode != .expanded
    }
}
