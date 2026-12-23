import AgentDockShared
import Foundation

struct QuestionProgress {
    var index = 0
    var selected: Set<Int> = []
    /// The user opened the text field. Only then can the card take the keyboard.
    var typing = false
    var text = ""
    var answers: [String: String] = [:]
}

/// The queue of open requests, oldest first, unless the user selects another one. The card shows the first one.
@MainActor
final class RequestStore: ObservableObject {
    static let armDelay: TimeInterval = 0.5

    @Published private(set) var queue: [Request] = []
    /// False for a moment after a new card appears, so that a double-click cannot answer the next request.
    @Published private(set) var armed = false
    @Published private(set) var progress = QuestionProgress()
    /// The countdown is for the visible card, so a waiting request does not run out behind it.
    @Published private(set) var deadline = Date.distantFuture
    @Published var hovering = false {
        didSet {
            if hovering { keepQuestionOpen() }
            onChange?()
        }
    }
    @Published var paused = false {
        didSet { if paused { queue.map(\.id).forEach { finish($0, .pass) } } }
    }
    var onChange: (() -> Void)?

    let timeout: TimeInterval
    private var armCount = 0
    private var countdownCount = 0
    /// Answers of a question card that the user put behind another card.
    private var savedProgress: [UUID: QuestionProgress] = [:]
    private var replies: [UUID: (Decision) -> Void] = [:]

    init(timeout: TimeInterval = Wire.appTimeout) { self.timeout = timeout }

    var current: Request? { queue.first }

    func add(_ request: Request, reply: @escaping (Decision) -> Void) {
        guard !paused else { return reply(.pass) }
        replies[request.id] = reply
        update { $0.append(request) }
    }

    /// A click on the tab of a waiting request.
    func bringForward(_ id: UUID) {
        guard let index = queue.firstIndex(where: { $0.id == id }) else { return }
        update { $0.insert($0.remove(at: index), at: 0) }
    }

    func secondsLeft(at date: Date) -> Int {
        Int(min(timeout, max(0, deadline.timeIntervalSince(date))).rounded(.up))
    }

    /// A click on the card.
    func decide(_ id: UUID, _ decision: Decision) {
        guard armed, current?.id == id else { return }
        finish(id, decision)
    }

    /// A click on an option. A single-choice question is then complete.
    func choose(_ id: UUID, _ option: Int) {
        guard let question = openQuestion(id), question.options.indices.contains(option) else { return }
        if question.multiSelect {
            progress.selected.formSymmetricDifference([option])
            keepQuestionOpen()
        } else {
            answer(id, question, question.options[option].label)
        }
    }

    func setTyping(_ id: UUID, _ typing: Bool) {
        guard openQuestion(id) != nil else { return }
        progress.typing = typing
        if !typing { progress.text = "" }
        keepQuestionOpen()
        onChange?()
    }

    func setText(_ id: UUID, _ text: String) {
        guard current?.id == id, progress.typing, text != progress.text else { return }
        progress.text = text
        keepQuestionOpen()
    }

    /// The selected labels and the typed text. Empty when there is no answer to send.
    var pendingAnswer: String {
        guard let current, current.questions.indices.contains(progress.index) else { return "" }
        let labels = progress.selected.sorted().map { current.questions[progress.index].options[$0].label }
        let text = progress.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Claude Code expects a multiple selection in one string.
        return (labels + (text.isEmpty ? [] : [text])).joined(separator: ", ")
    }

    func sendPending(_ id: UUID) {
        guard let question = openQuestion(id), !pendingAnswer.isEmpty else { return }
        answer(id, question, pendingAnswer)
    }

    func leaveToSession(_ id: UUID) { decide(id, .pass) }

    private func openQuestion(_ id: UUID) -> Question? {
        guard armed, let current, current.id == id, current.questions.indices.contains(progress.index) else { return nil }
        return current.questions[progress.index]
    }

    private func answer(_ id: UUID, _ question: Question, _ text: String) {
        progress.answers[question.text] = text
        guard progress.index + 1 < current?.questions.count ?? 0 else { return finish(id, .answers(progress.answers)) }
        progress = QuestionProgress(index: progress.index + 1, answers: progress.answers)
        arm()
        startCountdown()
        onChange?()
    }

    /// The hook closed the connection: someone answered in the terminal, or the session ended.
    func drop(_ id: UUID) {
        guard replies.removeValue(forKey: id) != nil else { return }
        savedProgress[id] = nil
        update { $0.removeAll { $0.id == id } }
    }

    private func finish(_ id: UUID, _ decision: Decision) {
        replies[id]?(decision)
        drop(id)
    }

    private func update(_ change: (inout [Request]) -> Void) {
        let before = current?.id
        change(&queue)
        if current?.id != before {
            if let before, queue.contains(where: { $0.id == before }) {
                progress.typing = false
                progress.text = ""
                savedProgress[before] = progress
            }
            progress = current.flatMap { savedProgress.removeValue(forKey: $0.id) } ?? QuestionProgress()
            arm()
            startCountdown()
        }
        onChange?()
    }

    private func keepQuestionOpen() {
        if current?.questions.isEmpty == false { startCountdown() }
    }

    private func startCountdown() {
        countdownCount += 1
        guard let id = current?.id else { return }
        let count = countdownCount
        deadline = Date().addingTimeInterval(timeout)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            if self?.countdownCount == count { self?.finish(id, .pass) }
        }
    }

    private func arm() {
        armed = false
        armCount += 1
        let count = armCount
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.armDelay) { [weak self] in
            guard let self, self.armCount == count, self.current != nil else { return }
            self.armed = true
        }
    }
}
