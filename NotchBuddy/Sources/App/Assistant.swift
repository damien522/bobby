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

    /// Files in the agent folder changed since `date`.
    static func folderFiles(since date: Date) -> [String] {
        let dir = agentFolder
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return items.filter { url in
            ((try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) >= date
        }.map(\.path)
    }

    /// The model the assistant asks (Claude Code alias): fast by default.
    static var model: String { UserDefaults.standard.string(forKey: "assistantModel") ?? "haiku" }

    private static let system = """
        Tu es Bobby, l'assistant dans le notch du Mac. Réponds à la question en une ou deux phrases courtes, \
        directement : pas d'introduction, pas de titre, pas de « TL;DR », pas de markdown, pas de liste. \
        Réponds dans la langue de la question. Cherche sur le web seulement si la réponse peut avoir changé \
        (actualité, prix, horaires, météo).
        """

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
        // NSApp.delegate is SwiftUI's adaptor, not AppDelegate: open the island the way the hooks do.
        NotificationCenter.default.post(name: .hookExpand, object: IslandView.assistant)
        appendAppLog("nb.log", "[Assistant] asked (\(text.count) characters)")
        if let done = Self.act(text) {
            appendAppLog("nb.log", "[Assistant] action done")
            answer = done
            busy = false
            SoundEngine.shared.play("approve")
            return
        }
        task = Task { [weak self] in
            let agent = Self.agentMode
            let started = Date()
            var request = CLIRequest(model: Self.model, system: Self.system + (agent ? Self.agentRules : ""),
                                     prompt: text, web: true, readDir: nil, noWebPolicy: nil, timeout: agent ? 240 : 60)
            request.thinking = false
            if agent { request.agentDir = Self.agentFolder }
            let reply: String
            do { reply = try await CLIRelay.ask(.claude, request) } catch {
                reply = error.localizedDescription
                appendAppLog("nb.log", "[Assistant] Claude failed: \(error.localizedDescription)")
            }
            appendAppLog("nb.log", "[Assistant] answer \(reply.count) characters")
            guard let self, !Task.isCancelled else { return }
            self.answer = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            if agent { self.files = Self.folderFiles(since: started) }
            self.busy = false
            SoundEngine.shared.play("finish")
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

struct AssistantView: View {
    @ObservedObject var state: AppState
    @ObservedObject private var assistant = Assistant.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                MiniBotCanvasView(task: AgentTask(id: "assistant", name: "Bobby", color: "#FF7A6B",
                                                  state: assistant.busy ? .thinking : .finished, steps: [], source: .claudeCode))
                    .frame(width: 34, height: 28)
                Text(verbatim: assistant.question).font(.system(size: 12.5)).foregroundColor(Color(hex: "#A9A6B2")).lineLimit(1)
                Spacer()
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
                Text(verbatim: assistant.busy ? String(localized: "assistant.thinking", defaultValue: "Thinking…") : assistant.answer)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(hex: assistant.busy ? "#77737F" : "#F3F2F5"))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !assistant.files.isEmpty {
                HStack(spacing: 6) { ForEach(assistant.files, id: \.self) { RenduChip(path: $0) } }
            }
            if !assistant.busy && !assistant.answer.isEmpty {
                HStack(spacing: 8) {
                    SecondaryButton(String(localized: "assistant.chat", defaultValue: "Continue in the chat")) { assistant.continueInChat() }
                    SecondaryButton(String(localized: "assistant.speak", defaultValue: "Read aloud")) {
                        VoiceSpeaker.shared.speak(assistant.answer, locale: Locale.current)
                    }
                }
            }
        }
        .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 14)
    }
}
#endif
