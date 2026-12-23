import AgentDockShared
import SwiftUI

enum CardSize {
    static let card = CGSize(width: 290, height: 84)
    static let detail = CGSize(width: 440, height: 280)
    static let gap: CGFloat = 8
    /// Space for the shadow around the card.
    static let margin: CGFloat = 14
}

extension Color {
    static let navy = Color(red: 0.11, green: 0.15, blue: 0.28)
    static let navyLight = Color(red: 0.15, green: 0.20, blue: 0.36)
    static let amber = Color(red: 1.0, green: 0.70, blue: 0.28)
    static let sky = Color(red: 0.51, green: 0.65, blue: 1.0)
}

struct CardView: View {
    @ObservedObject var store: RequestStore
    let detailAlignment: HorizontalAlignment

    var body: some View {
        if let request = store.current, !request.questions.isEmpty {
            ScrollView { QuestionView(store: store, request: request) }
                .scrollBounceBehavior(.basedOnSize)
                .background(PanelBackground(radius: 20))
                .padding(CardSize.margin)
                .environment(\.colorScheme, .dark)
        } else if let request = store.current {
            VStack(alignment: detailAlignment, spacing: CardSize.gap) {
                if store.hovering { detail(request) }
                card(request)
            }
            .padding(CardSize.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: Alignment(horizontal: detailAlignment, vertical: .bottom))
            .environment(\.colorScheme, .dark)
        }
    }

    private func card(_ request: Request) -> some View {
        HStack(spacing: 12) {
            CountdownRing(store: store, symbol: "hand.raised.fill", size: 42)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Text(request.action)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.amber)
                        .lineLimit(1)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.amber.opacity(0.18), in: Capsule())
                        .fixedSize()
                    Text(request.headline)
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                HStack(spacing: 8) {
                    Text(request.project)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    QueueCount(store: store)
                    Spacer(minLength: 0)
                    button("xmark", "Deny", .white, .white.opacity(0.16)) { store.decide(request.id, .deny) }
                    button("checkmark", "Allow", .navy, .sky) { store.decide(request.id, .allow) }
                }
                .opacity(store.armed ? 1 : 0.55)
            }
        }
        .padding(.horizontal, 14)
        .frame(width: CardSize.card.width, height: CardSize.card.height)
        .background(PanelBackground(radius: 24))
    }

    private func button(_ symbol: String, _ label: String, _ foreground: Color, _ background: Color,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(foreground)
                .frame(width: 30, height: 30)
                .background(background, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func detail(_ request: Request) -> some View {
        let text = Text(request.detail)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        return ViewThatFits(in: .vertical) {
            text
            ScrollView { text }
        }
        .background(PanelBackground(radius: 16))
        .frame(width: CardSize.detail.width)
        .frame(maxHeight: CardSize.detail.height, alignment: .bottom)
    }
}

struct PanelBackground: View {
    let radius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [.navyLight, .navy], startPoint: .top, endPoint: .bottom))
            .strokeBorder(.white.opacity(0.12))
            .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
    }
}

struct QueueCount: View {
    @ObservedObject var store: RequestStore

    var body: some View {
        if store.queue.count > 1 {
            Text("+\(store.queue.count - 1)")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
                .accessibilityLabel("\(store.queue.count - 1) more requests")
        }
    }
}

struct CountdownRing: View {
    @ObservedObject var store: RequestStore
    let symbol: String
    let size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let left = min(store.timeout, max(0, store.deadline.timeIntervalSince(context.date)))
            ZStack {
                Circle().stroke(Color.amber.opacity(0.22), lineWidth: size / 10)
                Circle()
                    .trim(from: 0, to: left / store.timeout)
                    .stroke(Color.amber, style: StrokeStyle(lineWidth: size / 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: symbol)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(Color.amber)
            }
            .accessibilityElement()
            .accessibilityLabel("\(Int(left)) seconds left")
        }
        .frame(width: size, height: size)
    }
}
