import AppKit
import SwiftUI

/// The root view of the panel.
struct CardView: View {
    /// Space for the shadow around the card.
    static let margin: CGFloat = 16
    @ObservedObject var store: RequestStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isUp = false

    var body: some View {
        ScrollView { FolderCard(store: store).padding(Self.margin) }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            .offset(y: isUp || reduceMotion ? 0 : 14)
            .opacity(isUp || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(.spring(duration: 0.32)) { isUp = true } }
    }
}

/// A folder for the project. Its tab shows the project, and the tabs behind it show the requests that wait.
struct FolderCard: View {
    static let width: CGFloat = 340
    static let padding: CGFloat = 12
    @ObservedObject var store: RequestStore
    @Environment(\.colorScheme) private var scheme
    private var theme: Theme { Theme(scheme) }

    var body: some View {
        if let request = store.current {
            let tint = Theme.tab(request.origin.project)
            VStack(alignment: .leading, spacing: 0) {
                TabRow(store: store, current: request)
                VStack(alignment: .leading, spacing: 0) {
                    CountdownLine(store: store, tint: tint)
                    VStack(alignment: .leading, spacing: 8) {
                        if request.questions.isEmpty {
                            PermissionContent(store: store, request: request, theme: theme)
                        } else {
                            QuestionContent(store: store, request: request, theme: theme, tint: tint)
                        }
                    }
                    .padding(.horizontal, Self.padding).padding(.top, 8).padding(.bottom, 10)
                }
                .background(theme.body)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 13,
                                                  bottomTrailingRadius: 13, topTrailingRadius: 9, style: .continuous))
            }
            .frame(width: Self.width)
            .compositingGroup()
            .shadow(color: .black.opacity(0.3), radius: 9, y: 4)
        }
    }
}

/// The first line of a card: what the agent asks, and a short note at the right.
private struct Heading: View {
    let text: String
    let note: String?
    let theme: Theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let note {
                Text(note).font(.system(size: 11)).foregroundStyle(theme.quiet).lineLimit(1).fixedSize()
            }
        }
    }
}

/// The session title, the folder and the branch, at the left of the buttons.
private struct SessionInfo: View {
    let origin: Origin
    let theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Permission

private struct PermissionContent: View {
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme

    var body: some View {
        Heading(text: request.ask, note: request.origin.source, theme: theme)
        CodeWell(request: request, isOpen: store.hovering, theme: theme)
        HStack(spacing: 8) {
            SessionInfo(origin: request.origin, theme: theme)
            Button("Deny") { store.decide(request.id, .deny) }.buttonStyle(CardButtonStyle(theme: theme, isMain: false))
            Button("Allow") { store.decide(request.id, .allow) }.buttonStyle(CardButtonStyle(theme: theme, isMain: true))
        }
        .fixedSize(horizontal: false, vertical: true)
        .opacity(store.armed ? 1 : 0.5)
    }
}

/// Two lines of the command or change. It opens to the full text while the mouse is on the card.
private struct CodeWell: View {
    let request: Request
    let isOpen: Bool
    let theme: Theme
    private static let font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .medium)
    private static let inset: CGFloat = 7
    private static let maxHeight: CGFloat = 260
    /// Very long text makes the card slow.
    private static let maxCharacters = 20_000

    var body: some View {
        Group {
            if isOpen && hasMore {
                ScrollView {
                    text(Self.styled(shownDetail, isChange: request.isChange)).fixedSize(horizontal: false, vertical: true)
                }
                .frame(height: min(fullHeight, Self.maxHeight))
            } else {
                text(AttributedString(request.preview)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Self.inset)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 8))
    }

    private func text(_ content: AttributedString) -> some View {
        Text(content)
            .font(Font(Self.font))
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var shownDetail: String {
        let extra = request.detail.count - Self.maxCharacters
        guard extra > 0 else { return request.detail }
        return request.detail.prefix(Self.maxCharacters) + "\n… \(extra) more characters. See the session for the full text."
    }

    private var hasMore: Bool { request.detail != request.preview || fullHeight > 2 * Self.lineHeight + 1 }

    private static var lineHeight: CGFloat { NSLayoutManager().defaultLineHeight(for: font) }

    private var fullHeight: CGFloat {
        let width = FolderCard.width - 2 * FolderCard.padding - 2 * Self.inset
        return ceil((shownDetail as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: Self.font]).height) + 2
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

// MARK: - Question

private struct QuestionContent: View {
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme
    let tint: Color
    @FocusState private var textFocused: Bool

    var body: some View {
        if request.questions.indices.contains(store.progress.index) {
            let question = request.questions[store.progress.index]
            Heading(text: Request.visible(question.text),
                    note: request.questions.count > 1
                        ? "\(store.progress.index + 1) of \(request.questions.count)" : request.origin.source,
                    theme: theme)
            VStack(spacing: 0) {
                ForEach(question.options.indices, id: \.self) { index in
                    option(question, index)
                    theme.line.frame(height: 1)
                }
                ownAnswer
            }
            .background(theme.well)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .opacity(store.armed ? 1 : 0.6)
            HStack(spacing: 8) {
                SessionInfo(origin: request.origin, theme: theme)
                Button("Answer in session") { store.leaveToSession(request.id) }
                    .buttonStyle(CardButtonStyle(theme: theme, isMain: false))
                if question.multiSelect || store.progress.typing {
                    Button("Send") { store.sendPending(request.id) }
                        .buttonStyle(CardButtonStyle(theme: theme, isMain: true))
                        .disabled(store.pendingAnswer.isEmpty)
                        .opacity(store.pendingAnswer.isEmpty ? 0.4 : 1)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func option(_ question: Question, _ index: Int) -> some View {
        let option = question.options[index]
        let selected = store.progress.selected.contains(index)
        return Button { store.choose(request.id, index) } label: {
            HStack(spacing: 10) {
                if question.multiSelect {
                    Image(systemName: selected ? "checkmark.square.fill" : "square")
                        .font(.system(size: 14))
                        .foregroundStyle(selected ? theme.ink : theme.quiet)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(Request.visible(option.label))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.ink)
                    if !option.description.isEmpty {
                        Text(Request.visible(option.description))
                            .font(.system(size: 11))
                            .foregroundStyle(theme.quiet)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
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
                .overlay(UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8).strokeBorder(tint, lineWidth: 2))
        } else {
            Button { store.setTyping(request.id, true) } label: {
                Text("Type your own answer")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.quiet)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowButtonStyle(theme: theme))
        }
    }
}

private struct RowButtonStyle: ButtonStyle {
    let theme: Theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? theme.line : .clear)
    }
}
