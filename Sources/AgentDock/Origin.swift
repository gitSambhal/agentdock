import Foundation

/// Where a request comes from: the project, the session and the app.
struct Origin {
    let project: String
    let path: String
    let branch: String?
    let session: String?
    /// For example "Claude app" or "iTerm", and the subagent type if there is one.
    let source: String?

    init(root: [String: Any]) {
        let cwd = root["cwd"] as? String ?? ""
        let git = Self.repository(from: cwd)
        let name = ((git?.home ?? cwd) as NSString).lastPathComponent
        project = Request.visible(name.isEmpty ? "Unknown folder" : name)
        path = Request.visible((cwd as NSString).abbreviatingWithTildeInPath)
        branch = git?.branch.map(Request.visible)
        session = (root["transcript_path"] as? String).flatMap(Self.sessionTitle).map(Request.visible)
        let parts = [root["agentdock_app"] as? String, (root["agent_type"] as? String).map { "\($0) agent" }]
        source = parts.compactMap { $0 }.isEmpty ? nil : Request.visible(parts.compactMap { $0 }.joined(separator: ", "))
    }

    /// Reads the Git files directly, because a git process is slow and can run code from the repository.
    static func repository(from cwd: String) -> (home: String, branch: String?)? {
        guard cwd.hasPrefix("/") else { return nil }
        var folder = URL(fileURLWithPath: cwd)
        while folder.path != "/" && folder.path != NSHomeDirectory() {
            let dotGit = folder.appendingPathComponent(".git")
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isFolder) {
                var gitFolder = dotGit, home = folder.path
                if !isFolder.boolValue {
                    // A worktree has a .git file that points into the main repository.
                    guard let text = try? String(contentsOf: dotGit, encoding: .utf8), text.hasPrefix("gitdir: ") else { return nil }
                    let target = text.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
                    gitFolder = URL(fileURLWithPath: target, relativeTo: folder)
                    if let main = gitFolder.path.range(of: "/.git/worktrees/") { home = String(gitFolder.path[..<main.lowerBound]) }
                }
                let head = try? String(contentsOf: gitFolder.appendingPathComponent("HEAD"), encoding: .utf8)
                let prefix = "ref: refs/heads/"
                let branch = head.flatMap { $0.hasPrefix(prefix) ? $0.dropFirst(prefix.count).trimmingCharacters(in: .whitespacesAndNewlines) : nil }
                return (home, branch)
            }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    /// The transcript repeats the title often, so the end of the file is enough. A title from the user wins.
    static func sessionTitle(transcript: String) -> String? {
        guard let file = FileHandle(forReadingAtPath: transcript), let size = try? file.seekToEnd() else { return nil }
        let tail: UInt64 = 1 << 20
        try? file.seek(toOffset: size > tail ? size - tail : 0)
        guard let data = try? file.readToEnd() else { return nil }
        var generated: String?
        for line in data.split(separator: 0x0A).reversed() where line.count < 4096 {
            guard line.range(of: Data("-title\"".utf8)) != nil,
                  let entry = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            if let title = entry["customTitle"] as? String, !title.isEmpty { return title }
            if generated == nil, let title = entry["aiTitle"] as? String, !title.isEmpty { generated = title }
        }
        return generated
    }
}
