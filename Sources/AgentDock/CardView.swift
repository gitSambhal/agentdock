import SwiftUI

/// The root view of the panel.
struct CardView: View {
    /// Space for the shadow around the card.
    static let margin: CGFloat = 16
    @ObservedObject var store: RequestStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUp = false

    var body: some View {
        ScrollView { DesignedCard(store: store).modifier(OpensSession(store: store)).padding(Self.margin) }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            .offset(y: isUp || reduceMotion ? 0 : 14)
            .opacity(isUp || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(.spring(duration: 0.32)) { isUp = true } }
    }
}

/// The places that the user can choose in the menu.
enum Position: String, CaseIterable {
    case dock, bottom, notch

    var title: String {
        switch self {
        case .dock: "Beside the Dock"
        case .bottom: "Bottom Center"
        case .notch: "Notch"
        }
    }
}

/// The looks that the user can choose in the menu.
enum Design: String, CaseIterable {
    case folder, aurora, liquid, halo, ticket, glass, line, sentence, island, rail

    var title: String { rawValue.capitalized }

    /// The width of the open card.
    var width: CGFloat {
        switch self {
        case .folder, .aurora, .liquid, .halo: 340
        case .ticket: 440
        case .line: 560
        case .glass: 316
        case .sentence: 400
        case .island: 360
        case .rail: 410
        }
    }
}

/// The visible request in the design that the user chose.
struct DesignedCard: View {
    @ObservedObject var store: RequestStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let request = store.current {
            let theme = Theme(scheme)
            switch store.design {
            case .folder: FolderCard(store: store, request: request, theme: theme)
            case .aurora: AuroraCard(store: store, request: request)
            case .liquid: LiquidCard(store: store, request: request, theme: theme)
            case .halo: HaloCard(store: store, request: request, theme: theme)
            case .ticket: TicketCard(store: store, request: request, theme: theme)
            case .line: LineCard(store: store, request: request, theme: theme)
            case .glass: GlassCard(store: store, request: request, theme: theme)
            case .sentence: SentenceCard(store: store, request: request, theme: theme)
            case .island: IslandCard(store: store, request: request, theme: .island).environment(\.colorScheme, .dark)
            case .rail: RailCard(store: store, request: request, theme: theme)
            }
        }
    }
}

/// A folder for the project. Its tab shows the project, and the tabs behind it show the requests that wait.
struct FolderCard: View {
    private static let padding: CGFloat = 12
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme

    var body: some View {
        let width = Design.folder.width
        VStack(alignment: .leading, spacing: 0) {
            TabRow(store: store, current: request)
            VStack(alignment: .leading, spacing: 0) {
                CountdownLine(store: store, tint: Theme.tab(request.origin.project))
                VStack(alignment: .leading, spacing: 8) {
                    if let question = store.question {
                        Heading(text: Request.visible(question.text), note: store.step ?? request.origin.source, theme: theme)
                        OptionList(store: store, request: request, question: question, theme: theme)
                    } else {
                        Heading(text: request.ask, note: request.origin.source, theme: theme, finished: request)
                        CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: width - 2 * Self.padding)
                    }
                    HStack(spacing: 8) {
                        SessionInfo(origin: request.origin, theme: theme)
                        AnswerButtons(store: store, request: request) { CardButtonStyle(theme: theme, isMain: $0) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, Self.padding).padding(.top, 8).padding(.bottom, 10)
            }
            .unlessAtNotch {
                $0.background(theme.body)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 13,
                                                      bottomTrailingRadius: 13, topTrailingRadius: 9, style: .continuous))
            }
        }
        .frame(width: width)
        .unlessAtNotch { $0.compositingGroup().shadow(color: .black.opacity(0.3), radius: 9, y: 4) }
    }
}
