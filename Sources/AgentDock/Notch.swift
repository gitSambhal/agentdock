import SwiftUI

/// The camera notch, or a drawn one on a screen without a notch.
struct Notch: Equatable {
    var width: CGFloat = 190
    var height: CGFloat = 32
    /// A real notch hides what is behind it.
    var hasCamera = false

    /// The space for the icon and the countdown at each side of the notch.
    static let wing: CGFloat = 44
    /// The space below the card, for the round corners of the shape.
    static let foot: CGFloat = 4
    var openWidth: CGFloat { width + 2 * Self.wing }

    /// The black shape before it opens. A drawn notch hides behind the edge of the screen.
    var closedSize: CGSize { CGSize(width: width, height: hasCamera ? height : 0) }

    /// The size of the black shape around a card.
    func openSize(for card: CGSize) -> CGSize {
        CGSize(width: max(card.width, openWidth), height: height + card.height + Self.foot)
    }
}

/// The notch grows until it holds the card, and it goes back when there is no request.
///
/// The card always has its final layout. Only the black shape in front of it moves, so each frame is cheap.
struct NotchView: View {
    static let closeTime: TimeInterval = 0.34
    @ObservedObject var store: RequestStore
    let notch: Notch
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The size of the black shape now.
    @State private var size: CGSize
    @State private var full = CGSize.zero
    /// From 0 to 1 as the card shows inside the shape.
    @State private var reveal: Double
    @State private var cues = 0

    init(store: RequestStore, notch: Notch, size: CGSize? = nil, reveal: Double = 0) {
        self.store = store
        self.notch = notch
        _size = State(initialValue: size ?? notch.closedSize)
        _reveal = State(initialValue: reveal)
    }

    var body: some View {
        let shape = NotchShape(size: size)
        let tint = Theme.island.accent(store.current?.origin.project ?? "")
        VStack(spacing: 0) {
            NotchBar(store: store, notch: notch).opacity(reveal)
            ScrollView {
                NotchCard(store: store).modifier(OpensSession(store: store))
                    .padding(.bottom, Notch.foot)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            .scaleEffect(reduceMotion ? 1 : 0.86 + 0.14 * reveal, anchor: .top)
            .blur(radius: reduceMotion ? 0 : 8 * (1 - reveal))
            .opacity(reveal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            NotchSurface(store: store, top: notch.height).opacity(reveal).padding([.horizontal, .bottom], -NotchSurface.spare)
        }
        // Black has no visible border with the notch and with the edge of the screen.
        .background { shape.fill(.black).shadow(color: .black.opacity(0.35 * reveal), radius: 9, y: 4) }
        .clipShape(shape)
        .overlay {
            if store.design == .halo, store.current != nil {
                Countdown(store: store) { HaloLight(edge: shape.edge.trim(from: 0.5 - $0 / 2, to: 0.5 + $0 / 2), tint: tint) }
                    .opacity(reveal)
            }
        }
        .overlay {
            KeyframeAnimator(initialValue: NotchCue(), trigger: cues) { cue in
                NotchLight(shape: shape, tint: store.current?.isFinished == true ? Theme.island.done : tint, cue: cue)
            } keyframes: { _ in
                KeyframeTrack(\.spread) {
                    CubicKeyframe(0.12, duration: 0.08)
                    CubicKeyframe(1, duration: 0.55)
                }
                KeyframeTrack(\.glow) {
                    CubicKeyframe(1, duration: 0.12)
                    LinearKeyframe(1, duration: 0.35)
                    CubicKeyframe(0, duration: 0.7)
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resize(to: $0) }
        .padding([.horizontal, .bottom], CardView.margin)
        .onChange(of: store.current?.id) { _, id in
            if id == nil { close() } else { open() }
        }
    }

    /// The panel has the size of the open shape.
    private func resize(to new: CGSize) {
        guard new.width > notch.width, new.height > notch.height, new != full else { return }
        // A smaller panel cuts the shape at once, so only a larger one can have an animation.
        let isSmaller = reveal > 0 && (new.height < size.height || new.width < size.width)
        full = new
        if isSmaller { size = new } else if store.current != nil { open() }
    }

    private func open() {
        guard full != .zero else { return }
        guard !reduceMotion else {
            size = full
            return withAnimation(.easeOut(duration: 0.2)) { reveal = 1 }
        }
        withAnimation(.spring(duration: 0.5, bounce: 0.2)) { size = full }
        withAnimation(.smooth(duration: 0.4).delay(0.1)) { reveal = 1 }
        cues += 1
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.12)) { reveal = 0 }
        withAnimation(reduceMotion ? nil : .smooth(duration: Self.closeTime)) { size = notch.closedSize }
    }
}

/// The card as a part of the notch.
struct NotchCard: View {
    @ObservedObject var store: RequestStore

    var body: some View {
        DesignedCard(store: store)
            .environment(\.isAtNotch, true)
            .environment(\.colorScheme, .dark)
            // There is only a plain color behind the card, so a blur has nothing to show.
            .environment(\.isFlat, true)
    }
}

/// The one background of the notch and the card. It is black beside the camera, and the color of the design comes in below.
struct NotchSurface: View {
    @ObservedObject var store: RequestStore
    /// The height of the notch.
    let top: CGFloat
    /// The shape grows a little past its final size, so the color must be larger than the card at three sides.
    static let spare: CGFloat = 14

    var body: some View {
        let project = store.current?.origin.project ?? ""
        ZStack {
            color(of: project).id(project).transition(.opacity)
        }
        .animation(.smooth(duration: 0.45), value: project)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @ViewBuilder private func color(of project: String) -> some View {
        let theme = Theme(.dark)
        switch store.design {
        case .island: Color.black
        case .aurora: Countdown(store: store) { AuroraLight(Theme.tab(project)).notchMesh(left: $0) }
        case .ticket:
            HStack(spacing: 0) {
                fade(to: theme.body)
                fade(to: Theme.tab(project)).frame(width: TicketCard.stubWidth + Self.spare)
            }
        case .rail:
            fade(to: theme.body).overlay(alignment: .leading) { fade(to: theme.ink, strength: 0.08).frame(width: RailCard.railWidth + Self.spare) }
        case .halo: fade(to: Color(hex: 0x131519))
        default: fade(to: theme.body)
        }
    }

    /// The color grows slowly at both ends, so that the eye finds no line where it starts.
    private func fade(to color: Color, strength: Double = 1) -> some View {
        let stops = (0...8).map { step in
            let x = Double(step) / 8
            return Gradient.Stop(color: color.opacity(strength * x * x * (3 - 2 * x)), location: x * 0.8)
        }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
            .padding(.top, top)
            .background(strength == 1 ? .black : .clear)
    }
}

/// The row beside the camera: what the request is, and the time that is left.
private struct NotchBar: View {
    @ObservedObject var store: RequestStore
    let notch: Notch

    var body: some View {
        HStack(spacing: 0) {
            if let request = store.current {
                let tint = Theme.island.accent(request.origin.project)
                Group {
                    if request.isFinished {
                        SessionIcon(store: store, request: request)
                            .overlay(alignment: .bottomTrailing) {
                                if request.link?.icon != nil {
                                    Image(systemName: "checkmark.circle.fill").font(.system(size: 11, weight: .bold))
                                        .symbolRenderingMode(.palette).foregroundStyle(.black, Theme.island.done)
                                        .background(Circle().fill(.black).padding(-1))
                                        .offset(x: 4, y: 3).allowsHitTesting(false)
                                }
                            }
                    } else {
                        Image(systemName: request.questions.isEmpty ? "hand.raised.fill" : "questionmark.bubble.fill")
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
                .foregroundStyle(request.isFinished ? Theme.island.done : tint)
                .frame(width: Notch.wing)
                Text(notch.hasCamera ? "" : request.origin.project)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1).truncationMode(.middle)
                    .frame(width: notch.width)
                CountdownRing(store: store, theme: .island, tint: tint).frame(width: Notch.wing)
            }
        }
        .frame(height: notch.height)
        .accessibilityHidden(true)
    }
}

struct NotchCue {
    /// The part of the edge that has light, from the center to both ends.
    var spread = 0.0
    var glow = 0.0
}

/// A light that runs along the edge of the shape while the shape grows.
struct NotchLight: View {
    let shape: NotchShape
    let tint: Color
    let cue: NotchCue

    var body: some View {
        shape.edge.trim(from: 0.5 - cue.spread / 2, to: 0.5 + cue.spread / 2)
            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .shadow(color: tint, radius: 5)
            .shadow(color: tint.opacity(0.8), radius: 10)
            .opacity(cue.glow)
            .allowsHitTesting(false)
    }
}

/// A shape at the top center of its area: small curves out at the top and round corners at the bottom.
struct NotchShape: Shape {
    var size: CGSize
    /// The edge without its top line.
    var isOnlyEdge = false

    var edge: NotchShape { NotchShape(size: size, isOnlyEdge: true) }

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(size.width, size.height) }
        set { size = CGSize(width: newValue.first, height: newValue.second) }
    }

    func path(in area: CGRect) -> Path {
        let height = max(0, size.height), top = area.minY, bottom = top + height
        // The corners get rounder as the shape grows.
        let radius = min(10 + max(0, height - 32) * 0.2, 26, height / 2)
        let flare = min(6 + max(0, height - 32) * 0.05, 10, height / 2)
        let left = area.midX - size.width / 2, right = area.midX + size.width / 2
        var path = Path()
        path.move(to: CGPoint(x: left - flare, y: top))
        path.addArc(tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: left, y: bottom), radius: flare)
        path.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: right, y: bottom), radius: radius)
        path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: right, y: top), radius: radius)
        path.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right + flare, y: top), radius: flare)
        path.addLine(to: CGPoint(x: right + flare, y: top))
        if !isOnlyEdge { path.closeSubpath() }
        return path
    }
}
