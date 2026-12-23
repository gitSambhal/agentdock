import SwiftUI

/// The front tab is the project of the visible request. A click on a tab behind it shows that project's request.
struct TabRow: View {
    private static let maxBehind = 3
    @ObservedObject var store: RequestStore
    let current: Request

    var body: some View {
        let groups = waiting
        HStack(alignment: .bottom, spacing: -7) {
            tab(current.origin.project, count: sameProject, isFront: true)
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
                    .padding(.leading, 14).padding(.bottom, 4)
                    .accessibilityLabel("\(groups.count - Self.maxBehind) more projects")
            }
        }
    }

    /// The number of requests in the visible project, with the visible one.
    private var sameProject: Int { store.queue.filter { $0.origin.project == current.origin.project }.count }

    private var waiting: [(name: String, count: Int, first: UUID)] {
        var groups: [(name: String, count: Int, first: UUID)] = []
        for request in store.queue where request.origin.project != current.origin.project {
            if let index = groups.firstIndex(where: { $0.name == request.origin.project }) {
                groups[index].count += 1
            } else {
                groups.append((request.origin.project, 1, request.id))
            }
        }
        return groups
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
        .padding(.leading, isFront ? 12 : 16).padding(.trailing, 16)
        .frame(height: isFront ? 24 : 19)
        .background(TabShape(flaresLeft: !isFront).fill(Theme.tab(name)).brightness(isFront ? 0 : -0.1))
        .contentShape(Rectangle())
        .frame(maxWidth: isFront ? 160 : 110, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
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

/// The edge between the tab and the card. It gets shorter toward the tab as the time runs out.
struct CountdownLine: View {
    @ObservedObject var store: RequestStore
    let tint: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let left = min(1, max(0, store.deadline.timeIntervalSince(context.date) / store.timeout))
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    tint.opacity(0.25)
                    tint.frame(width: area.size.width * left)
                }
            }
        }
        .frame(height: 3)
        .accessibilityElement()
        .accessibilityLabel("Time left")
        .accessibilityValue("\(store.secondsLeft(at: .now)) seconds")
    }
}
