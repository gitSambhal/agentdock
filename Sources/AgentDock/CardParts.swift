import AppKit
import SwiftUI

// The parts that the designs share.

/// The first line of a card: what the agent asks, and a short note at the right.
struct Heading: View {
    let text: String
    let note: String?
    let theme: Theme
    var finished: Request?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let finished, finished.isFinished {
                FinishedLine(request: finished, theme: theme)
            } else {
                Text(text)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let note {
                Text(note).font(.system(size: 11)).foregroundStyle(theme.quiet).lineLimit(1).fixedSize()
            }
        }
    }
}

/// Says that this card is an answer and not a request. It looks the same in each design.
struct FinishedLine: View {
    let request: Request
    let theme: Theme

    var body: some View {
        if request.isFinished {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.done).accessibilityHidden(true)
                Text(request.ask).foregroundStyle(theme.ink)
            }
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
        }
    }
}

/// The session title, the folder and the branch, at the left of the buttons.
struct SessionInfo: View {
    let origin: Origin
    let theme: Theme
    var centered = false

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 1) {
            if let session = origin.session {
                Text(session).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.ink)
            }
            HStack(spacing: 7) {
                Text(origin.path).truncationMode(.head)
                if let branch = origin.branch {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.triangle.branch").imageScale(.small)
                        Text(branch).truncationMode(.middle)
                    }
                    .layoutPriority(1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Branch \(branch)")
                }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(theme.quiet)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }
}

/// Two lines of the command or change. It opens to the full text while the mouse is on the card.
struct CodeWell: View {
    let request: Request
    let isOpen: Bool
    let theme: Theme
    /// The width of the well in its card.
    let width: CGFloat
    /// Other text than the preview of the request.
    var short: String?
    /// Centered text without a background, until it opens.
    var centered = false
    /// Text without a background, until it opens.
    var bare = false
    var fontSize: CGFloat = 11.5
    private var font: NSFont { .monospacedSystemFont(ofSize: fontSize, weight: .medium) }
    private static let inset: CGFloat = 7
    private static let maxHeight: CGFloat = 260
    /// Very long text makes the card slow.
    private static let maxCharacters = 20_000

    var body: some View {
        if let answer = request.answer {
            AnswerWell(answer: answer, isOpen: isOpen, theme: theme, centered: centered, bare: bare, fontSize: fontSize + 0.5)
                .id(request.id)
        } else {
            well
        }
    }

    private var well: some View {
        Group {
            if isOpen && hasMore {
                ScrollView {
                    text(Self.styled(shownDetail, isChange: request.isChange)).fixedSize(horizontal: false, vertical: true)
                }
                .frame(height: min(fullHeight, Self.maxHeight))
            } else {
                text(AttributedString(preview), centered: centered).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Self.inset)
        .padding(.horizontal, isBare ? -Self.inset : 0)
        .background(isBare ? .clear : theme.well, in: RoundedRectangle(cornerRadius: 8))
    }

    private var preview: String { short ?? request.preview }
    private var isBare: Bool { (centered || bare) && !(isOpen && hasMore) }

    private func text(_ content: AttributedString, centered: Bool = false) -> some View {
        Text(content)
            .font(Font(font))
            .foregroundStyle(theme.ink)
            .multilineTextAlignment(centered ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }

    private var shownDetail: String {
        let extra = request.detail.count - Self.maxCharacters
        guard extra > 0 else { return request.detail }
        return request.detail.prefix(Self.maxCharacters) + "\n… \(extra) more characters. See the session for the full text."
    }

    private var hasMore: Bool { request.detail != preview || fullHeight > 2 * lineHeight + 1 }

    private var lineHeight: CGFloat { NSLayoutManager().defaultLineHeight(for: font) }

    private var fullHeight: CGFloat {
        let height = (shownDetail as NSString).boundingRect(
            with: NSSize(width: width - 2 * Self.inset, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]).height
        // SwiftUI lines are a little higher.
        return ceil(height + height / lineHeight) + 2
    }

    /// Removed lines are red and added lines are green. The - and + signs carry the same meaning.
    private static func styled(_ detail: String, isChange: Bool) -> AttributedString {
        guard isChange else { return AttributedString(detail) }
        var out = AttributedString()
        for (index, line) in detail.components(separatedBy: "\n").enumerated() {
            var part = AttributedString((index == 0 ? "" : "\n") + line)
            if index > 0, line.hasPrefix("- ") { part.backgroundColor = .red.opacity(0.2) }
            if index > 0, line.hasPrefix("+ ") { part.backgroundColor = .green.opacity(0.2) }
            out += part
        }
        return out
    }
}

/// The summary of a finished answer. In the open card, the user scrolls down to read the full answer.
private struct AnswerWell: View {
    let answer: Answer
    let isOpen: Bool
    let theme: Theme
    let centered: Bool
    let bare: Bool
    let fontSize: CGFloat
    @Environment(\.isAtNotch) private var isAtNotch
    @State private var isAtEnd = false
    private static let inset: CGFloat = 7
    private static let fade: CGFloat = 26

    var body: some View {
        let scrolls = isOpen && !answer.rest.characters.isEmpty
        let isBare = (centered || bare) && !scrolls
        Group {
            if scrolls {
                // The hidden copy gives the scroll view its height, up to the limit.
                full.frame(maxHeight: isAtNotch ? 170 : 260, alignment: .top)
                    .fixedSize(horizontal: false, vertical: true)
                    .hidden()
                    .overlay { scroll }
            } else {
                text(answer.summary, centered: centered).lineLimit(isOpen ? nil : 5)
            }
        }
        .padding(Self.inset)
        .padding(.horizontal, isBare ? -Self.inset : 0)
        .background(isBare ? .clear : theme.well, in: RoundedRectangle(cornerRadius: 8))
    }

    private var scroll: some View {
        ScrollView { full }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: Bool.self) {
                $0.contentOffset.y + $0.containerSize.height >= $0.contentSize.height - 4
            } action: { isAtEnd = $1 }
            // The text fades out at the bottom while there is more to read.
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(isAtEnd ? 1 : 0.1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.fade)
                }
            }
            // The visible part can end at an empty line, and then the fade shows nothing.
            .overlay(alignment: .bottom) {
                HStack(spacing: 4) {
                    Text("Scroll for more")
                    Image(systemName: "chevron.down").imageScale(.small)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(theme.line, in: Capsule())
                .background(theme.body, in: Capsule())
                .opacity(isAtEnd ? 0 : 1)
                .animation(.easeOut(duration: 0.15), value: isAtEnd)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 8) {
            text(answer.summary).fontWeight(.medium)
            theme.line.frame(height: 1)
            text(answer.rest)
        }
    }

    private func text(_ content: AttributedString, centered: Bool = false) -> some View {
        Text(content)
            .font(.system(size: fontSize))
            .foregroundStyle(theme.ink)
            .multilineTextAlignment(centered ? .center : .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
    }
}

/// Gives the part of the time that is left, from 1 to 0.
struct Countdown<Content: View>: View {
    @ObservedObject var store: RequestStore
    @ViewBuilder let content: (Double) -> Content

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            content(min(1, max(0, store.deadline.timeIntervalSince(context.date) / store.timeout)))
        }
        .accessibilityElement()
        .accessibilityLabel("Time left")
        .accessibilityValue("\(store.secondsLeft(at: .now)) seconds")
    }
}

/// A line that gets shorter as the time runs out.
struct CountdownLine: View {
    @ObservedObject var store: RequestStore
    let tint: Color
    var height: CGFloat = 3
    @Environment(\.isAtNotch) private var isAtNotch

    var body: some View {
        // The ring beside the camera already shows the time.
        if !isAtNotch {
            Countdown(store: store) { left in
                GeometryReader { area in
                    ZStack(alignment: .leading) {
                        tint.opacity(0.25)
                        tint.frame(width: area.size.width * left)
                    }
                }
            }
            .frame(height: height)
        }
    }
}

/// A ring that gets shorter as the time runs out. The user can have the seconds inside it.
struct CountdownRing: View {
    @ObservedObject var store: RequestStore
    let theme: Theme
    let tint: Color

    var body: some View {
        Countdown(store: store) { left in
            ZStack {
                let line: CGFloat = store.showsSeconds ? 2.5 : 3
                Circle().stroke(theme.line, lineWidth: line)
                Circle().trim(from: 0, to: left).stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if store.showsSeconds {
                    Text("\(Int((left * store.timeout).rounded(.up)))")
                        .font(.system(size: 10, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(theme.ink)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 3)
                }
            }
        }
        .frame(width: store.showsSeconds ? 23 : 15, height: store.showsSeconds ? 23 : 15)
    }
}

/// The name of the visible project, and the number of its requests if there are more.
struct ProjectName: View {
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme
    var showsDot = true

    var body: some View {
        HStack(spacing: 7) {
            if showsDot { Circle().fill(theme.accent(request.origin.project)).frame(width: 8, height: 8) }
            Text(request.origin.project)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.ink)
                .truncationMode(.middle)
            if store.sameProjectCount > 1 {
                Text("\(store.sameProjectCount)")
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(theme.quiet)
                    .accessibilityLabel("\(store.sameProjectCount) requests")
            }
        }
        .lineLimit(1)
    }
}

/// The other projects that wait. A click shows the request of that project.
struct OtherProjects: View {
    private static let shown = 3
    @ObservedObject var store: RequestStore
    let theme: Theme

    var body: some View {
        let groups = store.waitingProjects
        if !groups.isEmpty {
            HStack(spacing: 12) {
                ForEach(Array(groups.prefix(Self.shown)), id: \.name) { group in
                    Button { store.bringForward(group.first) } label: {
                        HStack(spacing: 5) {
                            Circle().fill(theme.accent(group.name)).frame(width: 7, height: 7)
                            Text(group.count > 1 ? "\(group.name) \(group.count)" : group.name).truncationMode(.middle)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show request from \(group.name)")
                }
                if groups.count > Self.shown { Text("+\(groups.count - Self.shown)") }
            }
            .font(.system(size: 11))
            .foregroundStyle(theme.quiet)
            .lineLimit(1)
        }
    }
}

/// Deny and Allow, or the buttons of a question.
struct AnswerButtons<Style: ButtonStyle>: View {
    @ObservedObject var store: RequestStore
    let request: Request
    var spacing: CGFloat = 8
    var vertical = false
    let style: (_ isMain: Bool) -> Style

    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))
        layout {
            if let question = store.question {
                Button("Answer in session") { store.leaveToSession(request.id) }.buttonStyle(style(false))
                if question.multiSelect || store.progress.typing {
                    Button("Send") { store.sendPending(request.id) }
                        .buttonStyle(style(true))
                        .disabled(store.pendingAnswer.isEmpty)
                        .opacity(store.pendingAnswer.isEmpty ? 0.4 : 1)
                }
            } else if request.isFinished {
                Button("Close") { store.decide(request.id, .pass) }.buttonStyle(style(false))
                if request.link != nil {
                    Button("Open session") { store.openSession(request.id) }.buttonStyle(style(true))
                }
            } else {
                Button("Deny") { store.decide(request.id, .deny) }.buttonStyle(style(false))
                Button("Allow") { store.decide(request.id, .allow) }.buttonStyle(style(true))
            }
        }
        .opacity(store.armed ? 1 : 0.5)
    }
}

/// A click on the card of a finished answer opens the session. The buttons on the card still work.
struct OpensSession: ViewModifier {
    @ObservedObject var store: RequestStore

    func body(content: Content) -> some View {
        if let request = store.current, request.isFinished, request.link != nil {
            content.contentShape(Rectangle()).onTapGesture { store.openSession(request.id) }
                .help("Open the session")
        } else {
            content
        }
    }
}

/// The icon of the app that the session runs in. A click opens the session.
struct SessionIcon: View {
    @ObservedObject var store: RequestStore
    let request: Request
    var size: CGFloat = 20

    var body: some View {
        if let icon = request.link?.icon {
            Button { store.openSession(request.id) } label: {
                Image(nsImage: icon).resizable().frame(width: size, height: size).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open the session")
        } else {
            Image(systemName: "checkmark.circle.fill").font(.system(size: size * 0.7, weight: .semibold))
        }
    }
}

/// The options of a question, and the field for the user's own answer.
struct OptionList: View {
    enum Look { case well, plain, centered, serif }

    @ObservedObject var store: RequestStore
    let request: Request
    let question: Question
    let theme: Theme
    var look = Look.well
    @FocusState private var textFocused: Bool
    private var tint: Color { theme.accent(request.origin.project) }
    private var hasLines: Bool { look == .well || look == .centered }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(question.options.indices, id: \.self) { index in
                option(index)
                if hasLines { theme.line.frame(height: 1) }
            }
            ownAnswer
        }
        .background(look == .well ? theme.well : .clear)
        .clipShape(RoundedRectangle(cornerRadius: look == .centered ? 0 : 8))
        .opacity(store.armed ? 1 : 0.6)
    }

    private func option(_ index: Int) -> some View {
        let option = question.options[index]
        let selected = store.progress.selected.contains(index)
        return Button { store.choose(request.id, index) } label: {
            HStack(spacing: 10) {
                if question.multiSelect {
                    Image(systemName: selected ? "checkmark.square.fill" : "square")
                        .font(.system(size: 14))
                        .foregroundStyle(selected ? theme.ink : theme.quiet)
                }
                VStack(alignment: look == .centered ? .center : .leading, spacing: 1) {
                    Text(Request.visible(option.label))
                        .font(look == .serif ? .system(size: 15, weight: .semibold, design: .serif) : .system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    if !option.description.isEmpty {
                        Text(Request.visible(option.description))
                            .font(.system(size: 11))
                            .foregroundStyle(theme.quiet)
                    }
                }
                .multilineTextAlignment(look == .centered ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: look == .centered ? .center : .leading)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(selected ? tint.opacity(0.22) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle(theme: theme))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var ownAnswer: some View {
        if store.progress.typing {
            TextField("Your answer", text: Binding(
                get: { store.progress.text }, set: { store.setText(request.id, $0) }))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(theme.ink)
                .focused($textFocused)
                .onAppear { textFocused = true }
                .onSubmit { store.sendPending(request.id) }
                .onExitCommand { store.setTyping(request.id, false) }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(theme.body)
                .overlay(UnevenRoundedRectangle(cornerRadii: fieldCorners).strokeBorder(tint, lineWidth: 2))
        } else {
            Button { store.setTyping(request.id, true) } label: {
                Text("Type your own answer")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.quiet)
                    .frame(maxWidth: .infinity, alignment: look == .centered ? .center : .leading)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowButtonStyle(theme: theme))
        }
    }

    private var fieldCorners: RectangleCornerRadii {
        switch look {
        case .well: .init(bottomLeading: 8, bottomTrailing: 8)
        case .centered: .init()
        case .plain, .serif: .init(topLeading: 8, bottomLeading: 8, bottomTrailing: 8, topTrailing: 8)
        }
    }
}

private struct RowButtonStyle: ButtonStyle {
    let theme: Theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? theme.line : .clear)
    }
}
