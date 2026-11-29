#if !APPSTORE
import AppKit

// MARK: - Send a prompt to Claude Code, in the Claude app
//
// « Lance une recherche via Claude sur… »: Bobby writes the prompt, opens a new Claude Code session
// in the Claude app (its own link, claude://code/new?folder=…) in the project named or the
// launcher's folder, pastes the prompt, presses Return and puts the user back where they were. A Code session
// runs Bobby's hooks: its permissions, progress and "done" show in the notch like any session.

@MainActor
enum ClaudeAppLauncher {
    static let bundleId = ClaudeDesktopChatWatcher.bundleId

    static var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) != nil }

    /// « via Claude », « dans Claude Code », « demande à Claude », « lance Claude Code sur… ».
    static func wants(_ text: String) -> Bool {
        let t = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        guard t.range(of: #"\b((via|dans|avec|sur|a|au|to|in|with) (l'app(lication)? |the app )?claude|lance claude code)\b"#,
                      options: .regularExpression) != nil else { return false }
        return t.range(of: #"\b(lance|envoie|demande|pose|cree|fais|redige|ecris|prompt|send|ask|run|launch|start)"#,
                       options: .regularExpression) != nil
    }

    /// The prompt Claude gets: written by Claude (fast model) from the request and the short memory.
    static func writePrompt(for request: String, context: String) async -> String? {
        let system = """
        Tu écris des prompts pour l'app Claude à la place de l'utilisateur. À partir de sa demande (et des échanges \
        précédents pour le contexte), écris le meilleur prompt possible : le contexte utile, ce qu'il faut chercher ou \
        faire (tous les sujets qu'il cite), et le format de réponse attendu. Écris-le dans sa langue, à la première \
        personne, comme s'il l'écrivait lui-même. Réponds uniquement par le prompt, sans guillemets ni commentaire.
        """
        var req = CLIRequest(model: Assistant.model, system: system, prompt: context, web: false,
                             readDir: nil, noWebPolicy: nil, timeout: 60)
        req.thinking = false
        guard let text = try? await CLIRelay.ask(.claude, req) else { return nil }
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return prompt.isEmpty ? nil : prompt
    }

    /// The project the words name (one the launcher knows), else the launcher's folder, else ~/Documents/Bobby.
    static func folder(for text: String) -> String {
        let t = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        let launcher = SessionLauncher.shared
        if let named = launcher.projects.first(where: {
            let n = SessionLauncher.name(of: $0).lowercased().folding(options: .diacriticInsensitive, locale: nil)
            return n.count > 2 && t.contains(n)
        }) { return named }
        return launcher.folder ?? Assistant.agentFolder.path
    }

    /// Starts a Claude Code session with the prompt, sends it, and goes back to the app the user was in.
    static func send(_ prompt: String, folder: String) async -> Bool {
        guard isInstalled, AXIsProcessTrusted() else { return false }
        let previous = NSWorkspace.shared.frontmostApplication
        var comps = URLComponents(string: "claude://code/new")!
        // The link opens the new session in the folder; the prompt goes in by paste, like the dictation
        // (an outside prompt in the link isn't filled in).
        comps.queryItems = [URLQueryItem(name: "folder", value: folder)]
        guard let url = comps.url else { return false }
        let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Claude/main.log")
        let logStart = (try? FileManager.default.attributesOfItem(atPath: log.path)[.size] as? Int) ?? 0
        NSWorkspace.shared.open(url)
        // Up to 10 s for the app to come to the front on the new session, its prompt filled in.
        var app: NSRunningApplication?
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(250))
            app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first
            if let app, app.isActive { break }
        }
        guard let app, app.isActive else {
            appendAppLog("nb.log", "[ClaudeApp] Claude didn't come to the front")
            return false
        }
        // Paste the prompt in the message field, press Return, and check in Claude's own log that the
        // session started (a second Return if not).
        var started = false
        for attempt in 1...2 {
            try? await Task.sleep(for: .milliseconds(attempt == 1 ? 1500 : 1000))
            app.activate()
            focusComposer(pid: app.processIdentifier)
            try? await Task.sleep(for: .milliseconds(250))
            if attempt == 1 {
                _ = FlowPaste.insert(prompt)
                try? await Task.sleep(for: .milliseconds(600))
            }
            pressReturn()
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(250))
                if Self.logSince(log, offset: logStart).contains("LocalSessions.start:") { started = true; break }
            }
            appendAppLog("nb.log", "[ClaudeApp] attempt \(attempt): session \(started ? "started" : "not started")")
            if started { break }
        }
        guard started else { return false }
        appendAppLog("nb.log", "[ClaudeApp] Claude Code session started (\(prompt.count) characters)")
        // Back where the user was (unless they were in Claude already).
        try? await Task.sleep(for: .milliseconds(400))
        if let previous, previous.bundleIdentifier != bundleId, previous.bundleIdentifier != Bundle.main.bundleIdentifier {
            previous.activate()
        }
        return true
    }

    private static func pressReturn() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: false)
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    /// Puts the caret in the new session's message field (the first text area of the front window).
    private static func focusComposer(pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var windowRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &windowRef) == .success,
              let window = windowRef else { return }
        var queue: [AXUIElement] = [window as! AXUIElement]
        var seen = 0
        while !queue.isEmpty, seen < 4000 {
            let el = queue.removeFirst()
            seen += 1
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &roleRef)
            if (roleRef as? String) == kAXTextAreaRole {
                AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                return
            }
            var kids: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &kids) == .success,
               let list = kids as? [AXUIElement] { queue.append(contentsOf: list) }
        }
    }

    /// What Claude's log gained since `offset` (it rotates: a smaller file is read from its start).
    private static func logSince(_ url: URL, offset: Int) -> String {
        guard let h = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: UInt64(offset) <= size ? UInt64(offset) : 0)
        return String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
    }

}
#endif
