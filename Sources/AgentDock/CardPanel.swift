import AppKit
import SwiftUI

/// A floating panel. It takes the keyboard only while the user types an answer in it.
@MainActor
final class CardPanel: NSPanel {
    private let store: RequestStore
    private var place = DockPlace.current()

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
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        store.onChange = { [weak self] in self?.refresh() }
    }

    private func refresh() {
        guard store.current != nil else {
            orderOut(nil)
            if store.hovering { store.hovering = false }
            return
        }
        if !isVisible {
            place = DockPlace.current()
            let view = CardHostingView(rootView: CardView(
                store: store, detailAlignment: place.isBesideDock ? .trailing : .center))
            view.onHover = { [store] in store.hovering = $0 }
            view.sizingOptions = []
            contentView = view
        }
        setFrame(questionFrame() ?? frame(expanded: store.hovering), display: true)
        // This gives the keyboard back to the app that the user works in.
        if isKeyWindow && !store.progress.typing { orderOut(nil) }
        orderFrontRegardless()
        if store.progress.typing && !isKeyWindow { makeKey() }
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

    /// Questions always go above the Dock, because they are too tall for the space beside it.
    private func questionFrame() -> NSRect? {
        guard let request = store.current, !request.questions.isEmpty else { return nil }
        let content = NSHostingView(rootView: QuestionView(store: store, request: request)).fittingSize
        let width = QuestionView.width + 2 * CardSize.margin
        let height = min(content.height + 2 * CardSize.margin, place.maxHeight)
        return NSRect(x: place.aboveDock.x - width / 2, y: place.aboveDock.y - CardSize.margin, width: width, height: height)
    }

    /// The card keeps its position on the screen when the detail opens above it.
    private func frame(expanded: Bool) -> NSRect {
        let card = place.card.insetBy(dx: -CardSize.margin, dy: -CardSize.margin)
        guard expanded else { return card }
        let width = CardSize.detail.width + 2 * CardSize.margin
        return NSRect(x: place.isBesideDock ? card.maxX - width : card.midX - width / 2, y: card.minY,
                      width: width, height: card.height + CardSize.gap + CardSize.detail.height)
    }
}

private final class CardHostingView: NSHostingView<CardView> {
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

struct DockPlace {
    let card: NSRect
    let isBesideDock: Bool
    /// The middle of the bottom edge for a card above the Dock.
    let aboveDock: NSPoint
    let maxHeight: CGFloat

    @MainActor
    static func current() -> DockPlace {
        let dockScreen = NSScreen.screens.first { $0.visibleFrame.minY > $0.frame.minY }
        guard let screen = dockScreen ?? NSScreen.main ?? NSScreen.screens.first else {
            return DockPlace(card: NSRect(origin: .zero, size: CardSize.card), isBesideDock: false,
                             aboveDock: .zero, maxHeight: 600)
        }
        return place(screen: screen.frame, visible: screen.visibleFrame, dockWidth: estimatedDockWidth())
    }

    static func place(screen: NSRect, visible: NSRect, dockWidth: CGFloat) -> DockPlace {
        let size = CardSize.card
        let dockHeight = visible.minY - screen.minY
        let free = (screen.width - dockWidth) / 2
        let above = NSPoint(x: screen.midX, y: visible.minY + 10)
        let maxHeight = visible.height - 40
        if dockHeight > 0, free >= size.width + 20 {
            let y = screen.minY + max(6, (dockHeight - size.height) / 2)
            return DockPlace(card: NSRect(origin: NSPoint(x: screen.midX + dockWidth / 2 + 10, y: y), size: size),
                             isBesideDock: true, aboveDock: above, maxHeight: maxHeight)
        }
        return DockPlace(card: NSRect(origin: NSPoint(x: above.x - size.width / 2, y: above.y), size: size),
                         isBesideDock: false, aboveDock: above, maxHeight: maxHeight)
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
