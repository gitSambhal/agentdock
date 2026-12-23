import AppKit
import SwiftUI

// MARK: - Aurora

/// Soft light in the color of the project. The light sinks as the time runs out.
struct AuroraCard: View {
    @ObservedObject var store: RequestStore
    let request: Request

    var body: some View {
        let light = AuroraLight(Theme.tab(request.origin.project))
        let theme = Theme(.dark, body: light.deep)
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(request.origin.project)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Note(store: store, request: request, theme: theme)
            }
            if let question = store.question {
                Heading(text: Request.visible(question.text), note: nil, theme: theme)
                OptionList(store: store, request: request, question: question, theme: theme)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if request.isFinished {
                        FinishedLine(request: request, theme: theme)
                    } else {
                        Text(request.ask).font(.system(size: 12)).foregroundStyle(.white.opacity(0.82))
                    }
                    CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: Design.aurora.width - 36)
                }
            }
            SessionInfo(origin: request.origin, theme: theme)
            OtherProjects(store: store, theme: theme)
            AnswerButtons(store: store, request: request) {
                CardButtonStyle(theme: theme, isMain: $0, radius: 17, height: 34, fills: true)
            }
            CountdownLine(store: store, tint: .white.opacity(0.85), height: 3).clipShape(Capsule())
        }
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 13)
        .frame(width: Design.aurora.width)
        .unlessAtNotch {
            $0.background { Countdown(store: store) { light.mesh(left: $0) }.accessibilityHidden(true) }
                .clipShape(shape)
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom)))
                .compositingGroup()
                .shadow(color: light.deep.opacity(0.55), radius: 10, y: 4)
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Colors next to the project color. White text is readable on all of them.
struct AuroraLight {
    let deep, base, warm, cool: Color

    init(_ color: Color) {
        let source = NSColor(color).usingColorSpace(.sRGB) ?? .black
        func shifted(_ hue: CGFloat, saturation: CGFloat, brightness: CGFloat) -> Color {
            let next = (source.hueComponent + hue + 1).truncatingRemainder(dividingBy: 1)
            return Color(nsColor: NSColor(colorSpace: .sRGB, hue: next, saturation: min(1, source.saturationComponent * saturation),
                                          brightness: source.brightnessComponent * brightness, alpha: 1))
        }
        base = color
        deep = shifted(0.02, saturation: 1.1, brightness: 0.36)
        warm = shifted(0.09, saturation: 1, brightness: 0.86)
        cool = shifted(-0.09, saturation: 1, brightness: 0.8)
    }

    func mesh(left: Double) -> some View {
        let y = Float(0.78 - 0.4 * left)
        return MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.5, 0], [1, 0],
            [0, y + 0.12], [0.62, y], [1, y + 0.2],
            [0, 1], [0.4, 1], [1, 1],
        ], colors: [cool, base, warm, deep, base, cool, deep, deep, deep])
    }
}

extension AuroraLight {
    /// The light comes up from the bottom, and the top is as black as the notch.
    func notchMesh(left: Double) -> some View {
        let y = Float(0.66 - 0.2 * left)
        return MeshGradient(width: 3, height: 4, points: [
            [0, 0], [0.5, 0], [1, 0],
            [0, 0.16], [0.5, 0.12], [1, 0.16],
            [0, y + 0.1], [0.4, y], [1, y + 0.16],
            [0, 1], [0.6, 1], [1, 1],
        ], colors: [.black, .black, .black, .black, .black, .black, deep, deep, deep, cool, base, warm])
    }
}

// MARK: - Liquid

/// Liquid Glass in separate pieces that float above the Dock.
struct LiquidCard: View {
    @Environment(\.isAtNotch) private var isAtNotch
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme

    var body: some View {
        let tint = theme.accent(request.origin.project)
        VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    if !isAtNotch { CountdownRing(store: store, theme: theme, tint: tint) }
                    ProjectName(store: store, request: request, theme: theme, showsDot: isAtNotch)
                    Spacer(minLength: 0)
                    Note(store: store, request: request, theme: theme)
                }
                if let question = store.question {
                    Heading(text: Request.visible(question.text), note: nil, theme: theme)
                    OptionList(store: store, request: request, question: question, theme: theme, look: .plain)
                        .padding(.horizontal, -10)
                } else {
                    FinishedLine(request: request, theme: theme)
                    CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: Design.liquid.width - 36, bare: true, fontSize: 13)
                }
                SessionInfo(origin: request.origin, theme: theme)
                OtherProjects(store: store, theme: theme)
            }
            .padding(.horizontal, 18).padding(.vertical, 15)
            .unlessAtNotch { $0.modifier(GlassPiece(theme: theme, radius: 26)) }
            AnswerButtons(store: store, request: request) { GlassButtonStyle(theme: theme, tint: $0 ? tint : nil, isAtNotch: isAtNotch) }
                .padding(.horizontal, isAtNotch ? 14 : 0).padding(.bottom, isAtNotch ? 10 : 0)
        }
        .frame(width: Design.liquid.width)
    }
}

private struct GlassButtonStyle: ButtonStyle {
    let theme: Theme
    let tint: Color?
    var isAtNotch = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint == nil ? theme.ink : theme.body)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background { if isAtNotch { Capsule().fill(tint ?? theme.line) } }
            .unlessAtNotch { $0.modifier(GlassPiece(theme: theme, radius: 19, tint: tint)) }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Liquid Glass on macOS 26 and later. Before that, the blur of the Glass design.
private struct GlassPiece: ViewModifier {
    let theme: Theme
    let radius: CGFloat
    var tint: Color?
    @Environment(\.isFlat) private var isFlat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        #if compiler(>=6.2)
        if #available(macOS 26, *), !isFlat {
            // The tint keeps the text readable on each wallpaper.
            content.glassEffect(.regular.tint(tint ?? theme.body.opacity(0.5)), in: shape)
        } else {
            older(content, shape)
        }
        #else
        older(content, shape)
        #endif
    }

    private func older(_ content: Content, _ shape: RoundedRectangle) -> some View {
        content.background {
            GlassBackground(theme: theme, radius: radius).overlay { if let tint { shape.fill(tint) } }
        }
    }
}

// MARK: - Halo

/// The edge of the card is the countdown.
struct HaloCard: View {
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme

    var body: some View {
        let tint = theme.accent(request.origin.project)
        let shape = RoundedRectangle(cornerRadius: HaloEdge.radius, style: .circular)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(store.sameProjectCount > 1 ? "\(request.origin.project) \(store.sameProjectCount)" : request.origin.project)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Note(store: store, request: request, theme: theme)
            }
            if let question = store.question {
                Text(Request.visible(question.text))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                OptionList(store: store, request: request, question: question, theme: theme, look: .plain)
                    .padding(.horizontal, -10)
            } else {
                FinishedLine(request: request, theme: theme)
                CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: Design.halo.width - 44, bare: true, fontSize: 15)
            }
            OtherProjects(store: store, theme: theme)
            HStack(spacing: 6) {
                SessionInfo(origin: request.origin, theme: theme)
                AnswerButtons(store: store, request: request, spacing: 4) {
                    CardButtonStyle(theme: theme, isMain: $0, radius: 16, height: 32, bare: true, tint: tint)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 15)
        .frame(width: Design.halo.width)
        .unlessAtNotch {
            $0.background {
                shape.fill(theme.isDark ? Color(hex: 0x131519) : .white).shadow(color: .black.opacity(0.25), radius: 9, y: 4)
            }
            .overlay { shape.strokeBorder(theme.line, lineWidth: 2) }
            .overlay { Countdown(store: store) { HaloLight(edge: HaloEdge().trim(from: 1 - $0, to: 1), tint: tint) } }
        }
    }
}

struct HaloLight<Edge: Shape>: View {
    let edge: Edge
    let tint: Color

    var body: some View {
        ZStack {
            edge.stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round)).blur(radius: 6).opacity(0.75)
            edge.stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        .allowsHitTesting(false)
    }
}

/// The edge of the card, clockwise from the top center.
private struct HaloEdge: Shape {
    static let radius: CGFloat = 26

    func path(in rect: CGRect) -> Path {
        let area = rect.insetBy(dx: 1, dy: 1), radius = Self.radius - 1
        let corners = [CGPoint(x: area.maxX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY),
                       CGPoint(x: area.minX, y: area.maxY), CGPoint(x: area.minX, y: area.minY)]
        let top = CGPoint(x: area.midX, y: area.minY)
        var path = Path()
        path.move(to: top)
        for index in corners.indices {
            path.addArc(tangent1End: corners[index], tangent2End: index == 3 ? top : corners[index + 1], radius: radius)
        }
        path.addLine(to: top)
        return path
    }
}

// MARK: - Ticket

/// A boarding pass. The user answers on the part that tears off.
struct TicketCard: View {
    static let stubWidth: CGFloat = 134
    @ObservedObject var store: RequestStore
    let request: Request
    let theme: Theme

    var body: some View {
        let mainWidth = Design.ticket.width - Self.stubWidth
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(request.origin.project)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if store.sameProjectCount > 1 {
                        Text("\(store.sameProjectCount) requests").font(.system(size: 11)).foregroundStyle(theme.quiet).fixedSize()
                    }
                }
                if let question = store.question {
                    Heading(text: Request.visible(question.text), note: store.step, theme: theme)
                    OptionList(store: store, request: request, question: question, theme: theme)
                } else {
                    FinishedLine(request: request, theme: theme)
                    CodeWell(request: request, isOpen: store.showsAllText, theme: theme, width: mainWidth - 34)
                }
                HStack(alignment: .top, spacing: 16) {
                    field("Folder", request.origin.path, cut: .head)
                    if let branch = request.origin.branch { field("Branch", branch, cut: .middle) }
                    if let source = request.origin.source { field("From", source, cut: .tail) }
                }
                OtherProjects(store: store, theme: theme)
            }
            .padding(.leading, 18).padding(.trailing, 16).padding(.vertical, 14)
            .frame(width: mainWidth, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            stub
        }
        .fixedSize(horizontal: false, vertical: true)
        .unlessAtNotch {
            $0.background(theme.body)
                .clipShape(TicketShape(stub: Self.stubWidth))
                .compositingGroup()
                .shadow(color: .black.opacity(0.28), radius: 9, y: 4)
        }
    }

    private var stub: some View {
        let color = Theme.tab(request.origin.project)
        return VStack(spacing: 7) {
            Countdown(store: store) { left in
                VStack(spacing: -2) {
                    Text("\(Int((left * store.timeout).rounded(.up)))")
                        .font(.system(size: 30, weight: .bold)).monospacedDigit()
                    Text("seconds").font(.system(size: 11))
                }
                .foregroundStyle(.white)
            }
            Spacer(minLength: 0)
            AnswerButtons(store: store, request: request, spacing: 6, vertical: true) {
                CardButtonStyle(theme: Theme(.dark, body: color), isMain: $0, radius: 8, height: 30, fills: true)
            }
        }
        .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 12)
        .frame(width: Self.stubWidth)
        .frame(minHeight: 142, maxHeight: .infinity)
        .unlessAtNotch { $0.background(color) }
        .overlay(alignment: .leading) {
            Path { path in path.move(to: .zero); path.addLine(to: CGPoint(x: 0, y: 2000)) }
                .stroke(theme.body, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.1, 7]))
                .frame(width: 1)
        }
        .environment(\.colorScheme, .dark)
    }

    private func field(_ name: String, _ value: String, cut: Text.TruncationMode) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 10)).foregroundStyle(theme.quiet)
            Text(value).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.ink).truncationMode(cut)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// A rounded rectangle with a notch at each end of the tear line.
private struct TicketShape: Shape {
    let stub: CGFloat

    func path(in rect: CGRect) -> Path {
        let notch: CGFloat = 8, x = rect.maxX - stub
        var holes = Path()
        for y in [rect.minY, rect.maxY] {
            holes.addEllipse(in: CGRect(x: x - notch, y: y - notch, width: 2 * notch, height: 2 * notch))
        }
        return Path(roundedRect: rect, cornerRadius: 16, style: .continuous).subtracting(holes)
    }
}
