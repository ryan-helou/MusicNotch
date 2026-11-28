import AppKit
import SwiftUI

/// Sizes shared by the window (hit-testing) and the SwiftUI view (drawing).
enum Layout {
    static let collapsedTopRadius: CGFloat = 6
    static let collapsedBottomRadius: CGFloat = 10
    static let expandedTopRadius: CGFloat = 14
    static let expandedBottomRadius: CGFloat = 30
    static let expandedBodyWidth: CGFloat = 390
    static let expandedExtraHeight: CGFloat = 150
    static let margin: CGFloat = 24  // room around the island for its shadow

    static func wing(notchHeight h: CGFloat) -> CGFloat { h + 6 }

    static func collapsedSize(notch: CGSize, hasTrack: Bool) -> CGSize {
        let wings = hasTrack ? 2 * wing(notchHeight: notch.height) : 0
        return CGSize(width: notch.width + wings + 2 * collapsedTopRadius, height: notch.height)
    }

    static func expandedSize(notch: CGSize) -> CGSize {
        CGSize(width: max(expandedBodyWidth, notch.width + 120) + 2 * expandedTopRadius,
               height: notch.height + expandedExtraHeight)
    }
}

@MainActor
final class NotchState: ObservableObject {
    @Published var isExpanded = false
    @Published var notchSize = CGSize(width: 185, height: 32)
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
    private let pinExpanded = CommandLine.arguments.contains("--pin-expanded")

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
        if pinExpanded { setExpanded(true) }

        // Mouse-moved monitors need no special permission (only key monitoring does).
        let handler: (NSEvent) -> Void = { [weak self] _ in self?.mouseMoved() }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: {
            handler($0); return $0
        }) { monitors.append(l) }
    }

    /// The built-in display has the notch; fall back to the main screen on Macs without one.
    func reposition() {
        let target = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
        guard let target else { return }
        screen = target
        state.notchSize = Self.notchSize(of: target)

        let expanded = Layout.expandedSize(notch: state.notchSize)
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

    /// The on-screen rect the island occupies right now (AppKit coordinates, origin bottom-left).
    private func islandRect(expanded: Bool) -> CGRect {
        guard let screen else { return .zero }
        let size = expanded ? Layout.expandedSize(notch: state.notchSize)
                            : Layout.collapsedSize(notch: state.notchSize, hasTrack: player.track != nil)
        return CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    private func mouseMoved() {
        if pinExpanded { return }
        let mouse = NSEvent.mouseLocation
        if state.isExpanded {
            if !islandRect(expanded: true).insetBy(dx: -8, dy: -8).contains(mouse) { setExpanded(false) }
        } else {
            // A little extra height so slamming the cursor into the top edge still counts.
            var hot = islandRect(expanded: false).insetBy(dx: -4, dy: 0)
            hot.size.height += 2
            if hot.contains(mouse) { setExpanded(true) }
        }
    }

    private func setExpanded(_ expanded: Bool) {
        guard state.isExpanded != expanded else { return }
        state.isExpanded = expanded
        panel.ignoresMouseEvents = !expanded
        if expanded { player.refresh() }
    }
}
