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
            let view = CardHostingView(rootView: CardView(store: store))
            view.onHover = { [store] in store.hovering = $0 }
            view.sizingOptions = []
            contentView = view
        }
        setFrame(cardFrame(), display: true)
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

    /// The bottom edge stays in place, so the buttons do not move when the card opens.
    private func cardFrame() -> NSRect {
        let content = NSHostingView(rootView: FolderCard(store: store)).fittingSize
        return NSRect(x: place.origin.x, y: place.origin.y, width: FolderCard.width, height: min(content.height, place.maxHeight))
            .insetBy(dx: -CardView.margin, dy: -CardView.margin)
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
    /// The bottom left corner of the card.
    let origin: NSPoint
    let maxHeight: CGFloat
    let isBesideDock: Bool

    @MainActor
    static func current() -> DockPlace {
        let dockScreen = NSScreen.screens.first { $0.visibleFrame.minY > $0.frame.minY }
        guard let screen = dockScreen ?? NSScreen.main ?? NSScreen.screens.first else {
            return DockPlace(origin: .zero, maxHeight: 600, isBesideDock: false)
        }
        return place(screen: screen.frame, visible: screen.visibleFrame, dockWidth: estimatedDockWidth())
    }

    static func place(screen: NSRect, visible: NSRect, dockWidth: CGFloat) -> DockPlace {
        let width = FolderCard.width
        let maxHeight = visible.height - 40
        if visible.minY > screen.minY, (screen.width - dockWidth) / 2 >= width + 20 {
            return DockPlace(origin: NSPoint(x: screen.midX + dockWidth / 2 + 10, y: screen.minY + 10),
                             maxHeight: maxHeight, isBesideDock: true)
        }
        return DockPlace(origin: NSPoint(x: screen.midX - width / 2, y: visible.minY + 10),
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
