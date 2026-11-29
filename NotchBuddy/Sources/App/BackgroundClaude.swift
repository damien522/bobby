#if !APPSTORE
import AppKit

// MARK: - Claude Code in the background
//
// « Lance via Claude… »: Claude Code runs in an invisible terminal Bobby owns (a pseudo-terminal,
// no window). For Claude Code it is an ordinary terminal session (TERM_PROGRAM=bobby, ClaudeHost),
// so its hooks bring its permission requests, plan and end to the notch. Bobby names the session
// (--session-id), which ties the Home row's Reply / Open / Close to it. A session closes when asked,
// after 30 minutes without output, or when Bobby quits.

@MainActor
final class BackgroundClaude {
    static let shared = BackgroundClaude()

    final class Session {
        let id: String
        let folder: String
        let process: Process
        let master: FileHandle
        var lastOutput = Date()
        init(id: String, folder: String, process: Process, master: FileHandle) {
            self.id = id; self.folder = folder; self.process = process; self.master = master
        }
    }

    private(set) var sessions: [String: Session] = [:]
    private var idleTimer: Timer?
    private var quitObserver: NSObjectProtocol?

    func isBackground(_ sessionId: String?) -> Bool { sessionId.map { sessions[$0] != nil } ?? false }

    /// Claude Code asks once whether it may trust a folder; Bobby never answers that for the user.
    static func isTrusted(_ folder: String) -> Bool {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
        guard let data = try? Data(contentsOf: file),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let projects = obj["projects"] as? [String: Any] else { return false }
        let path = (folder as NSString).standardizingPath
        return ((projects[path] as? [String: Any])?["hasTrustDialogAccepted"] as? Bool) == true
    }

    /// Starts Claude Code on `prompt` in `folder`, with no window, or resumes the conversation
    /// `resume` with it (« envoie dans la conversation… »). The session's id, or nil.
    func start(prompt: String, folder: String, resume: String? = nil) -> String? {
        // Already running here: the message is typed into it.
        if let resume, sessions[resume] != nil { return send(prompt, to: resume) ? resume : nil }
        let master = posix_openpt(O_RDWR | O_NOCTTY)
        guard master >= 0, grantpt(master) == 0, unlockpt(master) == 0, let name = ptsname(master) else {
            appendAppLog("nb.log", "[BackgroundClaude] no pseudo-terminal")
            return nil
        }
        let slave = open(String(cString: name), O_RDWR | O_NOCTTY)
        guard slave >= 0 else { Darwin.close(master); return nil }
        // A wide enough screen for Claude Code's interface.
        var size = winsize(ws_row: 40, ws_col: 120, ws_xpixel: 0, ws_ypixel: 0)
        _ = ioctl(master, TIOCSWINSZ, &size)

        let id = resume ?? UUID().uuidString.lowercased()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        // The user's login shell finds `claude` as in any terminal; the prompt travels in the env.
        process.arguments = ["-lic", resume == nil ? #"exec claude --session-id "$BOBBY_SESSION" "$BOBBY_PROMPT""#
                                                   : #"exec claude --resume "$BOBBY_SESSION" "$BOBBY_PROMPT""#]
        process.currentDirectoryURL = URL(fileURLWithPath: folder)
        // A clean start: nothing inherited from a Claude Code that may have started Bobby (its
        // entrypoint, permission mode…), so the session is Bobby's and asks like a terminal one.
        var env = ProcessInfo.processInfo.environment.filter { key, _ in
            !key.hasPrefix("CLAUDE") && !key.hasPrefix("CLAUDECODE") && !key.hasPrefix("MCP_")
        }
        env["TERM"] = "xterm-256color"
        env["TERM_PROGRAM"] = "bobby"
        env["BOBBY_SESSION"] = id
        env["BOBBY_PROMPT"] = prompt
        env.removeValue(forKey: "__CFBundleIdentifier")
        process.environment = env
        let tty = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        process.standardInput = tty
        process.standardOutput = tty
        process.standardError = tty
        let masterHandle = FileHandle(fileDescriptor: master, closeOnDealloc: true)
        do { try process.run() } catch {
            appendAppLog("nb.log", "[BackgroundClaude] couldn't start: \(error.localizedDescription)")
            return nil
        }
        let session = Session(id: id, folder: folder, process: process, master: masterHandle)
        // Read (and drop) what it draws, so it never blocks; the time tells it's alive.
        masterHandle.readabilityHandler = { h in
            let data = h.availableData
            DispatchQueue.main.async {
                if data.isEmpty { h.readabilityHandler = nil; return }
                BackgroundClaude.shared.sessions[id]?.lastOutput = Date()
            }
        }
        process.terminationHandler = { _ in
            DispatchQueue.main.async { BackgroundClaude.shared.ended(id) }
        }
        sessions[id] = session
        appendAppLog("nb.log", "[BackgroundClaude] \(id.prefix(8)) started in \((folder as NSString).lastPathComponent)")
        watchIdle()
        return id
    }

    /// Types `text` into the session and presses Return.
    func send(_ text: String, to id: String) -> Bool {
        guard let s = sessions[id] else { return false }
        let line = text.replacingOccurrences(of: "\n", with: " ")
        s.master.write(Data(line.utf8))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { s.master.write(Data("\r".utf8)) }
        appendAppLog("nb.log", "[BackgroundClaude] \(id.prefix(8)) got a reply (\(line.count) characters)")
        return true
    }

    /// Ends the session: /exit, then a stop if it doesn't go.
    func close(_ id: String) {
        guard let s = sessions[id] else { return }
        s.master.write(Data("/exit".utf8))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { s.master.write(Data("\r".utf8)) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if s.process.isRunning { s.process.terminate() } }
    }

    /// Sessions closing to go into the Claude app, and the app to give the front back to (nil: stay in Claude).
    private var handOver: [String: NSRunningApplication?] = [:]

    /// The button: hands the session to the Claude app and shows it there.
    func openInClaudeApp(_ id: String) {
        guard sessions[id] != nil else { return }
        handOver[id] = .some(nil)
        close(id)
    }

    /// Its task is done (Stop): the conversation goes into the Claude app's history, where the user
    /// keeps all of them, and the user is put back where they were.
    func handOverToApp(_ id: String) {
        guard sessions[id] != nil, handOver[id] == nil else { return }
        let front = NSWorkspace.shared.frontmostApplication
        handOver[id] = front?.bundleIdentifier == ClaudeDesktopChatWatcher.bundleId ? .some(nil) : .some(front)
        appendAppLog("nb.log", "[BackgroundClaude] \(id.prefix(8)) done: into the Claude app")
        close(id)
    }

    private func ended(_ id: String) {
        guard sessions.removeValue(forKey: id) != nil else { return }
        appendAppLog("nb.log", "[BackgroundClaude] \(id.prefix(8)) ended")
        // Only one process writes to a session: the Claude app imports it once ours has quit.
        if let back = handOver.removeValue(forKey: id) {
            if let url = URL(string: "claude://resume?session=\(id)") { NSWorkspace.shared.open(url) }
            if let app = back ?? nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { app.activate() }
            }
        }
        if sessions.isEmpty { idleTimer?.invalidate(); idleTimer = nil }
    }

    private func watchIdle() {
        if quitObserver == nil {
            quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                                  object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    for s in BackgroundClaude.shared.sessions.values where s.process.isRunning { s.process.terminate() }
                }
            }
        }
        guard idleTimer == nil else { return }
        let t = Timer(timeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated {
                for s in BackgroundClaude.shared.sessions.values where Date().timeIntervalSince(s.lastOutput) > 1800 {
                    appendAppLog("nb.log", "[BackgroundClaude] \(s.id.prefix(8)) idle 30 min, closed")
                    BackgroundClaude.shared.close(s.id)
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        idleTimer = t
    }
}
#endif
