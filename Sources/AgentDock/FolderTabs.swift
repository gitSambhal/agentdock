import SwiftUI

/// The front tab is the project of the visible request. A click on a tab behind it shows that project's request.
struct TabRow: View {
    private static let maxBehind = 2
    @ObservedObject var store: RequestStore
    let current: Request
    @Environment(\.isAtNotch) private var isAtNotch

    var body: some View {
        let groups = store.waitingProjects
        // At the notch there is no folder below the tabs, so they are separate labels.
        HStack(alignment: isAtNotch ? .center : .bottom, spacing: isAtNotch ? 6 : -7) {
            tab(current.origin.project, count: store.sameProjectCount, isFront: true)
                // The user answers for this project, so its name stays as long as possible.
                .frame(maxWidth: 170, alignment: .leading).fixedSize(horizontal: true, vertical: false)
                .zIndex(1)
            ForEach(Array(groups.prefix(Self.maxBehind)), id: \.name) { group in
                Button { store.bringForward(group.first) } label: { tab(group.name, count: group.count, isFront: false) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show request from \(group.name)")
            }
            if groups.count > Self.maxBehind {
                Text("+\(groups.count - Self.maxBehind)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Color(hex: 0x4A4F59), in: Capsule())
                    .fixedSize()
                    .padding(.leading, isAtNotch ? 0 : 14).padding(.bottom, isAtNotch ? 0 : 4)
                    .accessibilityLabel("\(groups.count - Self.maxBehind) more projects")
            }
        }
        .padding(.horizontal, isAtNotch ? 12 : 0).padding(.top, isAtNotch ? 6 : 0)
        // The tabs share the width of the card, so the names behind get shorter and never push the card.
        .frame(width: Design.folder.width, alignment: .leading)
    }

    private func tab(_ name: String, count: Int, isFront: Bool) -> some View {
        HStack(spacing: 7) {
            Text(name).lineLimit(1).truncationMode(.middle)
            if count > 1 {
                Text("\(count)").monospacedDigit().opacity(0.85).accessibilityLabel("\(count) requests")
            }
        }
        .font(.system(size: isFront ? 12 : 11, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.leading, isFront || isAtNotch ? 12 : 16).padding(.trailing, isAtNotch ? 12 : 16)
        .frame(height: isFront ? 24 : 19)
        .background {
            if isAtNotch { Capsule().fill(Theme.tab(name)) } else { TabShape(flaresLeft: !isFront).fill(Theme.tab(name)).brightness(isFront ? 0 : -0.1) }
        }
        .contentShape(Rectangle())
    }
}

/// A folder tab with a wide foot. The front tab has a straight left side, in line with the card.
struct TabShape: Shape {
    let flaresLeft: Bool

    func path(in rect: CGRect) -> Path {
        let foot: CGFloat = 7, corner: CGFloat = 8
        let left = rect.minX + (flaresLeft ? foot : 0), right = rect.maxX - foot
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        if flaresLeft {
            path.addQuadCurve(to: CGPoint(x: left, y: rect.maxY - foot), control: CGPoint(x: left, y: rect.maxY))
        }
        path.addLine(to: CGPoint(x: left, y: rect.minY + corner))
        path.addQuadCurve(to: CGPoint(x: left + corner, y: rect.minY), control: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: right - corner, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: right, y: rect.minY + corner), control: CGPoint(x: right, y: rect.minY))
        path.addLine(to: CGPoint(x: right, y: rect.maxY - foot))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: right, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
