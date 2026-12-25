import AppKit
import SwiftUI

extension View {
    /// The solid background, the thin edge and the shadow of a card.
    func cardShape(_ theme: Theme, width: CGFloat, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return frame(width: width).unlessAtNotch {
            $0.background(theme.body)
                .clipShape(shape)
                .overlay(shape.strokeBorder(theme.line))
                .compositingGroup()
                .shadow(color: .black.opacity(0.26), radius: 9, y: 4)
        }
    }

    /// At the notch, the black shape is the card. It has the background, so the card inside it has no background and no edge.
    func unlessAtNotch(@ViewBuilder _ style: (Self) -> some View) -> some View {
        NotchSwitch(plain: self, styled: style(self))
    }
}

private struct NotchSwitch<Plain: View, Styled: View>: View {
    @Environment(\.isAtNotch) private var isAtNotch
    let plain: Plain
    let styled: Styled

    var body: some View { if isAtNotch { plain } else { styled } }
}

extension EnvironmentValues {
    /// The card is a part of the notch.
    @Entry var isAtNotch = false
    /// A thumbnail cannot draw the blur of the window behind it, and at the notch there is only black behind the card.
    /// Both use a plain color.
    @Entry var isFlat = false
}

/// The app and the position in a list of questions.
struct Note: View {
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme

    var body: some View {
        if let text = store.step ?? request.origin.source {
            Text(text).font(.system(size: 11)).foregroundStyle(theme.quiet).lineLimit(1).fixedSize()
        }
    }
}

// MARK: - Line

/// One row. The details open above it, so the buttons do not move.
struct LineCard: View {
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme
    @Environment(\.isAtNotch) private var isAtNotch

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.isOpen || store.question != nil {
                VStack(alignment: .leading, spacing: 9) {
                    if let question = store.question {
                        Heading(text: Request.visible(question.text), note: nil, theme: theme)
                        OptionList(store: store, request: request, question: question, theme: theme)
                    } else {
                        FinishedLine(request: request, theme: theme)
                        CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: Design.line.width - 28)
                    }
                    HStack(alignment: .bottom, spacing: 12) {
                        SessionInfo(origin: request.origin, theme: theme)
                        Note(store: store, request: request, theme: theme)
                    }
                    OtherProjects(store: store, theme: theme)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                theme.line.frame(height: 1)
            }
            HStack(spacing: 10) {
                ProjectName(store: store, request: request, theme: theme).frame(maxWidth: 170, alignment: .leading).fixedSize()
                if request.isFinished {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.done).accessibilityLabel(request.ask)
                }
                Text(store.question == nil ? request.subject : "has a question")
                    .font(.system(size: 12, design: store.question == nil && !request.isFinished ? .monospaced : .default))
                    .foregroundStyle(store.question == nil ? theme.ink : theme.quiet)
                    .lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                AnswerButtons(store: store, request: request) { CardButtonStyle(theme: theme, isMain: $0, radius: 8, height: 30) }
            }
            .padding(.leading, 14).padding(.trailing, isAtNotch ? 12 : 8)
            .frame(height: 46)
            CountdownLine(store: store, tint: theme.accent(request.origin.project), height: 2)
        }
        .cardShape(theme, width: Design.line.width, radius: 13)
    }
}

// MARK: - Glass

/// The material of the Dock, with two large halves to answer.
struct GlassCard: View {
    private static let radius: CGFloat = 22
    @Environment(\.isAtNotch) private var isAtNotch
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        VStack(spacing: 0) {
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    ProjectName(store: store, request: request, theme: theme)
                    Note(store: store, request: request, theme: theme)
                }
                if let question = store.question {
                    Text(Request.visible(question.text))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    FinishedLine(request: request, theme: theme)
                    CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: Design.glass.width - 32, centered: true)
                }
                SessionInfo(origin: request.origin, theme: theme, centered: true)
                OtherProjects(store: store, theme: theme)
            }
            .padding(.horizontal, 16).padding(.top, 15).padding(.bottom, 13)
            CountdownLine(store: store, tint: theme.accent(request.origin.project), height: 2)
            if isAtNotch { theme.line.frame(height: 1) }
            if let question = store.question {
                OptionList(store: store, request: request, question: question, theme: theme, look: .centered)
                theme.line.frame(height: 1)
            }
            AnswerButtons(store: store, request: request, spacing: 0) { HalfButtonStyle(theme: theme, isMain: $0) }
        }
        .frame(width: Design.glass.width)
        .unlessAtNotch { $0.clipShape(shape).background { GlassBackground(theme: theme, radius: Self.radius) } }
    }
}

private struct HalfButtonStyle: ButtonStyle {
    let theme: Theme
    let isMain: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: isMain ? .bold : .medium))
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(configuration.isPressed ? theme.line : .clear)
            .overlay(alignment: .leading) { if isMain { theme.line.frame(width: 1) } }
            .contentShape(Rectangle())
    }
}

/// The blur of what is behind the panel. SwiftUI materials do not do this in a clear panel.
struct GlassBackground: View {
    let theme: Theme
    let radius: CGFloat
    @Environment(\.isFlat) private var isFlat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if !isFlat { Blur(radius: radius) }
            // The tint keeps the text readable on each wallpaper.
            shape.fill(theme.body.opacity(isFlat ? 0.72 : 0.45))
            shape.strokeBorder(.white.opacity(theme.isDark ? 0.16 : 0.55))
        }
        .background {
            // A shadow only around the card. Inside, it would show through the glass.
            shape.fill(.black)
                .shadow(color: .black.opacity(0.28), radius: 9, y: 4)
                .mask {
                    Rectangle().padding(-CardView.margin).overlay(shape.blendMode(.destinationOut)).compositingGroup()
                }
        }
    }
}

private struct Blur: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        // The app is never active, and the inactive look is flat.
        view.state = .active
        let side = 2 * radius + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { area in
            NSBezierPath(roundedRect: area, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

// MARK: - Sentence

/// Says what happens in one sentence.
struct SentenceCard: View {
    /// A longer subject is cut, and the well below the sentence shows all of it.
    private static let maxSubject = 90
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            (request.isFinished ? Text("\(Image(systemName: "checkmark.circle.fill")) ").font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.done) + Text(sentence) : Text(sentence))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if let question = store.question {
                OptionList(store: store, request: request, question: question, theme: theme, look: .serif)
                    .padding(.horizontal, -10)
            } else if request.isFinished {
                CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: Design.sentence.width - 44, bare: true, fontSize: 13)
            } else if request.detail != shownSubject {
                CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: Design.sentence.width - 44, short: rest)
            }
            VStack(alignment: .leading, spacing: 6) {
                SessionInfo(origin: request.origin, theme: theme)
                OtherProjects(store: store, theme: theme)
            }
            HStack(spacing: 6) {
                Countdown(store: store) { left in
                    let seconds = Int((left * store.timeout).rounded(.up))
                    let time = request.isFinished ? "Closes in \(seconds) seconds" : "\(seconds) seconds to answer"
                    Text([store.step, time].compactMap { $0 }.joined(separator: ", "))
                        .font(.system(size: 11)).monospacedDigit()
                        .foregroundStyle(theme.quiet)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                AnswerButtons(store: store, request: request, spacing: 6) {
                    CardButtonStyle(theme: theme, isMain: $0, radius: 4, height: 28, bare: true)
                }
            }
        }
        .padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 14)
        .cardShape(theme, width: Design.sentence.width, radius: 5)
    }

    private var shownSubject: String {
        request.subject.count > Self.maxSubject ? request.subject.prefix(Self.maxSubject) + "…" : request.subject
    }

    /// The lines that the sentence does not have.
    private var rest: String {
        guard shownSubject == request.subject else { return request.preview }
        let lines = request.preview.split(separator: "\n", omittingEmptySubsequences: true).dropFirst()
        return lines.isEmpty ? request.preview : lines.joined(separator: "\n")
    }

    private var sentence: AttributedString {
        func part(_ text: String, _ color: Color, _ font: Font) -> AttributedString {
            var part = AttributedString(text)
            part.foregroundColor = color
            part.font = font
            return part
        }
        let normal = Font.system(size: 18, design: .serif), strong = Font.system(size: 18, weight: .semibold, design: .serif)
        let project = request.origin.project
        var out = part(store.sameProjectCount > 1 ? "\(project) (\(store.sameProjectCount))" : project, theme.accent(project), strong)
        if let question = store.question {
            return out + part(" asks: ", theme.quiet, normal) + part(Request.visible(question.text), theme.ink, strong)
        }
        if request.isFinished { return out + part(" finished", theme.quiet, normal) }
        out += part(" \(request.action) ", theme.quiet, normal)
        out += part(shownSubject, theme.ink, .system(size: 14.5, weight: .medium, design: .monospaced))
        if let branch = request.origin.branch {
            out += part(" on ", theme.quiet, normal) + part(branch, theme.ink, strong)
        }
        return shownSubject.hasSuffix(".") && request.origin.branch == nil ? out : out + part(".", theme.quiet, normal)
    }
}

// MARK: - Island

/// A small dark pill. The card opens above it, so a click on the pill cannot hit a button.
struct IslandCard: View {
    private static let closedWidth: CGFloat = 270
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme

    var body: some View {
        let isOpen = store.isOpen || store.question != nil
        // The notch already shows the countdown, so the card there has no pill.
        let hasPill = store.position != .notch
        VStack(alignment: .leading, spacing: 0) {
            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    if !hasPill { ProjectName(store: store, request: request, theme: theme) }
                    if let question = store.question {
                        Heading(text: Request.visible(question.text), note: store.step ?? request.origin.source, theme: theme)
                        OptionList(store: store, request: request, question: question, theme: theme, look: .plain)
                            .padding(.horizontal, -6)
                    } else {
                        Heading(text: request.ask, note: request.origin.source, theme: theme, finished: request)
                        CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: Design.island.width - 28)
                    }
                    SessionInfo(origin: request.origin, theme: theme)
                    AnswerButtons(store: store, request: request) {
                        CardButtonStyle(theme: theme, isMain: $0, radius: 16, height: 32, fills: true)
                    }
                    OtherProjects(store: store, theme: theme)
                }
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, hasPill ? 4 : 14)
            }
            if hasPill {
                Button { store.hovering = true } label: { pill }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the card")
            }
        }
        .cardShape(theme, width: isOpen ? Design.island.width : Self.closedWidth, radius: 20)
    }

    private var pill: some View {
        let tint = theme.accent(request.origin.project)
        return HStack(spacing: 9) {
            CountdownRing(store: store, theme: theme, tint: tint)
            ProjectName(store: store, request: request, theme: theme, showsDot: false).layoutPriority(1)
            if request.isFinished {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.done).accessibilityLabel(request.ask)
            }
            Text(store.question == nil ? request.subject : "has a question")
                .font(.system(size: 11.5, design: store.question == nil && !request.isFinished ? .monospaced : .default))
                .foregroundStyle(theme.quiet)
                .lineLimit(1)
            Spacer(minLength: 0)
            if !store.waitingProjects.isEmpty {
                Text("+\(store.waitingProjects.count)")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.quiet).fixedSize()
                    .accessibilityLabel("\(store.waitingProjects.count) more projects")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .contentShape(Rectangle())
    }
}

// MARK: - Rail

/// A column of projects at the left. The mark of the visible project empties as the time runs out.
struct RailCard: View {
    static let railWidth: CGFloat = 54
    private static let shown = 4
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    ProjectName(store: store, request: request, theme: theme, showsDot: false)
                    Spacer(minLength: 0)
                    Note(store: store, request: request, theme: theme)
                }
                if let question = store.question {
                    Heading(text: Request.visible(question.text), note: nil, theme: theme)
                    OptionList(store: store, request: request, question: question, theme: theme, look: .plain)
                        .padding(.horizontal, -10)
                } else {
                    FinishedLine(request: request, theme: theme)
                    CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: Design.rail.width - Self.railWidth - 28)
                }
                HStack(spacing: 8) {
                    SessionInfo(origin: request.origin, theme: theme)
                    AnswerButtons(store: store, request: request) { CardButtonStyle(theme: theme, isMain: $0, radius: 8, height: 28) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
        }
        .padding(.leading, Self.railWidth)
        .frame(minHeight: CGFloat(min(store.waitingProjects.count, Self.shown) + 1) * 42 + 14, alignment: .top)
        .background(alignment: .topLeading) { rail }
        .cardShape(theme, width: Design.rail.width, radius: 15)
    }

    private var rail: some View {
        let groups = store.waitingProjects
        let tint = theme.accent(request.origin.project)
        return VStack(spacing: 6) {
            Countdown(store: store) { left in
                mark(request.origin.project, color: theme.isDark ? Color(hex: 0x101216) : .white)
                    .background(alignment: .bottom) { tint.frame(height: 36 * left) }
                    .background(tint.opacity(theme.isDark ? 0.55 : 0.6))
                    .background(theme.isDark ? .white : .black)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            ForEach(Array(groups.prefix(groups.count > Self.shown ? Self.shown - 1 : Self.shown)), id: \.name) { group in
                Button { store.bringForward(group.first) } label: {
                    mark(group.name, color: theme.accent(group.name)).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show request from \(group.name)")
            }
            if groups.count > Self.shown {
                Text("+\(groups.count - Self.shown + 1)")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.quiet)
                    .frame(height: 36)
            }
        }
        .padding(.top, 10)
        .frame(width: Self.railWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .unlessAtNotch { $0.background(theme.well) }
    }

    /// Two letters for a project. When another name starts with the same two, the second letter
    /// is the first one that is different: "api-server" and "api-web" are "As" and "Aw".
    static func letters(_ project: String, among names: [String]) -> String {
        func plain(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }
        let name = plain(project), start = name.prefix(2)
        let shared = names.map(plain).filter { $0.hasPrefix(start) }.map { $0.commonPrefix(with: name).count }.filter { $0 < name.count }.max()
        guard let shared, let first = name.first else { return start.capitalized }
        return first.uppercased() + String(name[name.index(name.startIndex, offsetBy: shared)])
    }

    private func mark(_ project: String, color: Color) -> some View {
        Text(Self.letters(project, among: store.waitingProjects.map(\.name) + [request.origin.project]))
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(color)
            .frame(width: 36, height: 36)
    }
}
