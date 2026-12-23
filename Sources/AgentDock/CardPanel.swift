import AppKit
import SwiftUI

/// A floating panel. It takes the keyboard only while the user types an answer in it.
@MainActor
final class CardPanel: NSPanel {
    private let store: RequestStore
    private var place = DockPlace.current(width: 0)
    private var notchPlace = NotchPlace.current()
    private var placedDesign: Design?
    private var placedPosition: Position?
    /// The notch closes after the last request, and the panel then goes away.
    private var isClosing = false

    override var canBecomeKey: Bool { store.progress.typing }
    override var canBecomeMain: Bool { false }

    init(store: RequestStore) {
        self.store = store
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // The card has its own animation, and the one of macOS would zoom the panel at the same time.
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        store.onChange = { [weak self] in self?.refresh() }
        // Another display mode can show or hide the notch.
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func screenChanged() {
        placedPosition = nil
        refresh()
    }

    private func refresh() {
        guard store.current != nil else {
            hide()
            if store.hovering { store.hovering = false }
            return
        }
        isClosing = false
        ignoresMouseEvents = false
        // A new view also starts the animation of the new position.
        if !isVisible || placedPosition != store.position {
            placedDesign = nil
            placedPosition = store.position
            notchPlace = NotchPlace.current()
            let isAtNotch = store.position == .notch
            let view = CardHostingView(rootView: PanelView(store: store, notch: isAtNotch ? notchPlace.notch : nil))
            view.onHover = { [store] in store.hovering = $0 }
            view.sizingOptions = []
            contentView = view
        }
        if placedDesign != store.design {
            place = DockPlace.current(width: store.design.width, isCentered: store.position == .bottom)
            placedDesign = store.design
        }
        setFrame(cardFrame(), display: true)
        // This gives the keyboard back to the app that the user works in.
        if isKeyWindow && !store.progress.typing { orderOut(nil) }
        orderFrontRegardless()
        if store.progress.typing && !isKeyWindow { makeKey() }
    }

    private func hide() {
        guard isVisible, placedPosition == .notch else { return orderOut(nil) }
        guard !isClosing else { return }
        isClosing = true
        ignoresMouseEvents = true
        // This gives the keyboard back before the animation ends.
        if isKeyWindow { orderOut(nil); orderFrontRegardless() }
        DispatchQueue.main.asyncAfter(deadline: .now() + NotchView.closeTime + 0.04) { [weak self] in
            guard let self, self.isClosing else { return }
            self.isClosing = false
            self.orderOut(nil)
        }
    }

    /// The app has no Edit menu, so the panel handles the usual text shortcuts.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let actions: [String: Selector] = [
            "v": #selector(NSText.paste), "c": #selector(NSText.copy(_:)), "x": #selector(NSText.cut),
            "a": #selector(NSText.selectAll), "z": Selector(("undo:")),
        ]
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let action = actions[event.charactersIgnoringModifiers ?? ""], NSApp.sendAction(action, to: nil, from: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// AppKit keeps windows below the menu bar, but the notch is above it.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }

    /// The bottom edge stays in place, so the buttons do not move when the card opens. At the notch, the top edge does.
    private func cardFrame() -> NSRect {
        if store.position == .notch { return notchPlace.frame(for: NSHostingView(rootView: NotchCard(store: store)).fittingSize) }
        let content = NSHostingView(rootView: DesignedCard(store: store)).fittingSize
        return NSRect(x: place.x(for: content.width), y: place.y, width: content.width, height: min(content.height, place.maxHeight))
            .insetBy(dx: -CardView.margin, dy: -CardView.margin)
    }
}

private final class CardHostingView: NSHostingView<PanelView> {
    var onHover: ((Bool) -> Void)?

    // Without this, the first click only reaches the window and not the button.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["card"] != nil }.forEach(removeTrackingArea)
        // SwiftUI's onHover is not reliable in a panel that is never key.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: ["card": true]))
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

/// The card at the Dock or at the notch.
private struct PanelView: View {
    let store: RequestStore
    let notch: Notch?

    var body: some View {
        if let notch { NotchView(store: store, notch: notch) } else { CardView(store: store) }
    }
}

struct NotchPlace {
    let notch: Notch
    /// The center of the notch at the top edge of the screen.
    let top: NSPoint
    let maxHeight: CGFloat

    func frame(for card: NSSize) -> NSRect {
        let open = notch.openSize(for: CGSize(width: card.width, height: min(card.height, maxHeight)))
        let width = open.width + 2 * CardView.margin, height = open.height + CardView.margin
        return NSRect(x: top.x - width / 2, y: top.y - height, width: width, height: height)
    }

    @MainActor
    static func current() -> NotchPlace {
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? screens.first(where: \.isBuiltIn)
                ?? NSScreen.main ?? screens.first else {
            return NotchPlace(notch: Notch(), top: .zero, maxHeight: 600)
        }
        return place(screen: screen.frame, visible: screen.visibleFrame, safeTop: screen.safeAreaInsets.top,
                     left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea)
    }

    /// Some display modes keep the desktop below the camera. The Mac then reports no notch, and the app draws one.
    static func place(screen: NSRect, visible: NSRect, safeTop: CGFloat, left: NSRect?, right: NSRect?) -> NotchPlace {
        var notch = Notch(height: max(24, screen.maxY - visible.maxY))
        var center = screen.midX
        if safeTop > 0, let left, let right, right.minX > left.maxX {
            notch = Notch(width: right.minX - left.maxX, height: safeTop, hasCamera: true)
            center = (left.maxX + right.minX) / 2
        }
        return NotchPlace(notch: notch, top: NSPoint(x: center, y: screen.maxY), maxHeight: visible.height - 40)
    }
}

private extension NSScreen {
    var isBuiltIn: Bool {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
        return CGDisplayIsBuiltin(id) != 0
    }
}

struct DockPlace {
    /// The left edge of the card when it is beside the Dock, or its center when it is above the Dock.
    let anchor: CGFloat
    let y: CGFloat
    let maxHeight: CGFloat
    let isBesideDock: Bool

    func x(for width: CGFloat) -> CGFloat { isBesideDock ? anchor : anchor - width / 2 }

    @MainActor
    static func current(width: CGFloat, isCentered: Bool = false) -> DockPlace {
        let dockScreen = NSScreen.screens.first { $0.visibleFrame.minY > $0.frame.minY }
        guard let screen = dockScreen ?? NSScreen.main ?? NSScreen.screens.first else {
            return DockPlace(anchor: 0, y: 0, maxHeight: 600, isBesideDock: false)
        }
        return place(screen: screen.frame, visible: screen.visibleFrame,
                     dockWidth: isCentered ? .infinity : estimatedDockWidth(), width: width)
    }

    static func place(screen: NSRect, visible: NSRect, dockWidth: CGFloat, width: CGFloat) -> DockPlace {
        let maxHeight = visible.height - 40
        if visible.minY > screen.minY, (screen.width - dockWidth) / 2 >= width + 20 {
            return DockPlace(anchor: screen.midX + dockWidth / 2 + 10, y: screen.minY + 10,
                             maxHeight: maxHeight, isBesideDock: true)
        }
        return DockPlace(anchor: screen.midX, y: visible.minY + 10,
                         maxHeight: maxHeight, isBesideDock: false)
    }

    /// macOS has no public API for the Dock's width, so this counts the tiles and rounds up.
    @MainActor
    private static func estimatedDockWidth() -> CGFloat {
        guard let dock = UserDefaults(suiteName: "com.apple.dock") else { return .infinity }
        func ids(_ key: String) -> [String] {
            (dock.array(forKey: key) ?? []).compactMap {
                (($0 as? [String: Any])?["tile-data"] as? [String: Any])?["bundle-identifier"] as? String
            }
        }
        var apps = Set(ids("persistent-apps") + ["com.apple.finder"])
        if dock.object(forKey: "show-recents") as? Bool ?? true { apps.formUnion(ids("recent-apps")) }
        apps.formUnion(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
        let tiles = apps.count + (dock.array(forKey: "persistent-others")?.count ?? 0) + 1
        let size = dock.object(forKey: "tilesize") as? Double ?? 64
        return CGFloat(tiles) * size * 1.1 + 60
    }
}
