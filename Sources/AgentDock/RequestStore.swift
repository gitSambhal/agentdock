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

/// A sound that says what happened, for a user who looks at another window.
enum Cue: String {
    /// The names of macOS sounds.
    case request = "Ping", finished = "Glass"
}

/// The queue of open requests, oldest first, unless the user selects another one. The card shows the first one.
@MainActor
final class RequestStore: ObservableObject {
    static let armDelay: TimeInterval = 0.5
    /// Seconds that a card of a finished answer shows.
    static let finishedTimeout: TimeInterval = 20
    /// The card needs more time to come out of the notch, and the buttons must not move when they start to work.
    static let notchArmDelay: TimeInterval = 0.8

    @Published private(set) var queue: [Request] = []
    /// False for a moment after a new card appears, so that a double-click cannot answer the next request.
    @Published private(set) var armed = false
    @Published private(set) var progress = QuestionProgress()
    /// The countdown is for the visible card, so a waiting request does not run out behind it.
    @Published private(set) var deadline = Date.distantFuture
    @Published var design: Design {
        didSet {
            UserDefaults.standard.set(design.rawValue, forKey: "design")
            onChange?()
        }
    }
    @Published var position: Position {
        didSet {
            UserDefaults.standard.set(position.rawValue, forKey: "position")
            onChange?()
        }
    }
    /// Shows a card when an agent finishes its answer. It is off until the user turns it on.
    @Published var showsFinished: Bool {
        didSet {
            UserDefaults.standard.set(showsFinished, forKey: "showsFinished")
            if !showsFinished { queue.filter(\.isFinished).map(\.id).forEach(drop) }
        }
    }
    /// Turning it on plays the sound of a request, so that the user knows it.
    @Published var playsSounds: Bool {
        didSet {
            UserDefaults.standard.set(playsSounds, forKey: "playsSounds")
            lastCue = nil
            play(.request)
        }
    }
    /// The number of seconds inside the ring that shows the time.
    @Published var showsSeconds: Bool { didSet { UserDefaults.standard.set(showsSeconds, forKey: "showsSeconds") } }
    @Published var hovering = false {
        didSet {
            guard hovering != oldValue else { return }
            if hovering || current?.isFinished == true { keepQuestionOpen() }
            onChange?()
        }
    }
    @Published var paused = false {
        didSet { if paused { queue.map(\.id).forEach { finish($0, .pass) } } }
    }
    var onChange: (() -> Void)?
    var onCue: ((Cue) -> Void)?
    /// Requests that arrive together make one sound.
    private static let cuePause: TimeInterval = 1.5
    private var lastCue: (cue: Cue, time: Date)?

    private let requestTimeout: TimeInterval
    /// The full time of the visible card.
    var timeout: TimeInterval { current?.isFinished == true ? min(Self.finishedTimeout, requestTimeout) : requestTimeout }
    private var sample: UUID?
    /// A picture cannot draw a scroll view.
    private var isPicture = false
    private var armCount = 0
    private var countdownCount = 0
    /// Answers of a question card that the user put behind another card.
    private var savedProgress: [UUID: QuestionProgress] = [:]
    private var replies: [UUID: (Decision) -> Void] = [:]

    init(timeout: TimeInterval = Wire.appTimeout, design: Design? = nil, position: Position? = nil) {
        requestTimeout = timeout
        showsFinished = UserDefaults.standard.bool(forKey: "showsFinished")
        showsSeconds = UserDefaults.standard.bool(forKey: "showsSeconds")
        playsSounds = UserDefaults.standard.object(forKey: "playsSounds") as? Bool ?? true
        self.design = design ?? Design(rawValue: UserDefaults.standard.string(forKey: "design") ?? "") ?? .folder
        self.position = position ?? Position(rawValue: UserDefaults.standard.string(forKey: "position") ?? "") ?? .dock
    }

    /// A store with the sample card, for the thumbnail of a design.
    static func thumbnail(of design: Design, position: Position = .dock) -> RequestStore {
        let store = RequestStore(design: design, position: position)
        store.isPicture = true
        store.showSample()
        store.armed = true
        store.deadline = Date().addingTimeInterval(store.timeout * 0.7)
        return store
    }

    var current: Request? { queue.first }

    /// The card shows all of the command or change. At the notch the top edge stays in place, so a card that opens
    /// later would move the buttons under the pointer.
    var isOpen: Bool { hovering || position == .notch }

    var showsAllText: Bool { !isPicture && isOpen }

    /// Only some cards have a ring for the time. The others have a line or a number.
    var hasRing: Bool { position == .notch || design == .liquid || design == .island }

    /// The question that the card shows now.
    var question: Question? {
        guard let current, current.questions.indices.contains(progress.index) else { return nil }
        return current.questions[progress.index]
    }

    /// For example "1 of 3". Nil when there is only one question.
    var step: String? {
        guard let current, current.questions.count > 1 else { return nil }
        return "\(progress.index + 1) of \(current.questions.count)"
    }

    /// The number of requests in the visible project, with the visible one.
    var sameProjectCount: Int { queue.filter { $0.origin.project == current?.origin.project }.count }

    /// The other projects that wait, with their first request.
    var waitingProjects: [(name: String, count: Int, first: UUID)] {
        var groups: [(name: String, count: Int, first: UUID)] = []
        for request in queue where request.origin.project != current?.origin.project {
            if let index = groups.firstIndex(where: { $0.name == request.origin.project }) {
                groups[index].count += 1
            } else {
                groups.append((request.origin.project, 1, request.id))
            }
        }
        return groups
    }

    /// Shows what a design looks like. The answer goes nowhere, and a real request replaces the sample.
    func showSample(finished: Bool = false) {
        let json = finished
            ? #"{"hook_event_name":"Stop","cwd":"/Sample","last_assistant_message":"This is a sample. A click on a real card opens its session."}"#
            : #"{"tool_name":"Bash","cwd":"/Sample","tool_input":{"command":"echo This is a sample. It runs nothing."}}"#
        guard current == nil, let request = Request(json: Data(json.utf8)) else { return }
        add(request) { _ in }
        if current?.id == request.id { sample = request.id }
    }

    func add(_ request: Request, reply: @escaping (Decision) -> Void) {
        guard !paused else { return reply(.pass) }
        if let sample { drop(sample) }
        replies[request.id] = reply
        // An agent that waits is more important than one that finished.
        update { $0.insert(request, at: $0.firstIndex(where: \.isFinished) ?? $0.endIndex) }
        play(.request)
    }

    func addFinished(_ request: Request) {
        guard showsFinished, !paused else { return }
        if let sample { drop(sample) }
        // Only the last answer of a session is new.
        queue.filter { $0.isFinished && $0.session != nil && $0.session == request.session }.map(\.id).forEach(drop)
        replies[request.id] = { _ in }
        update { $0.append(request) }
        // Behind a request nobody can see it, so it stays silent.
        if current?.isFinished == true { play(.finished) }
    }

    private func play(_ cue: Cue) {
        guard playsSounds else { return }
        if let lastCue, lastCue.cue == cue, Date().timeIntervalSince(lastCue.time) < Self.cuePause { return }
        lastCue = (cue, Date())
        onCue?(cue)
    }

    /// A click on the card of a finished answer.
    func openSession(_ id: UUID) {
        guard armed, let current, current.id == id, current.isFinished else { return }
        current.link?.open()
        finish(id, .pass)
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
        if sample == id { sample = nil }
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
        if let current, current.isFinished || !current.questions.isEmpty { startCountdown() }
    }

    private func startCountdown() {
        countdownCount += 1
        guard let id = current?.id else { return }
        let count = countdownCount
        // The user reads the answer. The time starts again when the mouse leaves the card.
        guard !(hovering && current?.isFinished == true) else { return deadline = .distantFuture }
        deadline = Date().addingTimeInterval(timeout)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            if self?.countdownCount == count { self?.finish(id, .pass) }
        }
    }

    private func arm() {
        armed = false
        armCount += 1
        let count = armCount
        DispatchQueue.main.asyncAfter(deadline: .now() + (position == .notch ? Self.notchArmDelay : Self.armDelay)) { [weak self] in
            guard let self, self.armCount == count, self.current != nil else { return }
            self.armed = true
        }
    }
}
