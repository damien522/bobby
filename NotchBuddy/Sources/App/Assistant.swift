#if !APPSTORE
import AppKit
import SwiftUI

/// Bobby's assistant (hold fn, ask, let go): a short answer in the notch, or a direct action
/// ("ouvre nec.com", "ouvre Claude"). Actions are read from the words, with no model; anything
/// else goes to Claude through the user's own plan (CLIRelay), fast model, web allowed.
@MainActor
final class Assistant: ObservableObject {
    static let shared = Assistant()

    @Published private(set) var question = ""
    @Published private(set) var answer = ""
    @Published private(set) var busy = false
    /// Files the agent wrote for this question (in ~/Documents/Bobby), shown as rendus.
    @Published private(set) var files: [String] = []
    private var task: Task<Void, Never>?

    /// Agent mode (Settings → Keys): the user's claude.ai connectors and the Bobby folder.
    static var agentMode: Bool { UserDefaults.standard.object(forKey: "agentMode") as? Bool ?? true }

    /// Where the agent may write: ~/Documents/Bobby.
    static var agentFolder: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Bobby", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// What the agent may do, on top of a system prompt.
    static var agentRules: String {
        """
        \n\nTu as accès, par ses connecteurs, à son Gmail, Google Drive, Docs, Sheets et à sa boutique Shopify, \
        et au web. Utilise-les quand la question en a besoin. Tu ne peux rien envoyer, supprimer ni publier : \
        pour un mail, prépare un brouillon. Si on te demande un document, écris-le dans \(agentFolder.path) \
        (Markdown, ou HTML pour une page), puis dis en une phrase ce que tu as fait.
        """
    }

    /// Files in the agent folder (or `dir`) changed since `date`.
    static func folderFiles(since date: Date, in dir: URL = agentFolder) -> [String] {
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return items.filter { url in
            ((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) >= date
        }.map(\.path)
    }

    // MARK: - Short memory (the fn key and calls share it)

    struct Exchange: Codable { let q: String; let a: String; var at = Date() }
    /// The last exchanges, so « va plus loin » knows about what. Kept on disk (a restart doesn't
    /// wipe them) for 24 hours; the AIs get the last 12.
    private var memory: [Exchange] = {
        guard let data = UserDefaults.standard.data(forKey: "assistant.memory"),
              let saved = try? JSONDecoder().decode([Exchange].self, from: data) else { return [] }
        return saved
    }()

    var recentExchanges: [Exchange] { Array(memory.filter { Date().timeIntervalSince($0.at) < 86_400 }.suffix(12)) }

    func remember(_ q: String, _ a: String) {
        memory = Array((memory.filter { Date().timeIntervalSince($0.at) < 86_400 } + [Exchange(q: q, a: String(a.prefix(600)))]).suffix(20))
        if let data = try? JSONEncoder().encode(memory) { UserDefaults.standard.set(data, forKey: "assistant.memory") }
    }

    private func withMemory(_ text: String) -> String {
        let thread = recentExchanges.map { "Moi : \($0.q)\nToi : \($0.a)" }.joined(separator: "\n")
        return thread.isEmpty ? text : "Nos derniers échanges :\n\(thread)\n\nMoi : \(text)"
    }

    // MARK: - Call ("Hey Bobby", design-src/notch/appel.html)

    struct CallTurn { let q: String; let a: String }
    /// The call's exchanges, so « et demain ? » follows the thread. Forgotten when the call ends.
    @Published private(set) var callTurns: [CallTurn] = []

    /// A report from one of my agents, shown in the assistant's card.
    func show(question: String, answer: String, files: [String]) {
        task?.cancel()
        busy = false
        self.question = question
        self.answer = answer
        self.files = files
    }

    func endCall() {
        callTurns = []
        LocalBrainSession.shared.reset()
    }

    /// Spoken, not read: short sentences in the answer language, nothing that only works on screen.
    private static var voiceRules: String {
        VoiceSettings.language == "fr"
            ? "\n\nTu parles à voix haute dans un appel : réponds en français, en une à trois phrases courtes, sans markdown, sans liste, sans lien ni emoji."
            : "\n\nYou are speaking out loud on a call: answer in English, in one to three short sentences, with no markdown, lists, links or emoji."
    }

    /// One turn of a call. The local brain when downloaded: its sentences go to `onSentence` as
    /// they are written (`streamed` true). Otherwise the fn key's brain (actions, then Claude through
    /// the user's plan), with the call so far as context. Nil when nothing could answer.
    func voiceTurn(_ raw: String, onSentence: @escaping @MainActor (String) -> Void) async -> (text: String, streamed: Bool)? {
        if LocalBrain.isActive {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            question = text
            answer = ""
            busy = true
            defer { busy = false }
            if let reply = await LocalBrainSession.shared.turn(text, onSentence: { [weak self] s in
                self?.answer += (self?.answer.isEmpty == false ? " " : "") + s
                onSentence(s)
            }) {
                callTurns.append(CallTurn(q: text, a: reply))
                remember(text, reply)
                return (reply, true)
            }
            appendAppLog("nb.log", "[Assistant] local brain failed, Claude answers")
        }
        return await claudeVoiceTurn(raw).map { ($0, false) }
    }

    private func claudeVoiceTurn(_ raw: String) async -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        task?.cancel()
        question = text
        answer = ""
        busy = true
        defer { busy = false }
        if let done = Self.act(text) {
            answer = done
            callTurns.append(CallTurn(q: text, a: done))
            remember(text, done)
            return done
        }
        let prompt = withMemory(text)
        let agent = Self.agentMode
        var request = CLIRequest(model: Self.model, system: Self.system + Self.voiceRules + (agent ? Self.agentRules : ""),
                                 prompt: prompt, web: true, readDir: nil, noWebPolicy: nil, timeout: agent ? 240 : 60)
        request.thinking = false
        if agent { request.agentDir = Self.agentFolder }
        do {
            let reply = try await CLIRelay.ask(.claude, request).trimmingCharacters(in: .whitespacesAndNewlines)
            answer = reply
            callTurns.append(CallTurn(q: text, a: reply))
            remember(text, reply)
            return reply
        } catch {
            appendAppLog("nb.log", "[Assistant] call turn failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// The model the assistant asks (Claude Code alias): fast by default.
    static var model: String { UserDefaults.standard.string(forKey: "assistantModel") ?? "haiku" }

    /// Bobby's own rules, then who the user is (Settings → Profile).
    static var system: String { systemBase + ProfileStore.promptBlock }

    private static let systemBase = """
        Tu es Bobby, l'assistant dans le notch du Mac. Va droit au but : pas d'introduction, pas de titre. \
        Ne parle jamais de tes outils ni de ce que tu n'as pas besoin de faire. \
        Réponds dans la langue de la question. Cherche sur le web seulement si la réponse peut avoir changé \
        (actualité, prix, horaires, météo).
        """

    /// The fn key only: answers read in the notch, shaped like Lemon's (the answer in bold, then a few bullets if needed).
    static let readRules = """
        \n\nFormat (Markdown, lu dans une petite fenêtre) : commence toujours par une phrase en gras (**…**) qui \
        répond directement, sans étiquette devant (jamais « TL;DR », « Résumé » ni « En bref »). Question simple : ajoute au plus une ou deux phrases de contexte, sans liste. Question qui demande \
        une explication, une comparaison ou une marche à suivre : une courte phrase d'introduction (« Voici les raisons \
        principales : »), puis 3 à 5 puces « - **Mot-clé :** une phrase. » ; des sous-puces seulement pour une comparaison \
        (avantages, inconvénients) ; des étapes numérotées pour une marche à suivre. 120 mots au plus. \
        Pas de titre, pas de tableau, pas de lien.
        """

    /// Bobby gathering his sub-agents' reports into one answer (SubAgents.swift).
    static var gatherSystem: String {
        system + readRules + "\n\nTu rassembles les comptes rendus de tes sous-agents en une seule réponse : garde les chiffres "
            + "et ce qui compte pour l'utilisateur, ne cite pas les sous-agents, ne répète rien."
    }

    /// Markdown made to be heard: no stars, no bullet signs.
    static func spoken(_ markdown: String) -> String {
        markdown.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "(?m)^\\s*([-*•]|\\d+\\.)\\s+", with: "", options: .regularExpression)
    }

    /// The fn key only: text to use elsewhere is pasted where the user types, not shown.
    private static let pasteRules = """
        \n\nQuand on te demande d'écrire, rédiger, reformuler ou coder quelque chose à utiliser ailleurs \
        (un prompt, un mail, un message, un texte, du code), écris ce contenu complet entre <coller> et </coller> : \
        Bobby le colle directement là où l'utilisateur écrit. Hors des balises, une seule phrase de six mots au plus \
        (par exemple « Prompt collé. »), sans gras. Pour une question, pas de balises.
        """

    /// « Écris un mail », « rédige », « reformule »…: Claude writes what gets pasted.
    static func wantsWriting(_ text: String) -> Bool {
        let t = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return t.range(of: #"\b(ecris|ecrire|redige|rediger|reformule|traduis|prompt|brouillon|write|draft|rewrite|translate)"#,
                       options: .regularExpression) != nil
    }

    /// « Traduis », « translate ».
    static func wantsTranslation(_ text: String) -> Bool {
        let t = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return t.range(of: #"\b(tradui|traduction|translat)"#, options: .regularExpression) != nil
    }

    /// The question points at something highlighted or in front: « ce que j'ai surligné », « ce texte », « ça ».
    static func refersToSelection(_ text: String) -> Bool {
        let t = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return t.range(of: #"(surlign|selectionn|selection\b|ce texte|ce passage|ce paragraphe|cette phrase|ce mail|ce message|\b(traduis|resume|explique|corrige|reformule)[- ]?(moi )?(ca|ceci|cela)\b|highlighted|selected|this text)"#,
                       options: .regularExpression) != nil
    }

    /// The highlighted text translated with the « traduction » skill: by the local brain when it is
    /// there (a few seconds, nothing leaves the Mac), else by Claude. Nil when neither answered.
    static func translate(_ selection: String, asked: String, skill: BobbySkill) async -> String? {
        let prompt = "Demande : \(asked)\n\nTexte à traduire :\n\(selection)"
        if LocalBrain.isActive,
           let local = await LocalBrainServer.shared.quick(system: skill.body, prompt: prompt,
                                                           maxTokens: min(4000, selection.count + 200), timeout: 60) {
            appendAppLog("nb.log", "[Assistant] translated locally (\(local.count) characters)")
            return local
        }
        var request = CLIRequest(model: "haiku", system: skill.body, prompt: prompt, web: false, readDir: nil,
                                 noWebPolicy: nil, timeout: 60)
        request.thinking = false
        return (try? await CLIRelay.ask(.claude, request))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The fn key's local brain: the notch's short format, its tools, today's date.
    static var localSystem: String {
        let now = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute()
                                    .locale(Locale(identifier: VoiceSettings.language == "fr" ? "fr_FR" : "en_US")))
        return system + readRules
            + "\n\nOn est le \(now). Utilise tes outils dès que la question porte sur l'actualité, la météo (outil weather), "
            + "ses services, son agenda, ses mails ou ses comptes ; n'invente jamais un chiffre ou une date. "
            + "Si un de tes savoir-faire (outil use_skill) correspond à la demande, charge-le d'abord et suis ses consignes."
    }

    /// The text between <coller> tags (to paste) and what is left to show.
    static func splitPaste(_ reply: String) -> (paste: String?, said: String) {
        guard let open = reply.range(of: "<coller>"),
              let close = reply.range(of: "</coller>", range: open.upperBound..<reply.endIndex) else { return (nil, reply) }
        let paste = String(reply[open.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let said = (String(reply[..<open.lowerBound]) + String(reply[close.upperBound...])).trimmingCharacters(in: .whitespacesAndNewlines)
        return (paste.isEmpty ? nil : paste, said)
    }

    func ask(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            appendAppLog("nb.log", "[Assistant] nothing heard")
            FlowDictation.shared.pill.flash(.failed)
            return
        }
        task?.cancel()
        question = text
        answer = ""
        files = []
        busy = true
        // The notch stays closed while Bobby works (a spinner and a word); the answer opens it.
        AppState.shared.assistantStatus = ClaudeAppLauncher.wants(text) || ClaudeAppLauncher.wantsConversation(text)
            ? String(localized: "assistant.status-launch", defaultValue: "Starting Claude…")
            : MemorySearch.wants(text)
            ? String(localized: "assistant.status-memory", defaultValue: "Searching your conversations…")
            : ScreenHelp.wants(text)
            ? String(localized: "assistant.status-screen", defaultValue: "Looking at your screen…")
            : SubAgents.looksLikeResearch(text)
            ? String(localized: "assistant.status-research", defaultValue: "Searching…")
            : String(localized: "assistant.status-thinking", defaultValue: "Thinking…")
        appendAppLog("nb.log", "[Assistant] asked (\(text.count) characters)")
        // « Demande à Mails de… »: one of my agents takes it (Settings → Agents).
        if let (agent, job) = Self.delegation(text) {
            MyAgentsStore.shared.run(agent, task: job)
            answer = String(localized: "agents.handed \(agent.name)")
            remember(text, answer)
            busy = false
            NotificationCenter.default.post(name: .assistantAnswered, object: nil)
            return
        }
        // « Envoie dans la conversation Analyse page produit… »: that conversation, resumed.
        if ClaudeAppLauncher.wantsConversation(text) {
            task = Task { [weak self] in
                guard let self else { return }
                let said = await ClaudeAppLauncher.sendToConversation(text, context: self.withMemory(text))
                guard !Task.isCancelled else { return }
                self.answer = said
                self.remember(text, said)
                self.busy = false
                NotificationCenter.default.post(name: .assistantAnswered, object: nil)
            }
            return
        }
        // « Lance une recherche via Claude sur… »: Bobby writes the prompt and sends it in the Claude app.
        if ClaudeAppLauncher.wants(text) {
            task = Task { [weak self] in
                guard let self else { return }
                let prompt = await ClaudeAppLauncher.writePrompt(for: text, context: self.withMemory(text)) ?? text
                guard !Task.isCancelled else { return }
                let how = ClaudeAppLauncher.launch(prompt, folder: ClaudeAppLauncher.folder(for: text))
                if how == .failed {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(prompt, forType: .string)
                }
                let quoted = prompt.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n")
                let head: String
                switch how {
                case .background: head = String(localized: "claude-app.sent", defaultValue: "**Sent to Claude Code.** Its progress shows in the notch.")
                case .terminal:   head = String(localized: "claude-app.terminal", defaultValue: "**Opened in the terminal this once:** Claude Code asks whether to trust this folder.")
                case .failed:     head = String(localized: "claude-app.failed", defaultValue: "**I couldn't start it.** The prompt is on the clipboard.")
                }
                self.answer = head + "\n\n" + quoted
                self.remember(text, self.answer)
                self.busy = false
                NotificationCenter.default.post(name: .assistantAnswered, object: nil)
            }
            return
        }
        if let done = Self.act(text) {
            appendAppLog("nb.log", "[Assistant] action done")
            answer = done
            remember(text, done)
            busy = false
            NotificationCenter.default.post(name: .assistantAnswered, object: nil)
            SoundEngine.shared.play("approve")
            return
        }
        task = Task { [weak self] in
            // « Traduis ça », « résume ce texte »: what is highlighted in the app in front (⌘C only
            // when the question points at it, so nothing is copied behind the user's back).
            let selection = await FlowPaste.selection(copy: Self.refersToSelection(text)).map { String($0.prefix(6000)) }
            if let selection { appendAppLog("nb.log", "[Assistant] selection \(selection.count) characters") }
            if let selection, Self.wantsTranslation(text), let skill = BobbySkills.named("traduction") {
                let reply = await Self.translate(selection, asked: text, skill: skill)
                guard let self, !Task.isCancelled else { return }
                if let reply {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(reply, forType: .string)
                }
                self.answer = reply.map { $0 + "\n\n" + String(localized: "assistant.copied", defaultValue: "On the clipboard ✓") }
                    ?? String(localized: "assistant.translate-failed", defaultValue: "**I couldn't translate it.**")
                self.remember(text, self.answer)
                self.busy = false
                SoundEngine.shared.play("finish")
                NotificationCenter.default.post(name: .assistantAnswered, object: nil)
                return
            }
            // The question with what is highlighted, for whoever answers it.
            let asked = selection.map { "Texte sélectionné :\n\"\"\"\n\($0)\n\"\"\"\n\n\(text)" } ?? text
            // « Qu'est-ce qu'on avait décidé… »: the user's past Claude Code and Codex conversations.
            // « Comment je fais… », or « ce que j'ai surligné » with nothing readable: the window in front, seen by Claude.
            if MemorySearch.wants(text) || ScreenHelp.wants(text) || (selection == nil && Self.refersToSelection(text)) {
                let reply = MemorySearch.wants(text) ? await MemorySearch.answer(text) : await ScreenHelp.answer(text)
                guard let self, !Task.isCancelled else { return }
                self.answer = reply
                self.remember(text, reply)
                self.busy = false
                SoundEngine.shared.play("finish")
                NotificationCenter.default.post(name: .assistantAnswered, object: nil)
                return
            }
            // A research or an analysis: Bobby's sub-agents, in parallel (nil: one answer is enough).
            if SubAgents.looksLikeResearch(text),
               let gathered = await SubAgents.shared.research(text, context: self?.withMemory(text) ?? text) {
                guard let self, !Task.isCancelled else { return }
                self.answer = gathered
                self.remember(text, gathered)
                self.busy = false
                SoundEngine.shared.play("finish")
                NotificationCenter.default.post(name: .assistantAnswered, object: nil)
                return
            }
            // A simple question: the local brain on this Mac (web, weather, services…), a second
            // instead of five, with its skills (a translation). Writing to paste, and anything it
            // can't answer, stay with Claude.
            if LocalBrain.isActive, !Self.wantsWriting(text) || Self.wantsTranslation(text), !SubAgents.looksLikeResearch(text) {
                let t0 = Date()
                // Data first: the weather from Open-Meteo, news and prices from a web search.
                var reply = await LocalFacts.weather(text)
                if reply == nil { reply = await LocalFacts.fromWeb(text, system: Self.system + Self.readRules) }
                if reply == nil {
                    reply = await LocalBrainSession(system: Self.localSystem).turn(self?.withMemory(asked) ?? asked, onSentence: { _ in })
                }
                if let reply, !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    appendAppLog("nb.log", String(format: "[Assistant] local answer in %.1f s", Date().timeIntervalSince(t0)))
                    guard let self, !Task.isCancelled else { return }
                    self.answer = reply.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.remember(text, self.answer)
                    self.busy = false
                    SoundEngine.shared.play("finish")
                    NotificationCenter.default.post(name: .assistantAnswered, object: nil)
                    return
                }
            }
            let agent = Self.agentMode
            let started = Date()
            // A research one agent can do alone: Sonnet, not the fast model.
            let model = SubAgents.looksLikeResearch(text) ? SubAgents.model : Self.model
            var request = CLIRequest(model: model, system: Self.system + Self.readRules + Self.pasteRules + (agent ? Self.agentRules : ""),
                                     prompt: self?.withMemory(asked) ?? asked, web: true, readDir: nil, noWebPolicy: nil,
                                     timeout: agent ? 240 : 60)
            request.thinking = false
            if agent { request.agentDir = Self.agentFolder }
            var reply: String
            do { reply = try await CLIRelay.ask(.claude, request) } catch {
                reply = error.localizedDescription
                appendAppLog("nb.log", "[Assistant] Claude failed: \(error.localizedDescription)")
                // Offline, or a limit: the local brain answers instead, and says so.
                if LocalBrain.isActive,
                   let local = await LocalBrainSession(system: Self.localSystem).turn(text, onSentence: { _ in }) {
                    reply = local + "\n\n" + String(localized: "assistant.local-fallback", defaultValue: "_Local answer: Claude didn't reply._")
                }
            }
            appendAppLog("nb.log", "[Assistant] answer \(reply.count) characters")
            guard let self, !Task.isCancelled else { return }
            var (paste, said) = Self.splitPaste(reply.trimmingCharacters(in: .whitespacesAndNewlines))
            if let paste {
                // A prompt, a mail, code…: straight where the user types (the notch never takes the focus).
                let done: String
                switch FlowPaste.insert(paste) {
                case .pasted:   done = String(localized: "assistant.pasted", defaultValue: "Pasted ✓")
                case .noAccess, .noField: done = String(localized: "assistant.copied", defaultValue: "On the clipboard ✓")
                }
                appendAppLog("nb.log", "[Assistant] pasted \(paste.count) characters")
                said = said.isEmpty ? done : said + " " + done
            }
            self.answer = said
            self.remember(text, paste.map { said + "\n" + $0 } ?? said)
            if agent { self.files = Self.folderFiles(since: started) }
            self.busy = false
            SoundEngine.shared.play("finish")
            NotificationCenter.default.post(name: .assistantAnswered, object: nil)
        }
    }

    /// "Continue in the chat": the question and its answer become the chat's first exchange.
    func continueInChat() {
        let state = AppState.shared
        state.chatHistory.append(ChatMessage(role: .user, content: question))
        if !answer.isEmpty { state.chatHistory.append(ChatMessage(role: .assistant, content: answer)) }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .prompt }
    }

    // MARK: - Direct actions

    /// « Demande à Mails de trier… », « lance Recherche : … »: the agent and what to do, when the
    /// words start with such a verb and name one of my agents.
    static func delegation(_ text: String) -> (MyAgent, String)? {
        let original = Array(text)
        let lower = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        guard Array(lower).count == original.count,
              lower.range(of: #"^(ok |hey |bobby,? )?(demande|dis|lance|envoie|confie|passe|ask|tell)\b"#, options: .regularExpression) != nil
        else { return nil }
        for agent in MyAgentsStore.shared.agents {
            let name = agent.name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            guard !name.isEmpty else { continue }
            for lead in [" a l'agent ", " a ", " au ", "lance ", " ask ", " tell "] {
                guard let r = lower.range(of: lead + name) else { continue }
                let end = lower.distance(from: lower.startIndex, to: r.upperBound)
                var job = String(original[end...]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                for cut in ["de ", "d'", "d’", "qu'il ", "que ", "to "] where job.lowercased().hasPrefix(cut) {
                    job = String(job.dropFirst(cut.count)); break
                }
                return (agent, job.isEmpty ? agent.instructions : job)
            }
        }
        return nil
    }

    /// What was done, or nil when the words ask no action Bobby knows.
    static func act(_ text: String) -> String? {
        if let url = siteURL(text) {
            NSWorkspace.shared.open(url)
            return String(format: String(localized: "assistant.open-site %@", defaultValue: "Opening %@."), url.host ?? url.absoluteString)
        }
        if let name = VoiceQuery.appToOpen(text) {
            let wanted = aliases[IntentParser.normalise(name)] ?? name
            return LiveVoiceInfo.shared.openApp(wanted, locale: Locale.current).message
        }
        return nil
    }

    /// Names speech recognition tends to get wrong.
    static let aliases: [String: String] = ["cloud": "Claude", "clode": "Claude", "chat gpt": "ChatGPT",
                                            "tchat gpt": "ChatGPT", "code x": "Codex"]

    private static let openVerbs: Set<String> = ["ouvre", "ouvrir", "open", "va", "vas", "aller", "lance", "affiche"]

    /// A site asked for by name: "ouvre nec.com", "va sur nec point com", "open apple dot com".
    static func siteURL(_ text: String) -> URL? {
        var s = " " + text.lowercased() + " "
        for (spoken, dot) in [(" point ", "."), (" dot ", ".")] { s = s.replacingOccurrences(of: spoken, with: dot) }
        let words = s.split(whereSeparator: { $0 == " " || $0 == "," }).map {
            String($0).trimmingCharacters(in: CharacterSet(charactersIn: ".!?«»\"'"))
        }
        guard words.contains(where: { openVerbs.contains($0) }) else { return nil }
        guard let host = words.last(where: { w in
            let parts = w.split(separator: ".")
            return parts.count >= 2 && parts.last!.count >= 2 && parts.last!.allSatisfy(\.isLetter)
                && w.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "/" }
        }) else { return nil }
        return URL(string: host.hasPrefix("http") ? host : "https://" + host)
    }
}

// MARK: - The answer in the notch

/// The answer card's height, from what it holds (nil: the layout's own height).
enum AssistantLayout {
    nonisolated(unsafe) static var height: CGFloat?
    static let range: ClosedRange<CGFloat> = 118...340
}

private struct AssistantContentHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct AssistantView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var assistant = Assistant.shared
    @ObservedObject private var subAgents = SubAgents.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                MiniBotCanvasView(task: AgentTask(id: "assistant", name: "Bobby", color: "#FF7A6B",
                                                  state: assistant.busy ? .thinking : .finished, steps: [], source: .claudeCode))
                    .frame(width: 34, height: 28)
                Text(verbatim: assistant.question).font(.system(size: 11)).foregroundColor(Color(hex: "#A9A6B2")).lineLimit(1)
                Spacer()
                if !assistant.busy && !assistant.answer.isEmpty {
                    // Small icons instead of a row of big buttons: the height goes to the answer.
                    IconChip(symbol: "bubble.left", help: String(localized: "assistant.chat", defaultValue: "Continue in the chat")) {
                        assistant.continueInChat()
                    }
                    IconChip(symbol: "speaker.wave.2", help: String(localized: "assistant.speak", defaultValue: "Read aloud")) {
                        VoiceSpeaker.shared.speak(assistant.answer.replacingOccurrences(of: "**", with: "")
                            .replacingOccurrences(of: "(?m)^\\s*([-*•]|\\d+\\.)\\s+", with: "", options: .regularExpression),
                                                  locale: Locale.current)
                    }
                }
                if !assistant.answer.isEmpty {
                    Button(String(localized: "assistant.copy", defaultValue: "Copy")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(assistant.answer, forType: .string)
                    }
                    .buttonStyle(.plain).font(.system(size: 11.5)).foregroundColor(Color(hex: "#A9A6B2"))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#2A2A2F"), lineWidth: 1))
                }
            }
            ScrollView(.vertical, showsIndicators: false) {
                if assistant.busy && subAgents.run?.question == assistant.question {
                    SubAgentsCardView().frame(maxWidth: .infinity, alignment: .leading)
                } else if assistant.busy {
                    Text(verbatim: String(localized: "assistant.thinking", defaultValue: "Thinking…"))
                        .font(.system(size: 12.5))
                        .foregroundColor(Color(hex: "#77737F"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    // The answer in bold, then bullets when it needs them (Lemon's shape).
                    VStack(alignment: .leading, spacing: 6) {
                        ChatMarkdownView(markdown: assistant.answer, scale: NotchLook.textScale)
                        SubAgentsCardView()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: AssistantContentHeight.self, value: g.size.height)
                    })
                }
            }
            if !assistant.files.isEmpty {
                HStack(spacing: 6) { ForEach(assistant.files, id: \.self) { RenduChip(path: $0) } }
            }
        }
        .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 14)
        // Dynamic Island: the card is as tall as its answer (tab bar 42 + question row 37 + files + padding).
        .onPreferenceChange(AssistantContentHeight.self) { content in
            guard content > 0 else { return }
            let files: CGFloat = assistant.files.isEmpty ? 0 : 34
            let h = min(AssistantLayout.range.upperBound, max(AssistantLayout.range.lowerBound, 42 + 37 + content + files + 20))
            guard abs((AssistantLayout.height ?? 0) - h) > 2 else { return }
            AssistantLayout.height = h
            NotificationCenter.default.post(name: .islandResize, object: nil)
        }
    }
}
/// A small round icon button in the assistant's header.
private struct IconChip: View {
    let symbol: String
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Color(hex: "#A9A6B2"))
                .frame(width: 26, height: 22)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: "#2A2A2F"), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
extension Notification.Name {
    /// The fn assistant's answer is in: the island folds after the auto-close delay, unless pointed at.
    static let assistantAnswered = Notification.Name("notchBuddy.assistantAnswered")
}
#endif
