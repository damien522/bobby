#if !APPSTORE
import Foundation

// MARK: - The user's Claude Code conversations, by title
//
// « Envoie dans la conversation Analyse page produit… »: Bobby finds that conversation in
// ~/.claude/projects (its /rename title, else its first message) and resumes it (BackgroundClaude).

enum ConversationIndex {
    struct Conversation: Equatable {
        let id: String
        let title: String
        let folder: String
        let modified: Date
    }

    /// The conversations touched in the last `days`, most recent first. Reads files: call off the main thread.
    static func recent(days: Double = 30, limit: Int = 150) -> [Conversation] {
        let fm = FileManager.default
        let root = fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        let cutoff = Date().addingTimeInterval(-days * 86_400)
        var files: [(URL, Date)] = []
        for dir in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for f in items where f.pathExtension == "jsonl" {
                if let d = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d > cutoff {
                    files.append((f, d))
                }
            }
        }
        return files.sorted { $0.1 > $1.1 }.prefix(limit).compactMap { read($0.0, modified: $0.1) }
    }

    /// Its title (last /rename, else its first message) and its folder.
    static func read(_ url: URL, modified: Date) -> Conversation? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let titleMark = Data(#""type":"custom-title""#.utf8)
        var title: String?, first: String?, folder: String?
        for (n, line) in data.split(separator: 0x0A).enumerated() {
            let early = n < 40
            guard early || line.range(of: titleMark) != nil,
                  let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            if let t = obj["customTitle"] as? String, !t.isEmpty { title = t }
            if folder == nil, let cwd = obj["cwd"] as? String { folder = cwd }
            if first == nil, obj["type"] as? String == "user",
               let msg = obj["message"] as? [String: Any], let text = msg["content"] as? String,
               !text.hasPrefix("<") { first = String(text.prefix(80)) }
        }
        guard let folder, let name = title ?? first else { return nil }
        return Conversation(id: url.deletingPathExtension().lastPathComponent, title: name, folder: folder, modified: modified)
    }

    /// A Claude Code process already has it open (the Claude app keeps one per open conversation,
    /// `--resume=<id>`; a terminal one has it in its arguments): only that process may write in it.
    static func isOpen(_ id: String) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "command="]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return true }   // unsure: treat it as open
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return text.split(separator: "\n").contains { $0.contains(id) && $0.contains("claude") }
    }

    private static let filler: Set<String> = ["la", "le", "les", "des", "une", "dans", "sur", "pour", "avec", "conversation",
                                              "discussion", "session", "envoie", "envoyer", "demande", "the", "and", "in", "to"]

    /// Lowercased words without accents, short and filler words dropped.
    static func words(_ s: String) -> [String] {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 2 && !filler.contains($0) }
    }

    /// The conversation whose title the request names best: most of the title's words are in it.
    static func best(for request: String, in list: [Conversation]) -> Conversation? {
        let said = Set(words(request))
        var top: (Conversation, Double)?
        for c in list {
            let t = words(c.title)
            guard !t.isEmpty else { continue }
            // Dictation cuts words (« for » for « fork »): a word that starts the other counts.
            let hits = t.filter { w in said.contains(w) || said.contains { $0.count >= 3 && (w.hasPrefix($0) || $0.hasPrefix(w)) } }.count
            // A long title (a first message) is named by a few of its words: count up to 4.
            let score = Double(hits) / Double(min(t.count, 4))
            guard hits >= min(2, t.count), score >= 0.5 else { continue }
            if top == nil || score > top!.1 { top = (c, score) }   // list is most recent first: ties keep the recent one
        }
        return top?.0
    }
}
#endif
