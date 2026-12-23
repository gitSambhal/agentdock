import SwiftUI

/// Pictures of the real sample card for the menu, so that a picture always looks the same as the card.
@MainActor
enum Thumbnail {
    /// The picture has this space around the card, for the shadow of the card.
    static let margin: CGFloat = 24
    private static var images: [String: NSImage] = [:]

    static func card(_ design: Design, isDark: Bool) -> NSImage {
        // Liquid and Island show the ring, with or without the seconds.
        let key = "\(design) \(isDark) \(UserDefaults.standard.bool(forKey: "showsSeconds"))"
        if let image = images[key] { return image }
        let renderer = ImageRenderer(content: DesignedCard(store: .thumbnail(of: design)).fixedSize().padding(margin)
            .environment(\.isFlat, true)
            .environment(\.colorScheme, isDark ? .dark : .light))
        return save(renderer, key)
    }

    /// The open card at the notch, without the round corners. The margin is empty, because this card has no shadow.
    static func notchCard(_ design: Design) -> NSImage {
        let key = "\(design) notch"
        if let image = images[key] { return image }
        let store = RequestStore.thumbnail(of: design, position: .notch)
        return save(ImageRenderer(content: NotchCard(store: store).fixedSize().padding(.bottom, Notch.foot)
            .background { NotchSurface(store: store, top: 0).padding([.horizontal, .bottom], -NotchSurface.spare) }.clipped().padding(margin)), key)
    }

    private static func save(_ renderer: ImageRenderer<some View>, _ key: String) -> NSImage {
        renderer.scale = 1.5
        let image = renderer.nsImage ?? NSImage()
        images[key] = image
        return image
    }
}

/// The picture of a card at another size. The shadow does not count for the layout.
struct CardPicture: View {
    let image: NSImage
    let scale: CGFloat

    static func size(_ image: NSImage) -> CGSize {
        CGSize(width: max(1, image.size.width - 2 * Thumbnail.margin), height: max(1, image.size.height - 2 * Thumbnail.margin))
    }

    var body: some View {
        Image(nsImage: image).resizable().interpolation(.high)
            .frame(width: image.size.width * scale, height: image.size.height * scale)
            .padding(-Thumbnail.margin * scale)
    }
}

/// The desktop behind the pictures.
struct Desktop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LinearGradient(colors: scheme == .dark ? [Color(hex: 0x55677D), Color(hex: 0x2B3644)] : [Color(hex: 0xDCE4EE), Color(hex: 0xA9BACB)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
