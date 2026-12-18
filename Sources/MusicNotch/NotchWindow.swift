import AppKit
import Combine
import SwiftUI

enum IslandMode {
    case collapsed  // art + bars beside the camera
    case peek       // a song just changed: briefly show its name under the notch
    case expanded   // full player
}

/// Sizes shared by the window (hit-testing) and the SwiftUI view (drawing). Reads Settings.
enum Layout {
    static let margin: CGFloat = 30  // room around the island for its shadow
    private static var settings: Settings { .shared }

    static var scale: CGFloat { settings.size.scale }
    static var bigArt: CGFloat { 64 * scale }

    /// Whether the island's screen has a real camera notch. Without one there's no dead band to skip.
    static var hasCamera = false
    /// Without a notch, the island floats just below the top edge as its own capsule instead of
    /// pretending to be a notch (fake notches on notchless screens look wrong).
    static var floating: Bool { !hasCamera }
    static let floatGap: CGFloat = 4

    /// Where the open player's content starts: below the camera on a notched Mac, near the top otherwise.
    static func contentTop(_ notchHeight: CGFloat) -> CGFloat { hasCamera ? notchHeight + 6 : padding }
    /// Floating panels use one margin all the way round, so the cover sits evenly in its corner.
    static var padding: CGFloat { floating ? 18 : 22 }
    static let barsWidth: CGFloat = 18

    static func wing(notchHeight h: CGFloat) -> CGFloat { h + 6 }

    static func showsWings(hasTrack: Bool) -> Bool {
        hasTrack && (settings.collapsedCover || settings.collapsedBars)
    }

    /// `top` is the concave shoulder where a notch meets the bezel (none when floating),
    /// `cap` the convex top corners of a floating island, `bottom` the bottom corners.
    static func radii(_ mode: IslandMode, height: CGFloat = 24) -> (top: CGFloat, bottom: CGFloat, cap: CGFloat) {
        if floating {
            switch mode {
            case .collapsed: return (0, height / 2, height / 2)  // a capsule
            case .peek: return (0, 16 * settings.roundness, height / 2)
            case .expanded: return (0, 30 * settings.roundness, 24 * settings.roundness)
            }
        }
        switch mode {
        case .collapsed: return (6, 10, 0)
        case .peek: return (8, 16 * settings.roundness, 0)
        case .expanded: return (14, 32 * settings.roundness, 0)
        }
    }

    /// Height of the open player below the notch strip.
    static var expandedBodyHeight: CGFloat {
        bigArt + (settings.showProgress ? 26 : 0) + 2 + 38 + (settings.showVolume ? 26 : 0) + 10
    }

    static func size(_ mode: IslandMode, notch: CGSize, hasTrack: Bool) -> CGSize {
        let top = radii(mode).top
        let wings = showsWings(hasTrack: hasTrack) ? 2 * wing(notchHeight: notch.height) : 0
        switch mode {
        case .collapsed:
            return CGSize(width: notch.width + wings + 2 * top, height: notch.height)
        case .peek:
            return CGSize(width: notch.width + wings + 90 + 2 * top, height: notch.height + 30)
        case .expanded:
            return CGSize(width: max(410 * scale, notch.width + 150) + 2 * top,
                          height: contentTop(notch.height) + expandedBodyHeight)
        }
    }

    /// The biggest the island can get with any setting, so the window never needs resizing mid-animation.
    static func windowSize(notch: CGSize) -> CGSize {
        let w = max(410 * IslandSize.large.scale, notch.width + 150) + 28
        let h = notch.height + 6 + 64 * IslandSize.large.scale + 26 + 2 + 38 + 26 + 10
        return CGSize(width: w + 2 * margin, height: h + margin)
    }
}

@MainActor
final class NotchState: ObservableObject {
    @Published var mode: IslandMode = .collapsed
    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published var hasNotch = false
    var isExpanded: Bool { mode == .expanded }

    init(mode: IslandMode = .collapsed) { self.mode = mode }
}

final class NotchPanel: NSPanel {
    // A nonactivating panel can still take keyboard focus when clicked.
    override var canBecomeKey: Bool { false }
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
    private let settings = Settings.shared
    private var monitors: [Any] = []
    private var screen: NSScreen?
    private var bag: Set<AnyCancellable> = []
    private var openWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?
    /// Dev aid for screenshots; lets go by itself after a few seconds so it can't get stuck.
    private var pinExpanded = CommandLine.arguments.contains("--pin-expanded")
    /// Where the island is centred. The screen's middle, unless menu bar icons are in the way.
    private var centerX: CGFloat = 0
    private var menuBarTimer: Timer?
    /// True while a fullscreen app or video fills the island's screen; the island stays away.
    private var hiddenForFullscreen = false

    init(player: NowPlayingModel) {
        self.player = player
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 3)  // above the menu bar
        // No .fullScreenAuxiliary: stay out of the way of fullscreen videos and apps.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true  // clicks pass through until the island opens
        panel.contentView = FirstMouseHostingView(rootView: NotchView(player: player, state: state))

        reposition()
        if !hiddenForFullscreen { panel.orderFrontRegardless() }

        if pinExpanded {
            setMode(.expanded)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                self?.pinExpanded = false
                self?.setMode(.collapsed)
            }
        }

        // Mouse monitors need no special permission (only key monitoring does).
        let moved: (NSEvent) -> Void = { [weak self] _ in self?.mouseMoved() }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: moved) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: {
            moved($0); return $0
        }) { monitors.append(l) }
        // Scroll over the open island to change volume. Wheel or fingers up = louder,
        // whatever the natural-scrolling setting.
        if let sc = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in
            guard let self, self.settings.scrollVolume, self.state.isExpanded else { return e }
            let raw = e.isDirectionInvertedFromDevice ? -e.scrollingDeltaY : e.scrollingDeltaY
            let step = e.hasPreciseScrollingDeltas ? 0.004 : 0.04
            self.player.setVolume(self.player.volume + raw * step)
            return nil
        }) { monitors.append(sc) }
        // Global clicks land outside the open island (or on the closed one, which passes clicks through).
        if let c = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            self?.globalClick(e)
        }) { monitors.append(c) }

        player.$trackChangeID.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.peek() }
            .store(in: &bag)
        // Any setting can change size or placement; re-place after the new value lands.
        settings.objectWillChange.receive(on: RunLoop.main)
            .sink { [weak self] in self?.reposition() }
            .store(in: &bag)
        player.$track.map { $0 != nil }.removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.reposition() }
            .store(in: &bag)

        // Menu bar icons come and go with apps (and with the space they get), so keep checking.
        // Listing windows is cheap, and nothing moves unless the icons actually did.
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.activeSpaceDidChangeNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    MainActor.assumeIsolated { self?.reposition() }
                }
            }
        }
        let timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
        timer.tolerance = 3
        menuBarTimer = timer
    }

    func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        switch settings.display {
        case "auto": return screens.first { $0.safeAreaInsets.top > 0 } ?? screens.first
        case "main": return screens.first
        default: return screens.first { $0.localizedName == settings.display } ?? screens.first
        }
    }

    func reposition() {
        guard let target = targetScreen() else { return }
        screen = target
        let notched = target.safeAreaInsets.top > 0
        Layout.hasCamera = notched
        var notch = Self.notchSize(of: target, widthPercent: settings.pillWidthPercent)
        if state.hasNotch != notched { state.hasNotch = notched }

        // A real notch has nothing beside it to collide with. A drawn island does: keep the
        // closed one off the menu bar icons (centred whenever they leave room).
        var center = target.frame.midX
        if !notched, let iconsStart = Self.menuBarIconsMinX(on: target) {
            let fit = Self.fit(center: center, notchWidth: notch.width,
                               extra: Layout.size(.collapsed, notch: CGSize(width: 0, height: notch.height),
                                                  hasTrack: player.track != nil).width,
                               limit: iconsStart - 6)
            notch.width = fit.notchWidth
            center = fit.center
        }
        if state.notchSize != notch { state.notchSize = notch }
        centerX = center

        let size = Layout.windowSize(notch: notch)
        let x = min(max(center - size.width / 2, target.frame.minX), target.frame.maxX - size.width)
        let frame = CGRect(x: x, y: target.frame.maxY - size.height, width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        centerX = frame.midX  // the island is drawn in the middle of its window

        let fullscreen = Self.hasFullscreenWindow(on: target)
        if fullscreen != hiddenForFullscreen {
            hiddenForFullscreen = fullscreen
            if fullscreen {
                setMode(.collapsed)
                panel.orderOut(nil)
            } else {
                panel.orderFrontRegardless()
            }
        }
    }

    /// Keeps the closed island dead centre, narrowing its middle so it ends before `limit`.
    /// Only when even no middle won't clear the icons does it step left, just far enough, so it
    /// never covers one (like the green camera indicator during a call). Back to centre once
    /// there's room again. `extra` is its width with no middle.
    nonisolated static func fit(center: CGFloat, notchWidth: CGFloat, extra: CGFloat, limit: CGFloat)
        -> (center: CGFloat, notchWidth: CGFloat) {
        let room = 2 * (limit - center) - extra  // widest middle that still clears `limit`
        if room >= notchWidth { return (center, notchWidth) }
        if room >= 0 { return (center, room) }
        return (limit - extra / 2, 0)
    }

    /// Left edge of the menu bar icons (status items) on a screen, in AppKit coordinates.
    /// Window bounds need no Screen Recording permission, only titles would.
    /// Whether an app window covers the whole screen, menu bar strip included: a fullscreen
    /// app or video. Ordinary (even zoomed) windows stop below the menu bar.
    static func hasFullscreenWindow(on screen: NSScreen) -> Bool {
        guard let primary = NSScreen.screens.first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]]
        else { return false }
        // Window bounds are in top-left-origin coordinates measured from the primary screen.
        let f = screen.frame
        let target = CGRect(x: f.minX, y: primary.frame.maxY - f.maxY, width: f.width, height: f.height)
        let ownPID = Int(ProcessInfo.processInfo.processIdentifier)
        return list.contains { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? Int) != ownPID,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let rect = CGRect(dictionaryRepresentation: b as CFDictionary)
            else { return false }
            return rect.insetBy(dx: -1, dy: -1).contains(target)
        }
    }

    static func menuBarIconsMinX(on screen: NSScreen) -> CGFloat? {
        guard let primary = NSScreen.screens.first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        let ownPID = Int(ProcessInfo.processInfo.processIdentifier)
        // The menu bar strip of this screen, in window-list coordinates (origin top-left of the primary screen).
        let top = primary.frame.maxY - screen.frame.maxY
        let barHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
        var minX: CGFloat?
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == statusLevel,
                  (w[kCGWindowOwnerPID as String] as? Int) != ownPID,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"]
            else { continue }
            let r = CGRect(x: x, y: y, width: width, height: height)
            // Icons sit in the strip, on the right-hand part of this screen.
            guard r.minY >= top - 1, r.maxY <= top + barHeight + 1, r.height < 50,
                  r.minX >= screen.frame.minX + screen.frame.width * 0.3, r.maxX <= screen.frame.maxX + 1
            else { continue }
            minX = min(minX ?? r.minX, r.minX)
        }
        return minX
    }

    static func notchSize(of screen: NSScreen, widthPercent: Double) -> CGSize {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            return CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
        }
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        // A share of the screen, so it looks the same size on a laptop and on an ultrawide.
        let width = max(0, screen.frame.width * widthPercent / 100)
        // Floating: a capsule sitting inside the menu bar with a small gap above and below.
        return CGSize(width: width, height: max(menuBar, 24) - 2 * Layout.floatGap)
    }

    /// The on-screen rect the island occupies in a mode (AppKit coordinates, origin bottom-left).
    private func islandRect(_ mode: IslandMode) -> CGRect {
        guard let screen else { return .zero }
        let size = Layout.size(mode, notch: state.notchSize, hasTrack: player.track != nil)
        let gap = Layout.floating ? Layout.floatGap : 0
        return CGRect(x: centerX - size.width / 2, y: screen.frame.maxY - gap - size.height,
                      width: size.width, height: size.height)
    }

    /// Where the closed island reacts. A little taller so slamming the cursor into the top edge counts.
    private var hotRect: CGRect {
        var r = islandRect(state.mode == .peek ? .peek : .collapsed).insetBy(dx: -4, dy: 0)
        r.size.height += 2 + (Layout.floating ? Layout.floatGap : 0)  // up to the very top edge
        return r
    }

    private func mouseMoved() {
        if pinExpanded || hiddenForFullscreen { return }
        let mouse = NSEvent.mouseLocation
        if state.isExpanded {
            if islandRect(.expanded).insetBy(dx: -2, dy: -2).contains(mouse) {
                collapseWork?.cancel(); collapseWork = nil
            } else if settings.closeDelay < 0.01 {
                setMode(.collapsed)  // no delay set: close the moment the cursor leaves
            } else if collapseWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    self?.collapseWork = nil
                    self?.setMode(.collapsed)
                }
                collapseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + settings.closeDelay, execute: work)
            }
        } else if settings.openTrigger == .hover {
            if hotRect.contains(mouse) {
                guard openWork == nil else { return }
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.openWork = nil
                    if self.hotRect.contains(NSEvent.mouseLocation) { self.setMode(.expanded) }
                }
                openWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + settings.hoverDelay, execute: work)
            } else {
                openWork?.cancel(); openWork = nil
            }
        }
    }

    private func globalClick(_ event: NSEvent) {
        if hiddenForFullscreen { return }
        if state.mode == .expanded {
            pinExpanded = false
            setMode(.collapsed)
        } else if settings.openTrigger == .click, event.type == .leftMouseDown,
                  hotRect.contains(NSEvent.mouseLocation) {
            setMode(.expanded)
        }
    }

    private func peek() {
        guard settings.peekEnabled, state.mode == .collapsed, player.track != nil else { return }
        setMode(.peek)
        peekWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state.mode == .peek else { return }
            self.setMode(.collapsed)
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.peekDuration, execute: work)
    }

    func collapse() { setMode(.collapsed) }

    private func setMode(_ mode: IslandMode) {
        guard state.mode != mode else { return }
        if mode == .expanded {
            peekWork?.cancel()
            if settings.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            player.refresh()
        }
        withAnimation(mode == .collapsed ? settings.closeSpring : settings.openSpring) {
            state.mode = mode
        }
        panel.ignoresMouseEvents = mode != .expanded
    }
}
