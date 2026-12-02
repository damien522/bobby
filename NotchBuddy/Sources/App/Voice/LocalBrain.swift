#if !APPSTORE
import AppKit
import EventKit

// MARK: - The call's local brain
//
// "Hey Bobby" answers with a small model on the Mac (Qwen 3.5 4B, llama.cpp's server shipped in
// Resources/llama): fast enough to talk, smart enough to look things up with Bobby's tools and
// hand real work to Claude Code or Codex. Its words stream: each sentence is spoken as soon as
// it is written. The model is downloaded in Settings → Voice (2.7 GB).

enum LocalBrain {
    static let file = (name: "Qwen3.5-4B-Q4_K_M.gguf", bytes: Int64(2_740_937_888))
    static let url = URL(string: "https://huggingface.co/unsloth/Qwen3.5-4B-GGUF/resolve/main/Qwen3.5-4B-Q4_K_M.gguf")!
    static let port = 47864

    static var modelsFolder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("NotchBuddy/brain/models", isDirectory: true)
    }
    static var modelPath: URL { modelsFolder.appendingPathComponent(file.name) }
    static var serverBinary: URL? { Bundle.main.url(forResource: "llama-server", withExtension: nil, subdirectory: "llama") }

    static var modelReady: Bool {
        ((try? FileManager.default.attributesOfItem(atPath: modelPath.path)[.size] as? Int64) ?? 0) == file.bytes
    }
    /// The call uses it once the model is here; otherwise Claude answers (slower).
    static var isActive: Bool { modelReady && serverBinary != nil }
}

/// The llama.cpp server: started on demand, kept 5 minutes after the last turn.
actor LocalBrainServer {
    static let shared = LocalBrainServer()
    nonisolated let base = URL(string: "http://127.0.0.1:\(LocalBrain.port)")!

    private var process: Process?
    private var starting: Task<Void, Error>?
    private var idleTask: Task<Void, Never>?
    private var quitObserver = false

    func warmUp() async {
        try? await ensureRunning()
        scheduleIdleStop()
    }

    func ready() async throws {
        try await ensureRunning()
        scheduleIdleStop()
    }

    func stop() {
        idleTask?.cancel()
        process?.terminate()
        process = nil
    }

    private func ensureRunning() async throws {
        if let starting { return try await starting.value }
        if let process, process.isRunning { return }
        let launch = Task { try await self.launch() }
        starting = launch
        defer { starting = nil }
        try await launch.value
    }

    private func launch() async throws {
        guard let exe = LocalBrain.serverBinary else { throw BrainError.missing("server") }
        // A server left by a crashed Bobby still holds the port and the memory: end it first.
        let old = Process()
        old.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        old.arguments = ["-f", exe.path]
        try? old.run()
        old.waitUntilExit()
        if !quitObserver {
            quitObserver = true
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
                let pk = Process()
                pk.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
                pk.arguments = ["-f", exe.path]
                try? pk.run()
                pk.waitUntilExit()
            }
        }
        let p = Process()
        p.executableURL = exe
        p.arguments = ["-m", LocalBrain.modelPath.path, "--host", "127.0.0.1", "--port", String(LocalBrain.port),
                       "-c", "16384", "-ngl", "99", "--jinja", "--reasoning-budget", "0", "-np", "1"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        process = p
        appendAppLog("nb.log", "[Brain] server started")
        // Ready once /health says so (loading the model takes a few seconds).
        for _ in 0..<240 {
            if !p.isRunning { throw BrainError.missing("server exited") }
            let req = URLRequest(url: base.appendingPathComponent("health"), timeoutInterval: 1)
            if let (_, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200 { return }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw BrainError.missing("server did not start")
    }

    private func scheduleIdleStop() {
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard !Task.isCancelled, !VoiceSettings.isEnabled else { return }
            await self?.stop()
            appendAppLog("nb.log", "[Brain] server stopped (idle)")
        }
    }
}

enum BrainError: LocalizedError {
    case missing(String), server(String)
    var errorDescription: String? {
        switch self {
        case .missing(let s): return "Local brain: \(s)"
        case .server(let s):  return "Local brain: \(s)"
        }
    }
}

// MARK: - One call's conversation

@MainActor
final class LocalBrainSession {
    static let shared = LocalBrainSession()
    private var messages: [[String: Any]] = []
    /// My agents' runs (Settings → Agents) bring their own instructions instead of the call's.
    private let customSystem: String?

    init(system: String? = nil) { customSystem = system }

    func reset() { messages = [] }

    /// One turn: streams the answer, `onSentence` gets each sentence as soon as it is complete.
    /// Returns the whole answer, or nil when the brain couldn't answer (Claude takes over).
    func turn(_ text: String, onSentence: @escaping @MainActor (String) -> Void) async -> String? {
        do { try await LocalBrainServer.shared.ready() } catch {
            appendAppLog("nb.log", "[Brain] not ready: \(error.localizedDescription)")
            return nil
        }
        if messages.isEmpty {
            // The call picks up where the fn key (or the last call) left off, within the short memory.
            messages = [["role": "system", "content": customSystem ?? Self.system()]]
            for e in customSystem == nil ? Assistant.shared.recentExchanges : [] {
                messages.append(["role": "user", "content": e.q])
                messages.append(["role": "assistant", "content": e.a])
            }
        }
        messages.append(["role": "user", "content": text])
        var spoken = ""
        // A few rounds: the model may call tools, read what they say, then answer.
        for _ in 0..<5 {
            let t0 = Date()
            var firstText: Date?
            let round: (text: String, calls: [ToolCall])
            do {
                round = try await complete { piece in
                    if firstText == nil { firstText = Date() }
                    onSentence(piece)
                }
            } catch {
                appendAppLog("nb.log", "[Brain] failed: \(error.localizedDescription)")
                messages.removeLast()
                return spoken.isEmpty ? nil : spoken
            }
            if let firstText { appendAppLog("nb.log", String(format: "[Brain] first words %.2f s", firstText.timeIntervalSince(t0))) }
            spoken += round.text
            if round.calls.isEmpty {
                messages.append(["role": "assistant", "content": round.text])
                return spoken
            }
            messages.append(["role": "assistant", "content": round.text,
                             "tool_calls": round.calls.map { ["id": $0.id, "type": "function",
                                                               "function": ["name": $0.name, "arguments": $0.arguments]] }])
            for call in round.calls {
                if BrainTools.slow.contains(call.name), spoken.isEmpty {
                    let wait = VoiceSettings.language == "fr" ? "Je regarde." : "Let me check."
                    onSentence(wait)
                    spoken += wait + " "
                }
                let t = Date()
                let result = await BrainTools.run(call)
                appendAppLog("nb.log", String(format: "[Brain] tool %@ %.2f s", call.name, Date().timeIntervalSince(t)))
                messages.append(["role": "tool", "tool_call_id": call.id, "content": result])
            }
        }
        return spoken.isEmpty ? nil : spoken
    }

    struct ToolCall { var id: String; var name: String; var arguments: String }

    /// One streamed completion. Text goes out sentence by sentence; tool calls come back.
    private func complete(onSentence: @MainActor (String) -> Void) async throws -> (text: String, calls: [ToolCall]) {
        var req = URLRequest(url: LocalBrainServer.shared.base.appendingPathComponent("v1/chat/completions"), timeoutInterval: 120)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "messages": messages, "tools": BrainTools.schema, "stream": true,
            "temperature": 0.6, "max_tokens": 400,
            "chat_template_kwargs": ["enable_thinking": false],
        ])
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw BrainError.server("HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)") }
        var text = "", pending = ""
        var calls: [Int: ToolCall] = [:]
        for try await line in bytes.lines {
            guard line.hasPrefix("data: ") else { continue }
            let payload = line.dropFirst(6)
            if payload == "[DONE]" { break }
            guard let obj = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
                  let choice = (obj["choices"] as? [[String: Any]])?.first,
                  let delta = choice["delta"] as? [String: Any] else { continue }
            if let piece = delta["content"] as? String, !piece.isEmpty {
                text += piece
                pending += piece
                while let cut = Self.sentenceEnd(in: pending) {
                    let sentence = String(pending[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
                    pending = String(pending[cut...])
                    if !sentence.isEmpty { onSentence(sentence) }
                }
            }
            for tc in (delta["tool_calls"] as? [[String: Any]]) ?? [] {
                let i = tc["index"] as? Int ?? 0
                var call = calls[i] ?? ToolCall(id: "", name: "", arguments: "")
                if let id = tc["id"] as? String { call.id = id }
                if let f = tc["function"] as? [String: Any] {
                    if let n = f["name"] as? String { call.name += n }
                    if let a = f["arguments"] as? String { call.arguments += a }
                }
                calls[i] = call
            }
        }
        let rest = pending.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { onSentence(rest) }
        let list = calls.keys.sorted().compactMap { calls[$0] }.map { c -> ToolCall in
            var c = c
            if c.id.isEmpty { c.id = "call_\(UUID().uuidString.prefix(8))" }
            return c
        }
        return (text, list)
    }

    /// The end of the first complete sentence in `s` (after its punctuation), if any.
    static func sentenceEnd(in s: String) -> String.Index? {
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            let next = s.index(after: i)
            if c == "\n" { return next }
            if ".!?…".contains(c), next < s.endIndex, s[next] == " " {
                // "3.5" or "M. Dupont" are not ends: a digit before, or a one-letter word.
                let before = s[s.startIndex..<i]
                let lastWord = before.split(separator: " ").last ?? ""
                if c == "." && (lastWord.count <= 1 || lastWord.last?.isNumber == true) { i = next; continue }
                return next
            }
            i = next
        }
        return nil
    }

    private static func system() -> String {
        let fr = VoiceSettings.language == "fr"
        let now = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute()
                                    .locale(Locale(identifier: fr ? "fr_FR" : "en_US")))
        let projects = SessionLauncher.shared.projects.prefix(8).map { SessionLauncher.name(of: $0) }.joined(separator: ", ")
        if fr {
            return """
            Tu es Bobby, l'assistant vocal de \(ProfileStore.firstName) sur son Mac. Vous êtes en appel : tu parles à voix haute. \
            Réponds en français, en une à trois phrases courtes et naturelles, la première très courte, sans markdown, sans liste, sans lien, sans emoji. \
            On est le \(now). Utilise tes outils dès que la question porte sur ses services, son agenda, ses mails, \
            ses comptes (Gmail, Drive, Shopify) ou l'actualité ; n'invente jamais un chiffre ou une date. \
            Pour un vrai travail (coder, écrire un document, analyser en profondeur), lance une tâche avec start_task \
            puis dis-le en une phrase. Si un de tes savoir-faire (outil use_skill) correspond à la demande, \
            charge-le d'abord et suis ses consignes. Ses projets : \(projects.isEmpty ? "aucun connu" : projects).
            """ + ProfileStore.promptBlock
        }
        return """
        You are Bobby, \(ProfileStore.firstName)'s voice assistant on their Mac. You are on a call: you speak out loud. \
        Answer in English, in one to three short natural sentences, the first one very short, with no markdown, lists, links or emoji. \
        It is \(now). Use your tools whenever the question is about his services, calendar, mail, accounts \
        (Gmail, Drive, Shopify) or the news; never make up a number or a date. \
        For real work (coding, writing a document, deep analysis), start a task with start_task and say so in one sentence. \
        When one of your skills (use_skill tool) fits the request, load it first and follow it. \
        His projects: \(projects.isEmpty ? "none known" : projects).
        """ + ProfileStore.promptBlock
    }
}

// MARK: - Tools

@MainActor
enum BrainTools {
    /// Tools that take a few seconds: Bobby says "Je regarde" first.
    static let slow: Set<String> = ["ask_accounts", "search_memory", "look_at_screen"]

    /// The tools, plus "ask_agent" once the user has agents (Settings → Agents).
    static var schema: [[String: Any]] {
        var out = base
        let skills = BobbySkills.all()
        if !skills.isEmpty {
            // Only the names and descriptions here; the instructions come back when it is called.
            let list = skills.map { "\($0.name) : \($0.description)" }.joined(separator: " ; ")
            out.append(tool("use_skill", "Charge les consignes écrites d'un savoir-faire avant de faire le travail. Ses savoir-faire : \(list).",
                            ["name": ["type": "string", "enum": skills.map(\.name)]], ["name"]))
        }
        let names = MyAgentsStore.shared.agents.map(\.name)
        guard !names.isEmpty else { return out }
        return out + [tool("ask_agent", "Confie une tâche à l'un de ses agents (ils travaillent en fond et préviennent quand c'est fini).",
                           ["agent": ["type": "string", "enum": names],
                            "task": ["type": "string", "description": "La tâche, complète et autonome."]], ["agent", "task"])]
    }

    private static let base: [[String: Any]] = [
        tool("service_status", "État d'un service branché à Bobby : ventes Stripe du jour, GitHub, Vercel, Resend, n8n, Notion, rendez-vous Cal.com, sessions Claude Code/Codex en cours (agents), quotas Claude/Codex, musique, météo.",
             ["service": ["type": "string", "enum": ["stripe", "github", "vercel", "resend", "n8n", "notion", "calcom", "agents",
                                                     "claudePlan", "codexPlan", "music", "weatherToday", "weatherTomorrow"]]], ["service"]),
        tool("calendar", "Les événements de son agenda (calendrier du Mac).",
             ["day": ["type": "string", "enum": ["today", "tomorrow"]]], ["day"]),
        tool("search_mail", "Cherche dans ses derniers mails reçus (app Mail du Mac) par nom, adresse ou mots du sujet.",
             ["query": ["type": "string"]], ["query"]),
        tool("web_search", "Recherche sur internet : actualité, horaires, prix, faits récents.",
             ["query": ["type": "string"]], ["query"]),
        tool("ask_accounts", "Pose une question sur ses comptes en ligne via Claude : Gmail, Google Drive, Docs, Sheets, boutique Shopify. Plus lent (10 s).",
             ["question": ["type": "string"]], ["question"]),
        tool("start_task", "Lance une tâche de fond dans un terminal : Claude Code ou Codex travaille dessus, Bobby prévient quand c'est fini.",
             ["agent": ["type": "string", "enum": ["claude", "codex"]],
              "instruction": ["type": "string", "description": "La consigne complète, autonome."],
              "project": ["type": "string", "description": "Nom du projet (dossier), si connu."]], ["agent", "instruction"]),
        tool("send_to_conversation", "Envoie un message dans une conversation Claude Code existante, nommée par son titre (« dans la conversation X »).",
             ["request": ["type": "string", "description": "Sa demande complète, avec le titre de la conversation."]], ["request"]),
        tool("open_app", "Ouvre une application du Mac.", ["name": ["type": "string"]], ["name"]),
        tool("weather", "Météo d'une ville, aujourd'hui ou demain (prévision réelle : température, ciel, pluie, vent).",
             ["city": ["type": "string"], "day": ["type": "string", "enum": ["today", "tomorrow"]]], ["city"]),
        tool("search_memory", "Cherche dans ses conversations passées avec Claude Code et Codex (ce qui avait été dit ou décidé, où en était un projet).",
             ["question": ["type": "string"]], ["question"]),
        tool("look_at_screen", "Regarde la fenêtre qu'il a devant lui (capture) pour répondre à « comment je fais… », « c'est quoi ce bouton ».",
             ["question": ["type": "string"]], ["question"]),
        tool("send_to_claude", "Écrit un prompt et lance Claude Code en arrière-plan quand il demande de lancer quelque chose « via Claude », « dans Claude Code » ou « demande à Claude ». Son avancement et ses autorisations apparaissent dans l'encoche.",
             ["request": ["type": "string", "description": "Sa demande complète."]], ["request"]),
        tool("research", "Lance une vraie recherche ou une analyse en fond, avec plusieurs sous-agents en parallèle (web, comptes). Pour les questions qui demandent de chercher et comparer. Bobby lira le résumé quand c'est prêt.",
             ["question": ["type": "string", "description": "La demande complète."]], ["question"]),
    ]

    private static func tool(_ name: String, _ description: String, _ props: [String: Any], _ required: [String]) -> [String: Any] {
        ["type": "function", "function": ["name": name, "description": description,
                                          "parameters": ["type": "object", "properties": props, "required": required]]]
    }

    static func run(_ call: LocalBrainSession.ToolCall) async -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(call.arguments.utf8)) as? [String: Any]) ?? [:]
        func s(_ k: String) -> String { (args[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let locale = VoiceSettings.answerLocale
        switch call.name {
        case "service_status":
            guard let topic = VoiceTopic(rawValue: s("service")) else { return "Service inconnu." }
            return await LiveVoiceInfo.shared.answer(topic, locale: locale)
        case "calendar":
            return await calendar(tomorrow: s("day") == "tomorrow")
        case "search_mail":
            return searchMail(s("query"))
        case "web_search":
            return await webSearch(s("query"))
        case "ask_accounts":
            return await askAccounts(s("question"))
        case "start_task":
            return startTask(agent: s("agent"), instruction: s("instruction"), project: s("project"))
        case "send_to_conversation":
            let said = await ClaudeAppLauncher.sendToConversation(s("request"), context: s("request"))
            return said.replacingOccurrences(of: "**", with: "").components(separatedBy: "\n\n").first ?? said
        case "open_app":
            return LiveVoiceInfo.shared.openApp(s("name"), locale: locale).message
        case "weather":
            let fr = VoiceSettings.language == "fr"
            guard let w = await WeatherSource.shared.forecast(city: s("city"), tomorrow: s("day") == "tomorrow", french: fr) else {
                return "Ville introuvable ou météo indisponible."
            }
            var parts = ["\(w.city) : \(VoiceAnswer.weatherText(w.code, fr: fr)), \(w.min) à \(w.max) °C"]
            if let now = w.nowTemp, s("day") != "tomorrow" { parts.append("\(now) °C en ce moment") }
            if let rain = w.rainChance { parts.append("pluie \(rain) %") }
            if let wind = w.wind { parts.append("vent \(wind) km/h") }
            return parts.joined(separator: ", ")
        case "search_memory":
            return Assistant.spoken(await MemorySearch.answer(s("question")))
        case "look_at_screen":
            return Assistant.spoken(await ScreenHelp.answer(s("question")))
        case "send_to_claude":
            let request = s("request")
            let context = Assistant.shared.recentExchanges.map { "Moi : \($0.q)\nToi : \($0.a)" }.joined(separator: "\n")
            Task { @MainActor in
                let prompt = await ClaudeAppLauncher.writePrompt(for: request, context: context.isEmpty ? request : context + "\n\nMoi : " + request) ?? request
                _ = ClaudeAppLauncher.launch(prompt, folder: ClaudeAppLauncher.folder(for: request))
            }
            return "Claude Code se lance en arrière-plan avec le prompt ; son avancement et ses autorisations apparaîtront dans l'encoche."
        case "research":
            let q = s("question")
            Task { @MainActor in
                var answer = await SubAgents.shared.research(q, context: q)
                if answer == nil { answer = await askAccounts(q) }
                guard let answer else { return }
                Assistant.shared.show(question: q, answer: answer, files: [])
                Assistant.shared.remember(q, answer)
                // In a call, Bobby says it as soon as it's ready.
                if AppState.shared.callStart != nil {
                    for sentence in OmniVoice.sentences(Assistant.spoken(answer)).prefix(4) {
                        VoiceSpeaker.shared.enqueue(sentence, locale: VoiceSettings.answerLocale)
                    }
                }
            }
            return "Recherche lancée en fond avec des sous-agents. Dis-le en une phrase ; Bobby lira le résumé quand c'est prêt."
        case "use_skill":
            guard let skill = BobbySkills.named(s("name")) else { return "Savoir-faire inconnu." }
            return "Consignes du savoir-faire « \(skill.name) », à suivre pour ta réponse :\n\n\(skill.body)"
        case "ask_agent":
            guard let agent = MyAgentsStore.shared.agent(named: s("agent")) else { return "Agent inconnu." }
            MyAgentsStore.shared.run(agent, task: s("task").isEmpty ? nil : s("task"))
            return "Confié à \(agent.name). Il préviendra quand ce sera fini."
        default:
            return "Outil inconnu."
        }
    }

    // Calendar (Settings → Permissions → Calendar).
    private static func calendar(tomorrow: Bool) async -> String {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            return "Bobby n'a pas accès au calendrier (Réglages → Permissions → Calendrier)."
        }
        let store = EKEventStore()
        let cal = Calendar.current
        let start = cal.startOfDay(for: tomorrow ? cal.date(byAdding: .day, value: 1, to: Date())! : Date())
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
            .sorted { $0.startDate < $1.startDate }
        guard !events.isEmpty else { return "Aucun événement." }
        return events.prefix(12).map { e in
            e.isAllDay ? "Toute la journée : \(e.title ?? "")"
                       : "\(e.startDate.formatted(date: .omitted, time: .shortened)) : \(e.title ?? "")"
        }.joined(separator: "\n")
    }

    // Mail: the inbox Bobby's mail card already reads from Apple Mail.
    private static func searchMail(_ query: String) -> String {
        let mail = MailController.shared
        mail.refreshIfStale()
        guard !mail.messages.isEmpty else {
            return "L'app Mail du Mac n'a rien donné (pas ouverte ou pas de compte). Utilise ask_accounts pour Gmail."
        }
        let words = query.lowercased().folding(options: .diacriticInsensitive, locale: nil).split(separator: " ").map(String.init)
        let hits = mail.messages.filter { m in
            let hay = "\(m.sender) \(m.subject)".lowercased().folding(options: .diacriticInsensitive, locale: nil)
            return words.allSatisfy { hay.contains($0) }
        }.sorted { $0.date > $1.date }
        guard !hits.isEmpty else { return "Aucun mail récent ne correspond dans Apple Mail. Tu peux essayer ask_accounts pour chercher dans Gmail." }
        return hits.prefix(5).map { "\($0.date.formatted(date: .abbreviated, time: .shortened)) — \($0.sender) — \($0.subject)" }
            .joined(separator: "\n")
    }

    // Web: DuckDuckGo's HTML results (no key), titles and snippets of the first five.
    static func webSearch(_ query: String) async -> String {
        var comps = URLComponents(string: "https://html.duckduckgo.com/html/")!
        comps.queryItems = [URLQueryItem(name: "q", value: query)]
        var req = URLRequest(url: comps.url!, timeoutInterval: 8)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
                     forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return "La recherche web n'a pas répondu." }
        let html = String(decoding: data, as: UTF8.self)
        let titles = matches(#"class="result__a"[^>]*>(.*?)</a>"#, in: html)
        let snippets = matches(#"class="result__snippet"[^>]*>(.*?)</a>"#, in: html)
        let n = min(5, max(titles.count, snippets.count))
        guard n > 0 else { return "Aucun résultat." }
        return (0..<n).map { i in
            let t = i < titles.count ? titles[i] : ""
            let sn = i < snippets.count ? snippets[i] : ""
            return "\(t) : \(sn)"
        }.joined(separator: "\n")
    }

    private static func matches(_ pattern: String, in html: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = html as NSString
        return re.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges > 1 else { return nil }
            let raw = ns.substring(with: m.range(at: 1))
            let noTags = raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            let decoded = (try? NSAttributedString(data: Data(noTags.utf8), options: [.documentType: NSAttributedString.DocumentType.html,
                                                                                      .characterEncoding: String.Encoding.utf8.rawValue],
                                                    documentAttributes: nil))?.string ?? noTags
            return decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    // Accounts: Claude Code with the user's claude.ai connectors (Bobby's agent mode).
    private static func askAccounts(_ question: String) async -> String {
        var request = CLIRequest(model: Assistant.model,
                                 system: "Réponds en deux phrases au plus, sans markdown. Utilise ses connecteurs (Gmail, Drive, Docs, Sheets, Shopify)." + Assistant.agentRules + ProfileStore.promptBlock,
                                 prompt: question, web: true, readDir: nil, noWebPolicy: nil, timeout: 90)
        request.thinking = false
        request.agentDir = Assistant.agentFolder
        do { return try await CLIRelay.ask(.claude, request) } catch {
            return "Claude n'a pas pu répondre : \(error.localizedDescription)"
        }
    }

    // Tasks: a real Claude Code / Codex session in the terminal, in the project asked for.
    private static func startTask(agent: String, instruction: String, project: String) -> String {
        guard !instruction.isEmpty else { return "Il manque la consigne." }
        let launcher = SessionLauncher.shared
        let previousTool = launcher.tool, previousFolder = launcher.folder
        if !project.isEmpty, let match = launcher.projects.first(where: {
            SessionLauncher.name(of: $0).lowercased().contains(project.lowercased())
        }) {
            launcher.folder = match
        } else if launcher.folder == nil {
            launcher.folder = Assistant.agentFolder.path
        }
        launcher.tool = agent == "codex" ? "codex" : "claude"
        let ok = launcher.launch(prompt: instruction)
        let folder = launcher.folder.map(SessionLauncher.name(of:)) ?? ""
        launcher.tool = previousTool
        launcher.folder = previousFolder
        return ok ? "Tâche lancée avec \(agent == "codex" ? "Codex" : "Claude Code") dans \(folder). Bobby préviendra quand elle sera finie."
                  : "Impossible d'ouvrir le terminal."
    }
}
#endif

#if !APPSTORE
import SwiftUI

// MARK: - Settings → Voice: the call's brain

@MainActor
final class LocalBrainStore: ObservableObject {
    static let shared = LocalBrainStore()
    @Published private(set) var ready = LocalBrain.modelReady
    @Published private(set) var downloading = false
    @Published private(set) var progress: Double = 0
    @Published var lastError: String?

    func download() {
        guard !downloading else { return }
        downloading = true
        progress = 0
        lastError = nil
        Task {
            do {
                try FileManager.default.createDirectory(at: LocalBrain.modelsFolder, withIntermediateDirectories: true)
                let total = Double(LocalBrain.file.bytes)
                let tmp = try await OmniVoiceStore.fetch(LocalBrain.url) { written in
                    Task { @MainActor in self.progress = Double(written) / total }
                }
                try? FileManager.default.removeItem(at: LocalBrain.modelPath)
                try FileManager.default.moveItem(at: tmp, to: LocalBrain.modelPath)
            } catch {
                lastError = error.localizedDescription
            }
            downloading = false
            ready = LocalBrain.modelReady
        }
    }

    func remove() {
        Task { await LocalBrainServer.shared.stop() }
        try? FileManager.default.removeItem(at: LocalBrain.modelPath)
        ready = LocalBrain.modelReady
    }
}

/// One row: the model, its size, Download / progress / Ready + Remove.
struct LocalBrainSettingsRow: View {
    @ObservedObject private var store = LocalBrainStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("brain.title", tableName: "Localizable").font(.system(size: 13, weight: .medium))
                    Text("brain.detail", tableName: "Localizable").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                if store.ready {
                    Text("omni.ready", tableName: "Localizable").foregroundStyle(.green)
                    Button(String(localized: "omni.remove")) { store.remove() }
                } else if store.downloading {
                    ProgressView(value: store.progress).frame(width: 120)
                    Text(verbatim: "\(Int(store.progress * 100)) %").monospacedDigit().foregroundStyle(.secondary)
                } else {
                    Button(String(localized: "omni.download")) { store.download() }
                }
            }
            if let err = store.lastError {
                Text(err).font(.system(size: 11)).foregroundStyle(.red)
            }
        }
    }
}

// MARK: - Small jobs for the local brain

extension LocalBrainServer {
    /// A one-shot answer, no tools (summaries): nil when the model isn't there or is slow.
    func quick(system: String, prompt: String, maxTokens: Int = 40, timeout: TimeInterval = 6) async -> String? {
        guard LocalBrain.isActive, (try? await ready()) != nil else { return nil }
        var req = URLRequest(url: base.appendingPathComponent("v1/chat/completions"), timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "messages": [["role": "system", "content": system], ["role": "user", "content": prompt]],
            "temperature": 0.3, "max_tokens": maxTokens, "chat_template_kwargs": ["enable_thinking": false],
        ])
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let msg = ((obj["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String
        else { return nil }
        let text = msg.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"«»")))
        return text.isEmpty ? nil : text
    }
}

// MARK: - Answers that must come from data, not from the model's memory
//
// A 4B model invents the weather when asked (measured: 2 times out of 3, even told to use its tool,
// even forced to). So the weather comes straight from Open-Meteo, and news, prices or times from
// a web search made first, the model only putting the results into words.

@MainActor
enum LocalFacts {
    static func folded(_ t: String) -> String { t.lowercased().folding(options: .diacriticInsensitive, locale: nil) }

    static func isWeather(_ text: String) -> Bool {
        folded(text).range(of: #"\b(meteo|quel temps|il fait (froid|chaud|beau|moche)|va.t.il pleuvoir|il pleut|pleuvoir|neiger|temperature|weather|forecast)\b"#,
                           options: .regularExpression) != nil
    }

    /// News, prices, times, results, anything that changes: search first.
    static func needsWeb(_ text: String) -> Bool {
        folded(text).range(of: #"\b(actu|actualite|news|derniere?s?|recemment|aujourd.hui|cette semaine|prix|combien coute|tarif|horaires?|ouvert|ferme|resultat|score|qui a gagne|cours (du|de l)|bourse|sortie|annonce|latest|price|today)\b"#,
                           options: .regularExpression) != nil
    }

    /// « météo à Saint-Quentin demain » → Saint-Quentin.
    static func city(in text: String) -> String? {
        var t = text.replacingOccurrences(of: #"[?!.,;:]"#, with: " ", options: .regularExpression)
        for w in ["demain", "aujourd'hui", "aujourd’hui", "ce soir", "ce matin", "cette semaine", "ce week-end", "tomorrow", "today", "tonight"] {
            t = t.replacingOccurrences(of: w, with: " ", options: .caseInsensitive)
        }
        let words = t.split(separator: " ").map(String.init)
        guard let i = words.lastIndex(where: { ["à", "a", "au", "sur", "de", "pour", "in", "at", "for"].contains($0.lowercased()) }),
              i + 1 < words.count else { return nil }
        let city = words[(i + 1)...].joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return city.count >= 2 ? city : nil
    }

    /// The weather, in the notch's short format (nil: not a weather question, or no city found).
    static func weather(_ text: String) async -> String? {
        guard isWeather(text), let city = city(in: text) else { return nil }
        let fr = VoiceSettings.language == "fr"
        let tomorrow = folded(text).contains("demain") || folded(text).contains("tomorrow")
        guard let w = await WeatherSource.shared.forecast(city: city, tomorrow: tomorrow, french: fr) else {
            return fr ? "**Je ne trouve pas la météo de \(city).**" : "**I can't find the weather for \(city).**"
        }
        let sky = VoiceAnswer.weatherText(w.code, fr: fr)
        let when = tomorrow ? (fr ? "demain" : "tomorrow") : (fr ? "aujourd'hui" : "today")
        var lines = ["**\(w.city) \(when) : \(sky), \(w.min) à \(w.max) °C.**"]
        var details: [String] = []
        if !tomorrow, let now = w.nowTemp { details.append(fr ? "\(now) °C en ce moment" : "\(now) °C now") }
        if let rain = w.rainChance { details.append(fr ? "pluie \(rain) %" : "rain \(rain) %") }
        if let wind = w.wind { details.append(fr ? "vent \(wind) km/h" : "wind \(wind) km/h") }
        if !details.isEmpty { lines.append(details.joined(separator: " · ")) }
        return lines.joined(separator: "\n\n")
    }

    /// A question about something that changes: the web first, then the model writes from it.
    static func fromWeb(_ text: String, system: String) async -> String? {
        guard needsWeb(text) else { return nil }
        let results = await BrainTools.webSearch(text)
        return await LocalBrainServer.shared.quick(
            system: system + "\n\nRéponds uniquement à partir des résultats de recherche ci-dessous ; s'ils ne suffisent pas, dis-le.",
            prompt: "Question : \(text)\n\nRésultats :\n\(results)", maxTokens: 350, timeout: 20)
    }
}
#endif
