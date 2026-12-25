@testable import AgentDock
import AgentDockShared
import SwiftUI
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

    /// Runs the hook as Claude Code does after an answer.
    private func finish(_ message: String, session: String, entrypoint: String = "cli",
                        environment: [String: String] = [:]) throws -> (Process, Pipe) {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("AgentDockHook")
        process.arguments = [path]
        process.environment = ["CLAUDE_CODE_ENTRYPOINT": entrypoint, "TERM_PROGRAM": "iTerm.app",
                               "__CFBundleIdentifier": "com.googlecode.iterm2", "ITERM_SESSION_ID": "w0t1p0:\(session)"]
        if !environment.isEmpty { process.environment = environment }
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: [
            "hook_event_name": "Stop", "session_id": session, "cwd": "/x/harbor", "last_assistant_message": message]))
        try input.fileHandleForWriting.close()
        return (process, output)
    }

    func testFinishedAnswers() async throws {
        serve()
        let session = UUID().uuidString, other = UUID().uuidString
        store.showsFinished = false
        var output = try await result(try finish("One", session: session))
        XCTAssertEqual(output, "", "any output could change what the session does")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(store.current, "the option is off")

        store.showsFinished = true
        defer { UserDefaults.standard.removeObject(forKey: "showsFinished") }
        _ = try await result(try finish("From a script", session: other, entrypoint: "sdk-cli"))
        output = try await result(try finish("## **Two** `tests` pass\n\nMore", session: session))
        XCTAssertEqual(output, "")
        try await wait("card stays after the hook exits") { store.armed && store.current?.isFinished == true }
        XCTAssertEqual(store.queue.count, 1, "a script has no session to open")
        XCTAssertEqual(store.current?.preview, "More", "a heading is not a summary")
        XCTAssertEqual(store.current?.detail, "Two tests pass\n\nMore")
        XCTAssertEqual(store.current?.origin.source, "iTerm")
        XCTAssertEqual(store.current?.link?.iterm, session)
        XCTAssertEqual(store.timeout, RequestStore.finishedTimeout)

        _ = try await result(try finish("Rex", session: session, environment: ["TERM_PROGRAM": "rex", "REX_BLOCK": "block:\(session.lowercased())"]))
        try await wait("Rex has no app id in its sessions") { store.current?.link?.app == "com.superlogical.rex" }
        XCTAssertEqual(store.current?.link?.rex, "block:\(session.lowercased())")
        XCTAssertEqual(store.current?.origin.source, "Rex")

        _ = try await result(try finish("Three", session: session))
        try await wait("new answer replaces the old one") { store.queue.map(\.preview) == ["Three"] }
        _ = try hook("npm test")
        try await wait("a waiting agent comes first") { store.queue.map(\.preview) == ["npm test", "Three"] }
        XCTAssertEqual(store.timeout, 60)
        store.showsFinished = false
        XCTAssertEqual(store.queue.map(\.preview), ["npm test"])
        store.paused = true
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
    /// The summary comes from the answer, and the text below it does not repeat it.
    func testAnswerSummary() {
        func check(_ markdown: String, _ summary: String, _ rest: String, line: UInt = #line) {
            let answer = Answer(markdown: markdown)
            XCTAssertEqual(answer.plainSummary, summary, line: line)
            XCTAssertEqual(String(answer.rest.characters), rest, line: line)
        }
        check("Done", "Done", "")
        check("**Fixed.** The `a` test passes.\n\n- one\n- two", "Fixed. The a test passes.", "• one\n• two")
        check("# Result\n\nIt works.", "It works.", "Result\n\nIt works.")
        check("Long story.\n\n**TL;DR:** It works.", "It works.", "Long story.\n\nTL;DR: It works.")
        check("Long story.\n\n## Summary\n\nIt works.", "It works.", "Long story.\n\nSummary\n\nIt works.")
        check("Summary of the files is below.\n\nMore", "Summary of the files is below.", "More")
        check("I made two changes:\n\n- one\n- two\n\nEnd", "I made two changes:\n\n• one\n• two", "End")
        check("```\n# no heading\n\n**x**\n```\n\nIt works.", "It works.", "# no heading\n\n**x**\n\nIt works.")
        check("Ok.\n\n| A | B |\n|---|:-:|\n| 1 | **2** |", "Ok.", "A | B\n1 | 2")
        check("## Only a heading", "Only a heading", "")

        let sentence = "This sentence has some words in it. "
        let long = Answer(markdown: String(repeating: sentence, count: 20))
        XCTAssertLessThanOrEqual(long.plainSummary.count, Answer.maxSummary)
        XCTAssertTrue(long.plainSummary.hasSuffix("in it."))
        XCTAssertTrue(String(long.rest.characters).hasPrefix("This sentence"))
        let words = Answer(markdown: String(repeating: "word ", count: 100))
        XCTAssertTrue(words.plainSummary.hasSuffix("word…"))
        XCTAssertEqual(words.rest, words.text, "a cut sentence shows again in full")
        XCTAssertTrue(Answer(markdown: "a\u{202E}b").plain.contains("U+202E"))
        XCTAssertTrue(Answer(markdown: "[a](https://example.com)").text.runs.allSatisfy { $0.link == nil })
        XCTAssertTrue(Answer(markdown: String(repeating: "x", count: 20_005)).plain.contains("5 more characters"))
    }

    /// The card stays open while the user reads, and a long answer does not make the card too high.
    @MainActor func testReadingAnswer() async throws {
        let showed = UserDefaults.standard.object(forKey: "showsFinished")
        defer { UserDefaults.standard.set(showed, forKey: "showsFinished") }
        func answer(_ text: String) throws -> Request {
            try XCTUnwrap(Request(json: JSONSerialization.data(withJSONObject: [
                "hook_event_name": "Stop", "session_id": "a", "cwd": "/a", "last_assistant_message": text])))
        }
        for position in [Position.dock, .notch] {
            for design in Design.allCases {
                func height(_ text: String, hovering: Bool) throws -> CGFloat {
                    let store = RequestStore(design: design, position: position)
                    store.showsFinished = true
                    store.addFinished(try answer(text))
                    store.hovering = hovering
                    let card = position == .notch ? AnyView(NotchCard(store: store)) : AnyView(DesignedCard(store: store))
                    let size = NSHostingView(rootView: card).fittingSize
                    if hovering || design != .island { XCTAssertEqual(size.width, design.width, "\(design)") }
                    return size.height
                }
                let long = "It works.\n\n" + String(repeating: "A line of the answer.\n\n", count: 80)
                let short = try height("It works.", hovering: true), open = try height(long, hovering: true)
                XCTAssertGreaterThan(open, short + 60, "\(design)")
                XCTAssertLessThan(open, short + 290, "\(design)")
                XCTAssertLessThan(try height("It works.\n\nYes.", hovering: true), open, "\(design)")
            }
        }
        let store = RequestStore(timeout: 0.2)
        store.showsFinished = true
        store.addFinished(try answer("It works."))
        store.hovering = true
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNotNil(store.current, "the user reads")
        store.hovering = false
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(store.current)
    }

    /// A request and a finished answer have different sounds, and requests that arrive together make one.
    @MainActor func testSounds() throws {
        let before = UserDefaults.standard.object(forKey: "playsSounds")
        defer { UserDefaults.standard.set(before, forKey: "playsSounds") }
        UserDefaults.standard.removeObject(forKey: "playsSounds")
        let command = #"{"tool_name":"Bash","cwd":"/a","tool_input":{"command":"ls"}}"#
        let answer = #"{"hook_event_name":"Stop","cwd":"/a","last_assistant_message":"Done"}"#
        func request(_ json: String) throws -> Request { try XCTUnwrap(Request(json: Data(json.utf8))) }
        func cues(_ use: (RequestStore) throws -> Void) rethrows -> [Cue] {
            let store = RequestStore()
            let showedFinished = store.showsFinished
            store.showsFinished = true
            defer { store.showsFinished = showedFinished }
            var cues: [Cue] = []
            store.onCue = { cues.append($0) }
            try use(store)
            return cues
        }
        XCTAssertEqual(try cues { for _ in 0..<3 { $0.add(try request(command)) { _ in } } }, [.request])
        XCTAssertEqual(try cues { $0.addFinished(try request(answer)) }, [.finished])
        XCTAssertEqual(try cues { $0.add(try request(command)) { _ in }; $0.addFinished(try request(answer)) }, [.request])
        XCTAssertEqual(try cues { $0.addFinished(try request(answer)); $0.add(try request(command)) { _ in } }, [.finished, .request])
        XCTAssertEqual(try cues { $0.paused = true; $0.add(try request(command)) { _ in } }, [])
        XCTAssertEqual(try cues { $0.playsSounds = false; $0.add(try request(command)) { _ in } }, [])
        XCTAssertEqual(cues { $0.playsSounds = true }, [.request])
        for cue in [Cue.request, .finished] { XCTAssertNotNil(NSSound(named: cue.rawValue)) }
    }

    /// Many projects with long names must not make a card wider than its design, or the notch cuts it.
    @MainActor func testLongNamesKeepTheWidth() throws {
        let names = ["agentdock-test-3", "a-very-long-project-name-that-never-ends", "agentdock-test-2", "agentdock-test", "web"]
        for design in Design.allCases {
            let store = RequestStore(design: design, position: .notch)
            for name in names {
                let json = #"{"tool_name":"Bash","cwd":"/\#(name)","agentdock_app":"Claude app","tool_input":{"command":"ls"}}"#
                store.add(try XCTUnwrap(Request(json: Data(json.utf8)))) { _ in }
            }
            XCTAssertEqual(NSHostingView(rootView: NotchCard(store: store)).fittingSize.width, design.width, design.title)
        }
    }

    /// The menu offers the seconds only where a card has a ring, and the app keeps the choice.
    @MainActor func testSecondsInTheRing() {
        let before = UserDefaults.standard.object(forKey: "showsSeconds")
        defer { UserDefaults.standard.set(before, forKey: "showsSeconds") }
        XCTAssertTrue(RequestStore(design: .rail, position: .notch).hasRing)
        XCTAssertTrue(RequestStore(design: .liquid, position: .dock).hasRing)
        XCTAssertFalse(RequestStore(design: .rail, position: .dock).hasRing)
        for on in [true, false] {
            RequestStore().showsSeconds = on
            XCTAssertEqual(RequestStore().showsSeconds, on)
        }
    }

    /// Projects with similar names must not get the same two letters.
    @MainActor func testRailLetters() {
        func letters(_ names: String...) -> [String] { names.map { RailCard.letters($0, among: names) } }
        XCTAssertEqual(letters("harbor", "website"), ["Ha", "We"])
        XCTAssertEqual(letters("agentdock-test", "agentdock-test-2"), ["Ag", "A2"])
        XCTAssertEqual(letters("api-server", "api-web", "api-web-2"), ["As", "Aw", "A2"])
        XCTAssertEqual(letters("a", "", "日本"), ["A", "", "日本"])
    }

    /// The card must fill the notch from side to side, or a black margin shows around its color.
    func testCardFillsTheNotch() {
        let notch = Notch(width: 185, height: 32, hasCamera: true)
        let card = CGSize(width: notch.openWidth + 40, height: 180)
        XCTAssertEqual(notch.openSize(for: card).width, card.width)
        XCTAssertEqual(notch.openSize(for: card).height, notch.height + card.height + Notch.foot)
        XCTAssertGreaterThan(NotchSurface.spare, 0)
    }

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
        XCTAssertTrue(DockPlace.place(screen: screen, visible: visible, dockWidth: 500, width: 340).isBesideDock)
        XCTAssertFalse(DockPlace.place(screen: screen, visible: visible, dockWidth: 500, width: 560).isBesideDock)
        let above = DockPlace.place(screen: screen, visible: visible, dockWidth: 1300, width: 340)
        XCTAssertFalse(above.isBesideDock)
        XCTAssertGreaterThanOrEqual(above.y, 90)
        XCTAssertEqual(above.x(for: 340), 1512 / 2 - 170)
    }

    @MainActor
    func testEachDesignKeepsItsWidthWithLongText() throws {
        let long = String(repeating: "a-long-word ", count: 60)
        let bodies: [[String: Any]] = [
            ["tool_name": "Bash", "cwd": "/a-project-with-a-very-long-name-that-does-not-fit", "tool_input": ["command": long]],
            ["tool_name": "Edit", "cwd": "/b", "tool_input": ["file_path": "/b/" + long, "old_string": long, "new_string": long]],
            ["tool_name": "AskUserQuestion", "cwd": "/c", "tool_input": ["questions": [
                ["question": long, "multiSelect": true, "options": [["label": long, "description": long]]],
            ]]],
        ]
        for design in Design.allCases {
            for index in bodies.indices {
                let store = RequestStore(design: design, position: .dock)
                for offset in bodies.indices {
                    let body = bodies[(index + offset) % bodies.count]
                    store.add(try XCTUnwrap(Request(json: JSONSerialization.data(withJSONObject: body)))) { _ in }
                }
                store.hovering = true
                let size = NSHostingView(rootView: DesignedCard(store: store)).fittingSize
                XCTAssertEqual(size.width, design.width, "\(design) \(index)")
                XCTAssertGreaterThan(size.height, 60)
            }
        }
    }

    @MainActor
    func testDesignIsSaved() {
        // Tests run at the same time, so only this test changes the saved setting.
        RequestStore().design = .rail
        _ = Thumbnail.card(.halo, isDark: false)
        XCTAssertEqual(RequestStore().design, .rail)
        UserDefaults.standard.removeObject(forKey: "design")
        XCTAssertEqual(RequestStore().design, .folder)
    }

    @MainActor
    func testPositionIsSaved() {
        RequestStore(design: .folder).position = .notch
        XCTAssertEqual(RequestStore(design: .folder).position, .notch)
        UserDefaults.standard.removeObject(forKey: "position")
        XCTAssertEqual(RequestStore(design: .folder).position, .dock)
    }

    func testClaudeSessionLink() throws {
        let folder = NSTemporaryDirectory() + UUID().uuidString, id = UUID().uuidString, old = UUID().uuidString
        try FileManager.default.createDirectory(atPath: folder + "/a/b", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        func write(_ name: String, _ entry: [String: Any]) throws {
            try JSONSerialization.data(withJSONObject: entry).write(to: URL(fileURLWithPath: "\(folder)/a/b/local_\(name).json"))
        }
        try write("1", ["sessionId": "local_1", "title": "about \(id)", "cliSessionId": UUID().uuidString])
        try write("2", ["sessionId": "local_2", "cliSessionId": id, "previousCliSessionIds": [old]])
        for session in [id, old] {
            XCTAssertEqual(SessionLink.claudeURL(session: session, folder: folder)?.absoluteString, "claude://code/continue?session=local_2")
        }
        XCTAssertNil(SessionLink.claudeURL(session: UUID().uuidString, folder: folder))
    }

    func testRexLink() {
        let id = UUID().uuidString.lowercased()
        XCTAssertEqual(SessionLink(root: ["agentdock_bundle": "com.superlogical.rex", "agentdock_rex": "block:\(id)"])?.rex, "block:\(id)")
        XCTAssertNil(SessionLink(root: ["agentdock_bundle": "com.superlogical.rex", "agentdock_rex": "--help"])?.rex)
    }

    /// Rex shows tab 2 of 3. The card can belong to a tab before or after it, or to another pane of a tab.
    func testRexPlace() {
        let id = UUID().uuidString.lowercased()
        func place(_ block: String, active: String = "w2", session: String? = nil) -> SessionLink.RexPlace? {
            let tabs = [("w1", ["a"]), ("w2", ["b"]), ("w3", ["c", "d", "e"])].map { window, blocks in
                ["window_id": window, "focused_block_id": blocks.count > 1 ? "d" : blocks[0],
                 "layers": [["blocks": blocks.map { ["block_id": $0] }]]] as [String: Any]
            }
            let json: [String: Any] = ["session_id": session ?? "session:\(id)", "active_window_id": active, "windows": tabs]
            return SessionLink.RexPlace(try! JSONSerialization.data(withJSONObject: json), block: block)
        }
        XCTAssertEqual(["a", "b", "c", "d", "e"].map { place($0)?.tabs }, [-1, 0, 1, 1, 1])
        XCTAssertEqual(["a", "b", "c", "d", "e"].map { place($0)?.panes }, [0, 0, 2, 0, 1])
        XCTAssertEqual(place("c", active: "w1")?.tabs, 2)
        XCTAssertTrue(place("a")?.script.contains("client.tab.previous") == true)
        XCTAssertNil(place("closed"), "a closed pane has no place")
        XCTAssertNil(place("a", session: "\" to quit"))
    }

    func testSessionLinkRejectsOtherValues() {
        let link = SessionLink(root: ["agentdock_bundle": "com.apple.Terminal", "session_id": "x&y", "agentdock_iterm": "w0:a b",
                                      "agentdock_tty": "/dev/ttys001\" & (do shell script \"x\")"])
        XCTAssertNil(link?.session)
        XCTAssertNil(link?.iterm)
        XCTAssertNil(link?.tty)
        XCTAssertNil(SessionLink(root: [:]), "a session without an app has nothing to open")
    }

    func testNotchPlace() {
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let real = NotchPlace.place(screen: screen, visible: NSRect(x: 0, y: 90, width: 1512, height: 859), safeTop: 32,
                                    left: NSRect(x: 0, y: 950, width: 663, height: 32), right: NSRect(x: 848, y: 950, width: 664, height: 32))
        XCTAssertEqual(real.notch, Notch(width: 185, height: 32, hasCamera: true))
        XCTAssertEqual(real.top, NSPoint(x: 755.5, y: 982))
        let frame = real.frame(for: NSSize(width: 410, height: 100))
        XCTAssertEqual(frame.maxY, 982, "the top must touch the edge of the screen")
        XCTAssertEqual(frame.midX, 755.5)
        XCTAssertLessThan(real.frame(for: NSSize(width: 410, height: 5000)).height, 982)

        // A second screen at the left, without a notch and with a hidden menu bar.
        let other = NSRect(x: -1920, y: 100, width: 1920, height: 1080)
        let drawn = NotchPlace.place(screen: other, visible: other, safeTop: 0, left: nil, right: nil)
        XCTAssertEqual(drawn.notch, Notch(height: 24))
        XCTAssertEqual(drawn.top, NSPoint(x: -960, y: 1180))
    }

    func testBottomIsAlwaysInTheCenter() {
        let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let place = DockPlace.place(screen: screen, visible: NSRect(x: 0, y: 90, width: 1512, height: 859), dockWidth: .infinity, width: 316)
        XCTAssertFalse(place.isBesideDock)
        XCTAssertEqual(place.x(for: 316), 756 - 158)
        XCTAssertEqual(place.y, 100)
    }

    /// The top edge stays in place at the notch, so a card that gets higher would move its buttons.
    @MainActor
    func testCardAtTheNotchKeepsItsSizeUnderThePointer() throws {
        let json = #"{"tool_name":"Bash","cwd":"/a","tool_input":{"command":"one\ntwo\nthree\nfour\nfive"}}"#
        for design in Design.allCases {
            let store = RequestStore(design: design, position: .notch)
            store.add(try XCTUnwrap(Request(json: Data(json.utf8)))) { _ in }
            let before = NSHostingView(rootView: DesignedCard(store: store)).fittingSize
            store.hovering = true
            XCTAssertEqual(NSHostingView(rootView: DesignedCard(store: store)).fittingSize, before, "\(design)")
        }
    }

    @MainActor
    func testRealRequestReplacesTheSample() throws {
        let store = RequestStore(design: .folder, position: .dock)
        store.showSample()
        XCTAssertNotNil(store.current)
        let real = try XCTUnwrap(Request(json: Data(#"{"tool_name":"Bash","cwd":"/a","tool_input":{"command":"ls\npwd"}}"#.utf8)))
        store.add(real) { _ in }
        store.showSample()
        XCTAssertEqual(store.queue.map(\.id), [real.id])
        XCTAssertEqual(real.subject, "ls …", "a command with more lines must not look complete")
    }

    @MainActor
    func testMenuKeepsItsWidth() {
        for position in Position.allCases {
            let menu = NSHostingView(rootView: MenuPanel(store: RequestStore(design: .line, position: position)) {})
            XCTAssertEqual(menu.fittingSize.width, MenuPanel.width)
        }
    }

    @MainActor
    func testEachDesignHasAThumbnail() {
        for design in Design.allCases {
            XCTAssertGreaterThan(Thumbnail.card(design, isDark: true).size.height, 30, "\(design)")
        }
    }
}
