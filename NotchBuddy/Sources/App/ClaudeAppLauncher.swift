#if !APPSTORE
import AppKit

// MARK: - « Lance via Claude… »
//
// Bobby writes the prompt and starts Claude Code on it, in the project named or the launcher's
// folder, with no window (BackgroundClaude). Its permissions, plan and end come to the notch
// through Bobby's hooks; the Home row replies to it, opens it in the Claude app, or closes it.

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
        """ + ProfileStore.promptBlock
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

    enum Launch { case background, terminal, failed }

    /// Claude Code with no window when the folder is trusted (BackgroundClaude); else the visible
    /// terminal, once, so the user answers Claude Code's trust question there.
    static func launch(_ prompt: String, folder: String) -> Launch {
        if BackgroundClaude.isTrusted(folder) {
            return BackgroundClaude.shared.start(prompt: prompt, folder: folder) != nil ? .background : .failed
        }
        let launcher = SessionLauncher.shared
        let previousTool = launcher.tool, previousFolder = launcher.folder
        launcher.tool = "claude"
        launcher.folder = folder
        let ok = launcher.launch(prompt: prompt)
        launcher.tool = previousTool
        launcher.folder = previousFolder
        appendAppLog("nb.log", "[ClaudeApp] \((folder as NSString).lastPathComponent) not trusted yet: terminal \(ok ? "opened" : "failed")")
        return ok ? .terminal : .failed
    }
}
#endif
