import SwiftUI

/// Shows one multiple-choice question at a time. The panel gives it the height of its content.
struct QuestionView: View {
    static let width: CGFloat = 440
    @ObservedObject var store: RequestStore
    let request: Request

    var body: some View {
        if request.questions.indices.contains(store.progress.index) {
            content(request.questions[store.progress.index])
                .frame(width: Self.width)
        }
    }

    private func content(_ question: Question) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                CountdownRing(deadline: request.deadline, symbol: "questionmark", size: 28)
                Text(request.project)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if request.questions.count > 1 {
                    Text("\(store.progress.index + 1) of \(request.questions.count)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
                QueueCount(store: store)
            }
            Text(Request.visible(question.text))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                ForEach(question.options.indices, id: \.self) { option(question, $0) }
            }
            HStack {
                Button("Answer in the session") { store.leaveToSession(request.id) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                if question.multiSelect {
                    Button { store.confirmSelection(request.id) } label: {
                        Text("Done")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.navy)
                            .padding(.horizontal, 14).padding(.vertical, 5)
                            .background(Color.sky, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.progress.selected.isEmpty)
                    .opacity(store.progress.selected.isEmpty ? 0.4 : 1)
                }
            }
        }
        .padding(16)
        .opacity(store.armed ? 1 : 0.75)
    }

    private func option(_ question: Question, _ index: Int) -> some View {
        let option = question.options[index]
        let selected = store.progress.selected.contains(index)
        return Button { store.choose(request.id, index) } label: {
            HStack(spacing: 10) {
                if question.multiSelect {
                    Image(systemName: selected ? "checkmark.square.fill" : "square")
                        .foregroundStyle(selected ? Color.sky : .white.opacity(0.6))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(Request.visible(option.label))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    if !option.description.isEmpty {
                        Text(Request.visible(option.description))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.white.opacity(selected ? 0.18 : 0.09), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
