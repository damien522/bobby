#if !APPSTORE
import AppKit

// MARK: - Memory agent
//
// « Qu'est-ce qu'on avait décidé pour… »: Bobby looks through the user's Claude Code conversations
// (~/.claude/projects, terminal and the Claude app's Code tab) and Codex's (~/.codex/sessions, the
// last 30 days: it holds gigabytes), keeps the passages that match, and Claude answers from them
// with the date and the project. The Claude app's Chat tab and claude.ai live at Anthropic: not here.

enum MemorySearch {
    struct Hit { let date: String; let project: String; let role: String; let text: String; let score: Int }

    /// Words of the question worth searching for (no small words).
    static func keywords(_ question: String) -> [String] {
        let stop: Set<String> = ["quoi", "qu'est", "qu'est-ce", "est-ce", "avait", "avais", "avons", "avez", "dans", "mes",
                                 "conversations", "conversation", "retrouve", "souviens", "rappelle", "decide", "décidé",
                                 "decider", "choisi", "parle", "parlé", "pour", "avec", "cette", "était", "etait", "comment",
                                 "what", "did", "decide", "about", "remember", "where", "were", "that", "this", "with",
                                 "dit", "fait", "sur", "les", "des", "une", "qu'on", "j'avais", "on", "en", "ou", "où", "comme", "quel", "quelle",
                                 "avait-on", "était-ce", "c'était"]
        return question.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'-")))
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'-")) }
            .filter { $0.count >= 4 && !stop.contains($0) }
    }

    /// « on avait décidé », « retrouve dans mes conversations », « tu te souviens »…
    static func wants(_ text: String) -> Bool {
        let t = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return t.range(of: #"(qu.est.ce qu.(on|j|je|tu|vous) (avait|avais|avions|a|as) (dit|decide|choisi|parle|fait|prevu)|on avait (dit|decide|choisi|prevu)|j.avais (dit|decide|ecrit)|retrouve dans mes|dans mes conversations|dans nos conversations|tu te souviens|rappelle.moi ce qu|on en etait ou|ou on en etait|what did (we|i) (decide|say)|do you remember)"#,
                       options: .regularExpression) != nil
    }

    /// The matching passages, best first.
    static func search(_ question: String, limit: Int = 12) async -> [Hit] {
        let words = keywords(question)
        guard !words.isEmpty else { return [] }
        // The rarest-looking word (the longest) drives grep; the others score the lines.
        let lead = words.max { $0.count < $1.count }!
        let home = FileManager.default.homeDirectoryForCurrentUser
        var targets = [home.appendingPathComponent(".claude/projects").path]
        targets += recentCodexFiles(days: 30)
        // Each file is mapped (not copied) and searched with memmem: gigabytes in a few seconds,
        // where /usr/bin/grep takes 40. Only lines under 30 000 bytes (messages, not tool output).
        let lines = await Task.detached { () -> [(path: String, line: Substring)] in
            var files = ((try? FileManager.default.subpathsOfDirectory(atPath: targets[0])) ?? [])
                .filter { $0.hasSuffix(".jsonl") }.map { targets[0] + "/" + $0 }
            files += targets.dropFirst()
            let needles = Set([lead, lead.capitalized, lead.uppercased()]).map { Array($0.utf8) }
            // All cores, one file each.
            let lock = NSLock()
            nonisolated(unsafe) var kept: [(path: String, line: Substring)] = []
            DispatchQueue.concurrentPerform(iterations: files.count) { i in
                let path = files[i]
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return }
                var mine: [(path: String, line: Substring)] = []
                data.withUnsafeBytes { (whole: UnsafeRawBufferPointer) in
                    // A huge session (gigabytes of tool output): its last 300 MB, the most recent.
                    let cap = 300 * 1024 * 1024
                    let buf = whole.count > cap ? UnsafeRawBufferPointer(rebasing: whole[(whole.count - cap)...]) : whole
                    guard let base = buf.baseAddress, buf.count > 0 else { return }
                    for needle in needles {
                        var offset = 0
                        var found = 0
                        while found < 30, offset < buf.count,
                              let hit = needle.withUnsafeBytes({ n in memmem(base + offset, buf.count - offset, n.baseAddress, n.count) }) {
                            let at = base.distance(to: hit)
                            // The line around it.
                            var start = at
                            while start > 0 && buf[start - 1] != 0x0A && at - start < 30_000 { start -= 1 }
                            var end = at
                            while end < buf.count && buf[end] != 0x0A && end - at < 30_000 { end += 1 }
                            if (start == 0 || buf[start - 1] == 0x0A) && (end == buf.count || buf[end] == 0x0A) {
                                mine.append((path, Substring(String(decoding: UnsafeRawBufferPointer(rebasing: buf[start..<end]), as: UTF8.self))))
                                found += 1
                            }
                            // Past this line: one match per line is enough.
                            var next = end
                            while next < buf.count && buf[next] != 0x0A { next += 1 }
                            offset = next + 1
                        }
                    }
                }
                lock.lock(); kept += mine; lock.unlock()
            }
            return kept
        }.value
        var hits: [Hit] = []
        for (path, line) in lines {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let (role, text, date, cwd) = message(obj) else { continue }
            let lower = text.lowercased()
            let score = words.filter { lower.contains($0) }.count
            guard score > 0 else { continue }
            let project = cwd.map { ($0 as NSString).lastPathComponent }
                ?? (path.contains("/.codex/") ? "Codex" : (path as NSString).deletingLastPathComponent.components(separatedBy: "-").last ?? "")
            hits.append(Hit(date: String(date.prefix(10)), project: project, role: role,
                            text: snippet(text, around: lead), score: score))
        }
        return Array(hits.sorted { ($0.score, $0.date) > ($1.score, $1.date) }.prefix(limit))
    }

    /// (role, text, date, cwd) of a user or assistant message line, Claude Code's or Codex's.
    private static func message(_ obj: [String: Any]) -> (String, String, String, String?)? {
        let date = obj["timestamp"] as? String ?? ""
        if let type = obj["type"] as? String, type == "user" || type == "assistant",
           let msg = obj["message"] as? [String: Any] {
            var text = msg["content"] as? String ?? ""
            if let parts = msg["content"] as? [[String: Any]] {
                text = parts.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: " ")
            }
            guard !text.isEmpty, !text.hasPrefix("<") else { return nil }
            return (type, text, date, obj["cwd"] as? String)
        }
        if obj["type"] as? String == "response_item", let p = obj["payload"] as? [String: Any],
           p["type"] as? String == "message", let role = p["role"] as? String, role == "user" || role == "assistant",
           let parts = p["content"] as? [[String: Any]] {
            let text = parts.compactMap { $0["text"] as? String }.joined(separator: " ")
            guard !text.isEmpty, !text.hasPrefix("<") else { return nil }
            return (role, text, date, nil)
        }
        return nil
    }

    private static func snippet(_ text: String, around word: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        guard let r = flat.range(of: word, options: .caseInsensitive) else { return String(flat.prefix(400)) }
        let start = flat.index(r.lowerBound, offsetBy: -200, limitedBy: flat.startIndex) ?? flat.startIndex
        let end = flat.index(r.upperBound, offsetBy: 300, limitedBy: flat.endIndex) ?? flat.endIndex
        return String(flat[start..<end])
    }

    private static func recentCodexFiles(days: Int) -> [String] {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
        let since = Date().addingTimeInterval(-Double(days) * 86_400)
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        var files: [String] = []
        for case let url as URL in e where url.pathExtension == "jsonl" {
            if ((try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > since {
                files.append(url.path)
            }
        }
        return files
    }

    /// The answer, from the passages found (Claude, the fast model, in the notch's short format).
    @MainActor
    static func answer(_ question: String) async -> String {
        let hits = await search(question)
        appendAppLog("nb.log", "[Memory] \(hits.count) passages for \(keywords(question).count) words")
        guard !hits.isEmpty else {
            return String(localized: "memory.nothing", defaultValue: "**I found nothing about it in your Claude Code and Codex conversations on this Mac.**")
        }
        let extracts = hits.map { "[\($0.date) · \($0.project) · \($0.role == "user" ? "lui" : "l'IA")] \($0.text)" }.joined(separator: "\n\n")
        var request = CLIRequest(model: Assistant.model,
                                 system: Assistant.system + Assistant.readRules
                                    + "\n\nTu réponds à partir d'extraits de ses conversations passées avec Claude Code et Codex. "
                                    + "Dis ce qui avait été dit ou décidé, avec la date et le projet. Si les extraits ne répondent pas, dis-le.",
                                 prompt: "Question : \(question)\n\nExtraits :\n\n\(extracts)",
                                 web: false, readDir: nil, noWebPolicy: nil, timeout: 90)
        request.thinking = false
        return (try? await CLIRelay.ask(.claude, request))?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? String(localized: "memory.failed", defaultValue: "**Claude couldn't read the passages.**")
    }
}

// MARK: - Screen agent
//
// « Comment je fais pour… », « explique-moi cet écran »: Bobby captures the window in front
// (Screen Recording permission), Claude looks at it, and the answer comes in numbered steps.

enum ScreenHelp {
    static func wants(_ text: String) -> Bool {
        let t = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return t.range(of: #"(comment (je|on|tu) (fais|fait|peux|peut|dois|change|trouve|mets|active|desactive|ajoute|supprime|regle|modifie)|ou (est-ce que )?(je )?(trouve|clique)|ou est (le|la|l)|explique.moi (cet|cette|ce|l.ecran)|c.est quoi (ce|cet|cette) (bouton|ecran|menu|truc|fenetre|option|reglage)|qu.est.ce que je (dois|peux) faire ici|sur (cet|mon|l.) ?ecran|a l.ecran|cette page|ce que je vois|ce qui est affiche|regarde (mon|l.) ?ecran|on (my|the) screen|this page|aide.moi (a|avec) (cet|cette|ce)|how do i|where is the|what is this (button|screen|menu))"#,
                       options: .regularExpression) != nil
    }

    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// The front app's top window, as a PNG in Bobby's temporary folder.
    @MainActor
    static func captureFrontWindow() async -> URL? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        guard let win = list.first(where: {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0
        }), let id = win[kCGWindowNumber as String] as? Int else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("BobbyScreen", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("window.png")
        try? FileManager.default.removeItem(at: file)
        let ok = await Task.detached { () -> Bool in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l\(id)", file.path]
            do { try p.run() } catch { return false }
            p.waitUntilExit()
            return p.terminationStatus == 0
        }.value
        appendAppLog("nb.log", "[Screen] captured \(app.localizedName ?? "?") (\(ok ? "ok" : "failed"))")
        return ok && FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    @MainActor
    static func answer(_ question: String) async -> String {
        guard allowed else {
            return String(localized: "screen.no-permission", defaultValue: "**I need the Screen Recording permission to see your window** (Settings → Permissions).")
        }
        guard let shot = await captureFrontWindow() else {
            return String(localized: "screen.no-window", defaultValue: "**I couldn't capture the window in front.**")
        }
        let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
        var request = CLIRequest(model: "sonnet",
                                 system: Assistant.system + Assistant.readRules
                                    + "\n\nTu vois la fenêtre qu'il a devant lui (capture d'écran). Réponds d'après ce qui est visible : "
                                    + "pour « comment faire », des étapes numérotées qui nomment exactement les boutons et menus et disent où ils sont "
                                    + "(en haut à droite, dans la barre latérale…). Si ce n'est pas visible, dis où le trouver.",
                                 prompt: "Capture de la fenêtre de \(app) : \(shot.path)\n\nQuestion : \(question)",
                                 web: false, readDir: shot.deletingLastPathComponent(), noWebPolicy: nil, timeout: 90)
        request.thinking = false
        return (try? await CLIRelay.ask(.claude, request))?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? String(localized: "screen.failed", defaultValue: "**Claude couldn't look at the window.**")
    }
}
#endif
