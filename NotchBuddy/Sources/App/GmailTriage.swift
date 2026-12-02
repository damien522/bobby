#if !APPSTORE
import Foundation

// MARK: - Mailbox → Gmail
//
// The automatic sorting, for Gmail instead of Apple Mail: every 5 minutes, Claude lists the new
// threads through the user's claude.ai Gmail connector, Bobby decides on this Mac (VIPs, banned
// words, rules: MailTriage.decide, as for Apple Mail), then Claude applies only those actions.
// Nothing is sent or deleted; each action goes in the journal and can be undone.

@MainActor
final class GmailTriage: ObservableObject {
    static let shared = GmailTriage()

    @Published private(set) var lastCheck: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var busy = false
    private var timer: Timer?

    /// The only Gmail tools the sorting may use: list, read, label, spam. No send, no delete.
    static let tools = ["search_threads", "get_thread", "list_labels", "create_label", "label_thread",
                        "unlabel_thread", "mark_thread_spam", "unmark_thread_spam"].map { "mcp__claude_ai_Gmail__" + $0 }

    var active: Bool {
        let s = MailTriageStore.shared.settings
        return s.gmail == true && s.autoSort
    }

    /// Starts or stops the 5-minute check (on launch and when the settings change).
    func update() {
        timer?.invalidate()
        timer = nil
        let s = MailTriageStore.shared.settings
        appendAppLog("nb.log", "[Gmail] sorting \(active ? "on" : "off") (gmail: \(s.gmail == true), auto: \(s.autoSort))")
        guard active else { return }
        let t = Timer(timeInterval: 300, repeats: true) { _ in
            MainActor.assumeIsolated { Task { await GmailTriage.shared.check() } }
        }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        timer = t
        Task { await check() }
    }

    struct Thread: Decodable {
        let threadId: String
        let sender: String
        let subject: String
        let snippet: String?
        /// The id of its latest message.
        let messageId: String?

        /// When its latest message arrived: Gmail's ids start with the time in milliseconds
        /// (shifted by 20 bits). shortcut: an undocumented property of Gmail ids; if it ever
        /// changes, ask the connector for the message's date instead.
        var arrived: Date? {
            guard let id = UInt64(messageId ?? threadId, radix: 16) else { return nil }
            let d = Date(timeIntervalSince1970: Double(id >> 20) / 1000)
            return d > Date(timeIntervalSince1970: 1_500_000_000) && d < Date().addingTimeInterval(86_400) ? d : nil
        }
    }

    /// One pass: the threads that arrived since the sorting was turned on, each looked at once.
    func check() async {
        let store = MailTriageStore.shared
        guard active, !busy, let since = store.settings.autoSortSince else { return }
        busy = true
        defer { busy = false; lastCheck = Date() }

        // Gmail's search only takes days: the day the sorting was turned on, then the exact time here.
        let list = """
        Utilise l'outil search_threads avec la requête « in:inbox after:\(Self.gmailDay(since)) » et pageSize 25.
        Réponds UNIQUEMENT par un tableau JSON, sans aucun texte autour :
        [{"threadId": "…", "messageId": "…", "sender": "Nom <adresse>", "subject": "…", "snippet": "…"}]
        Un objet par fil, d'après son message le plus récent (messageId est l'identifiant de ce message). [] s'il n'y en a aucun.
        """
        guard let reply = await ask(list), let threads = Self.decode([Thread].self, reply) else {
            lastError = String(localized: "gmail.error.list", defaultValue: "Bobby couldn't read Gmail. Is the Gmail connector on in Claude?")
            appendAppLog("nb.log", "[Gmail] list failed")
            return
        }
        lastError = nil
        // Only what arrived after the sorting was turned on; an unreadable date is left alone.
        let fresh = threads.filter { t in
            guard let d = t.arrived, d >= since else { return false }
            return !store.isSeen("gmail:" + t.threadId)
        }
        guard !fresh.isEmpty else { return }
        store.markSeen(fresh.map { "gmail:" + $0.threadId })
        store.countChecked(fresh.count)

        var todo: [(Thread, MailDecision)] = []
        for t in fresh {
            var facts = MailFacts(sender: t.sender, subject: t.subject, account: "Gmail")
            facts.text = t.snippet   // shortcut: the snippet, not the whole text, for banned words and text rules
            if let decision = MailTriage.decide(facts, store.settings) { todo.append((t, decision)) }
        }
        if !todo.isEmpty { appendAppLog("nb.log", "[Gmail] \(fresh.count) new, \(todo.count) to sort") }
        guard !todo.isEmpty else { return }

        let ops = todo.map { "- fil \($0.0.threadId) : " + Self.apply($0.1.action) }.joined(separator: "\n")
        let done = await run(ops)
        for (t, d) in todo where done.contains(t.threadId) {
            store.record(MailJournalEntry(date: Date(), account: "Gmail", fromMailbox: "INBOX", sender: t.sender,
                                          subject: t.subject, rfcId: "gmail:" + t.threadId, action: d.action, reason: d.reason))
        }
    }

    /// Puts a thread back as it was before Bobby sorted it.
    func undo(_ entry: MailJournalEntry) async {
        guard entry.rfcId.hasPrefix("gmail:"), !entry.undone else { return }
        let id = String(entry.rfcId.dropFirst(6))
        let done = await run("- fil \(id) : " + Self.revert(entry.action))
        if done.contains(id) { MailTriageStore.shared.markUndone(entry.id) }
    }

    private static func apply(_ action: MailRuleAction) -> String {
        switch action {
        case .junk: return "mark_thread_spam"
        case .important: return "label_thread avec les libellés système STARRED et IMPORTANT"
        case .markRead: return "unlabel_thread du libellé système UNREAD"
        case .move(let folder): return "label_thread avec le libellé « \(folder) », puis unlabel_thread du libellé système INBOX"
        }
    }

    private static func revert(_ action: MailRuleAction) -> String {
        switch action {
        case .junk: return "unmark_thread_spam"
        case .important: return "unlabel_thread des libellés système STARRED et IMPORTANT"
        case .markRead: return "label_thread avec le libellé système UNREAD"
        case .move(let folder): return "unlabel_thread du libellé « \(folder) », puis label_thread avec le libellé système INBOX"
        }
    }

    /// Does exactly these operations; the threads that went through.
    private func run(_ ops: String) async -> Set<String> {
        let prompt = """
        Fais exactement ces opérations Gmail, rien d'autre :
        \(ops)
        Pour un libellé donné par son nom, trouve son identifiant avec list_labels (crée-le avec create_label s'il n'existe pas).
        Réponds UNIQUEMENT par un tableau JSON des threadId pour lesquels tout a réussi, par exemple ["abc"].
        """
        guard let reply = await ask(prompt), let ids = Self.decode([String].self, reply) else {
            appendAppLog("nb.log", "[Gmail] actions failed")
            return []
        }
        return Set(ids)
    }

    private func ask(_ prompt: String) async -> String? {
        var r = CLIRequest(model: "haiku",
                           system: "Tu fais des opérations Gmail précises pour Bobby, avec les outils Gmail. Tu n'envoies, ne supprimes et ne modifies rien d'autre que ce qui est demandé.",
                           prompt: prompt, web: false, readDir: nil, noWebPolicy: nil, timeout: 180)
        r.thinking = false
        r.agentDir = Assistant.agentFolder
        r.connectors = ["Gmail"]
        r.allowTools = Self.tools
        do {
            return try await CLIRelay.ask(.claude, r)
        } catch {
            appendAppLog("nb.log", "[Gmail] Claude failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// "2026/11/29": the day as Gmail's search wants it, in the Mac's time zone.
    /// The day before, since Gmail counts days in its own time zone; the exact time is checked here.
    static func gmailDay(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date.addingTimeInterval(-86_400))
        return String(format: "%04d/%02d/%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The JSON in a reply (the model may wrap it in a sentence or a code block).
    static func decode<T: Decodable>(_ type: T.Type, _ reply: String) -> T? {
        guard let a = reply.firstIndex(of: "["), let b = reply.lastIndex(of: "]"), a < b else { return nil }
        return try? JSONDecoder().decode(T.self, from: Data(reply[a...b].utf8))
    }
}
#endif
