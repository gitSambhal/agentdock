@testable import AgentDock
import AgentDockShared
import XCTest

/// Runs the real hook binary against a real server on a temporary socket.
@MainActor
final class HookFlowTests: XCTestCase {
    private var folder = ""
    private var path: String { folder + "/s" }
    private var store = RequestStore()

    override func setUp() async throws {
        folder = "/tmp/agentdock-\(UUID().uuidString.prefix(8))"
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(atPath: folder) }

    private func serve(timeout: TimeInterval = 60) {
        store = RequestStore(timeout: timeout)
        XCTAssertTrue(Server(store: store).start(path: path))
    }

    private func hook(_ command: String = "npm test", tool: String = "Bash", transcript: String = "",
                      input toolInput: [String: Any]? = nil) throws -> (Process, Pipe) {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("AgentDockHook")
        process.arguments = [path]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: [
            "tool_name": tool, "transcript_path": transcript, "cwd": "/x/harbor", "tool_input": toolInput ?? ["command": command]]))
        try input.fileHandleForWriting.close()
        return (process, output)
    }

    private func wait(_ what: String, _ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(condition(), what)
    }

    private func result(_ hook: (Process, Pipe)) async throws -> String {
        try await wait("hook exits") { !hook.0.isRunning }
        XCTAssertEqual(hook.0.terminationStatus, 0)
        return String(decoding: hook.1.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    func testAllowAndDeny() async throws {
        serve()
        for (decision, word) in [(Decision.allow, "allow"), (.deny, "deny")] {
            let run = try hook()
            try await wait("armed") { store.armed }
            store.decide(store.current!.id, decision)
            let output = try await result(run)
            XCTAssertTrue(output.contains("\"behavior\":\"\(word)\""), output)
        }
    }

    func testTimeoutGivesNoDecision() async throws {
        serve(timeout: 0.3)
        let output = try await result(try hook())
        XCTAssertEqual(output, "")
        XCTAssertTrue(store.queue.isEmpty)
    }

    func testClosedAppGivesNoDecision() async throws {
        let output = try await result(try hook())
        XCTAssertEqual(output, "")
    }

    func testPausedGivesNoDecision() async throws {
        serve()
        store.paused = true
        let output = try await result(try hook())
        XCTAssertEqual(output, "")
    }

    private static let twoQuestions: [String: Any] = ["questions": [
        ["question": "Which one?", "header": "Pick", "multiSelect": false,
         "options": [["label": "A", "description": "first"], ["label": "B", "description": "second"]]],
        ["question": "Which ones?", "header": "Many", "multiSelect": true,
         "options": [["label": "X", "description": ""], ["label": "Y", "description": ""], ["label": "Z", "description": ""]]],
    ]]

    func testQuestionsReturnAnswers() async throws {
        serve()
        let run = try hook(tool: "AskUserQuestion", input: Self.twoQuestions)
        try await wait("armed") { store.armed }
        let id = store.current!.id
        store.choose(id, 1)
        store.choose(id, 0)
        XCTAssertEqual(store.progress.index, 1)
        XCTAssertTrue(store.progress.selected.isEmpty, "a double-click must not answer the next question")
        try await wait("armed again") { store.armed }
        store.sendPending(id)
        XCTAssertNotNil(store.current, "an empty selection is not an answer")
        for option in [2, 1, 0, 1] { store.choose(id, option) }
        store.sendPending(id)

        let output = try await result(run)
        let root = try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
        let decision = (root?["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any]
        let updated = decision?["updatedInput"] as? [String: Any]
        XCTAssertEqual(decision?["behavior"] as? String, "allow")
        XCTAssertEqual(updated?["answers"] as? [String: String], ["Which one?": "B", "Which ones?": "X, Z"])
        XCTAssertEqual(updated?["questions"] as? NSArray, Self.twoQuestions["questions"] as? NSArray)
    }

    private func answers(_ output: String) throws -> [String: String]? {
        let root = try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
        let decision = (root?["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any]
        return (decision?["updatedInput"] as? [String: Any])?["answers"] as? [String: String]
    }

    func testTypedAnswers() async throws {
        serve()
        let run = try hook(tool: "AskUserQuestion", input: Self.twoQuestions)
        try await wait("armed") { store.armed }
        let id = store.current!.id
        store.setText(id, "ignored")
        XCTAssertEqual(store.progress.text, "", "text needs an open field")
        store.setTyping(id, true)
        store.setText(id, "  ")
        store.sendPending(id)
        XCTAssertEqual(store.progress.index, 0, "blank text is not an answer")
        store.setText(id, " my own ")
        store.sendPending(id)
        XCTAssertEqual(store.progress.index, 1)
        XCTAssertFalse(store.progress.typing, "the next question must not take the keyboard")
        try await wait("armed again") { store.armed }
        store.choose(id, 1)
        store.setTyping(id, true)
        store.setText(id, "more")
        store.sendPending(id)
        let given = try answers(try await result(run))
        XCTAssertEqual(given, ["Which one?": "my own", "Which ones?": "Y, more"])
    }

    func testActionsRestartTheCountdownOfAQuestion() async throws {
        serve(timeout: 1.5)
        let run = try hook(tool: "AskUserQuestion", input: Self.twoQuestions)
        try await wait("armed") { store.armed }
        let id = store.current!.id
        store.setTyping(id, true)
        for text in ["a", "ab", "abc"] {
            try await Task.sleep(for: .seconds(0.8))
            store.setText(id, text)
        }
        XCTAssertEqual(store.current?.id, id, "the card must stay while the user types")
        let output = try await result(run)
        XCTAssertEqual(output, "", "without actions, the session takes over")
    }

    func testWaitingRequestGetsItsFullTime() async throws {
        serve(timeout: 1)
        let first = try hook("one")
        try await wait("first") { store.queue.count == 1 }
        let second = try hook("two")
        _ = try await result(first)
        try await Task.sleep(for: .seconds(0.6))
        XCTAssertEqual(store.current?.preview, "two")
        _ = try await result(second)
    }

    func testQuestionLeftToSessionGivesNoDecision() async throws {
        serve()
        let run = try hook(tool: "AskUserQuestion", input: Self.twoQuestions)
        try await wait("armed") { store.armed }
        store.leaveToSession(store.current!.id)
        let output = try await result(run)
        XCTAssertEqual(output, "")
    }

    func testPlansAndPreviewsStayInTheSession() async throws {
        serve()
        let preview: [String: Any] = ["questions": [["question": "Q", "options": [["label": "A", "preview": "code"]]]]]
        for (tool, input) in [("ExitPlanMode", ["plan": "x"]), ("AskUserQuestion", preview)] {
            let output = try await result(try hook(tool: tool, input: input))
            XCTAssertEqual(output, "")
        }
    }

    func testKilledHookRemovesCard() async throws {
        serve()
        let run = try hook()
        try await wait("card") { store.current != nil }
        run.0.terminate()
        try await wait("card is gone") { store.current == nil }
    }

    func testAnswerInTerminalRemovesCard() async throws {
        serve()
        let file = folder + "/transcript.jsonl"
        func append(_ block: [String: Any]) throws {
            let handle = FileHandle(forWritingAtPath: file)!
            try handle.seekToEnd()
            handle.write(try JSONSerialization.data(withJSONObject: ["message": ["content": [block]]]) + Data([0x0A]))
        }
        func call(_ id: String, _ command: String) throws {
            try append(["type": "tool_use", "id": id, "name": "Bash", "input": ["command": command]])
        }
        func finish(_ id: String) throws { try append(["type": "tool_result", "tool_use_id": id]) }
        FileManager.default.createFile(atPath: file, contents: nil)
        // The same command ran before, and another call finishes while the card waits.
        try call("old", "npm test"); try finish("old")
        try call("other", "ls")
        // The hook input can have default values that the transcript does not have.
        let run = try hook(transcript: file, input: ["command": "npm test", "replace_all": false])
        try await wait("card") { store.current != nil }
        try call("new", "npm test"); try finish("other")
        try await Task.sleep(for: .seconds(1.2))
        XCTAssertNotNil(store.current, "other results must not remove the card")
        try finish("new")
        try await wait("card is gone") { store.current == nil }
        let output = try await result(run)
        XCTAssertEqual(output, "")
    }

    func testQueueIsOldestFirstAndGuardsDoubleClick() async throws {
        serve()
        let first = try hook("one")
        try await wait("first") { store.queue.count == 1 }
        let second = try hook("two")
        try await wait("both") { store.queue.count == 2 && store.armed }
        let ids = store.queue.map(\.id)
        store.decide(ids[1], .allow)
        XCTAssertEqual(store.queue.count, 2, "only the visible request accepts clicks")
        store.decide(ids[0], .allow)
        store.decide(ids[1], .allow)
        XCTAssertEqual(store.current?.preview, "two", "a double-click must not answer the next request")
        _ = try await result(first)
        try await wait("armed again") { store.armed }
        store.decide(ids[1], .deny)
        let output = try await result(second)
        XCTAssertTrue(output.contains("deny"))
    }
}

final class RequestTests: XCTestCase {
    private func request(_ tool: String, _ input: [String: Any]) -> Request {
        let json = try! JSONSerialization.data(withJSONObject: ["tool_name": tool, "cwd": "/x/harbor", "tool_input": input])
        return Request(json: json)!
    }

    func testCommandKeepsAllLines() {
        let r = request("Bash", ["command": "ls\nrm -rf x"])
        XCTAssertEqual(r.preview, "ls\nrm -rf x")
        XCTAssertEqual(r.origin.project, "harbor")
    }

    func testHiddenCharactersAreVisible() {
        XCTAssertEqual(request("Bash", ["command": "ls\u{202E}\r;x"]).preview, "ls⟨U+202E⟩⟨U+D⟩;x")
    }

    func testEditShowsPathAndChange() {
        let r = request("Edit", ["file_path": "/x/harbor/a/b.ts", "old_string": "1\n", "new_string": "2\n3"])
        XCTAssertEqual(r.preview, "a/b.ts\n1 removed, 2 added")
        XCTAssertEqual(r.detail, "/x/harbor/a/b.ts\n- 1\n+ 2\n+ 3")
    }

    func testOriginFindsRepositoryWorktreeAndTitle() throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: base) }
        let main = base.appendingPathComponent("harbor"), tree = base.appendingPathComponent("wt")
        let treeGit = main.appendingPathComponent(".git/worktrees/wt")
        for folder in [main.appendingPathComponent("api/src"), treeGit, tree] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try "ref: refs/heads/feat/login\n".write(to: main.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        try "0123abcd\n".write(to: treeGit.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        try "gitdir: \(treeGit.path)\n".write(to: tree.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        let transcript = base.appendingPathComponent("t.jsonl")
        try #"{"type":"custom-title","customTitle":"Mine"}\#n{"type":"ai-title","aiTitle":"Generated"}\#n"#
            .write(to: transcript, atomically: true, encoding: .utf8)

        let inside = Origin(root: ["cwd": main.path + "/api/src", "transcript_path": transcript.path,
                                   "agentdock_app": "iTerm", "agent_type": "Explore"])
        XCTAssertEqual(inside.project, "harbor")
        XCTAssertEqual(inside.branch, "feat/login")
        XCTAssertEqual(inside.session, "Mine")
        XCTAssertEqual(inside.source, "iTerm, Explore agent")
        let worktree = Origin(root: ["cwd": tree.path])
        XCTAssertEqual(worktree.project, "harbor")
        XCTAssertNil(worktree.branch)
        XCTAssertNil(worktree.source)
    }

    @MainActor
    func testTabBringsRequestForwardAndKeepsAnswers() async throws {
        let store = RequestStore()
        let question: [String: Any] = ["question": "Q", "options": [["label": "A"]]]
        var second = question; second["question"] = "R"
        let ask = request("AskUserQuestion", ["questions": [question, second]]), run = request("Bash", ["command": "ls"])
        store.add(ask) { _ in }
        store.add(run) { _ in }
        try await Task.sleep(for: .seconds(0.7))
        store.choose(ask.id, 0)
        store.bringForward(run.id)
        XCTAssertEqual(store.current?.id, run.id)
        XCTAssertFalse(store.armed, "a click on a tab must not also answer")
        try await Task.sleep(for: .seconds(0.7))
        store.decide(run.id, .deny)
        XCTAssertEqual(store.progress.index, 1)
        XCTAssertEqual(store.progress.answers, ["Q": "A"])
    }

    func testProjectsGetDifferentColorsAndKeepThem() {
        let name = "agentdock-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let first = ["a", "b", "c"].map { Theme.tabIndex($0, count: 3, defaults: defaults) }
        XCTAssertEqual(Set(first).count, 3)
        XCTAssertEqual(["a", "b", "c"].map { Theme.tabIndex($0, count: 3, defaults: defaults) }, first)
    }

    func testCardMovesAboveAWideDock() {
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = NSRect(x: 0, y: 90, width: 1512, height: 860)
        XCTAssertTrue(DockPlace.place(screen: screen, visible: visible, dockWidth: 500).isBesideDock)
        let above = DockPlace.place(screen: screen, visible: visible, dockWidth: 1300)
        XCTAssertFalse(above.isBesideDock)
        XCTAssertGreaterThanOrEqual(above.origin.y, 90)
    }
}
