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

    /// « Envoie dans la conversation X… », « demande dans la discussion Y… ».
    static func wantsConversation(_ text: String) -> Bool {
        let t = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        // A sending verb, then the conversation: « envoie ça à la conv Analyse… », « demande dans le chat Bobby… ».
        // « On voit » / « en voie » at the start: how dictation often hears « envoie ».
        let verb = #"(^\W*(on voit|en voie)\b|\b(envoie|envoyer|envoies|envoi|envoit|demande|demander|ecris|ecrire|colle|coller|balance|mets|poste|dis(?![- ]moi)|send|ask|tell|write|post)\b)"#
        let noun = #"\b(conversation|conv|convo|discussion|session|chat)\b"#
        guard let v = t.range(of: verb, options: .regularExpression),
              let n = t.range(of: noun, options: .regularExpression) else { return false }
        return v.lowerBound < n.lowerBound
    }

    /// Finds the conversation the request names, writes the message and resumes it in the background.
    /// What to tell the user.
    static func sendToConversation(_ request: String, context: String) async -> String {
        let list = await Task.detached { ConversationIndex.recent() }.value
        guard let conv = ConversationIndex.best(for: request, in: list) else {
            appendAppLog("nb.log", "[ClaudeApp] conversation: none matched (\(list.count) recent)")
            return String(localized: "conv.notfound", defaultValue: "**I can't find that conversation.** Say a few words of its title.")
        }
        // The Claude app may be writing in it right now: only one writer at a time.
        if Date().timeIntervalSince(conv.modified) < 60, !BackgroundClaude.shared.isBackground(conv.id) {
            return String(format: String(localized: "conv.busy %@", defaultValue: "**« %@ » is working right now.** Try again when it's done."), conv.title)
        }
        let hint = "Ce message part dans la conversation existante « \(conv.title) », qui a déjà tout son contexte : "
            + "écris seulement ce qu'il faut y demander, sans la présenter ni la nommer.\n\n"
        let prompt = await writePrompt(for: request, context: hint + context) ?? request
        // Open in the Claude app (or a terminal): Bobby can't write in it, so it shows it with the message to paste.
        let openElsewhere = await Task.detached { ConversationIndex.isOpen(conv.id) }.value
        if openElsewhere, !BackgroundClaude.shared.isBackground(conv.id) {
            if await pasteAndSend(prompt, session: conv.id) {
                appendAppLog("nb.log", "[ClaudeApp] conversation \(conv.id.prefix(8)) open in the app: typed and sent")
                return String(format: String(localized: "conv.typed %@", defaultValue: "**Sent in « %@ »** (typed into the Claude app)."), conv.title)
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(prompt, forType: .string)
            appendAppLog("nb.log", "[ClaudeApp] conversation \(conv.id.prefix(8)) open elsewhere: shown, message on the clipboard")
            return String(format: String(localized: "conv.open %@", defaultValue: "**« %@ » is open in the Claude app.** I showed it to you and put the message on the clipboard: paste it (⌘V) and send."), conv.title)
        }
        let ok = BackgroundClaude.isTrusted(conv.folder)
            && BackgroundClaude.shared.start(prompt: prompt, folder: conv.folder, resume: conv.id) != nil
        appendAppLog("nb.log", "[ClaudeApp] conversation \(conv.id.prefix(8)): \(ok ? "resumed" : "failed")")
        if !ok {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(prompt, forType: .string)
            return String(format: String(localized: "conv.failed %@", defaultValue: "**I couldn't resume « %@ ».** The message is on the clipboard."), conv.title)
        }
        let quoted = prompt.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n")
        return String(format: String(localized: "conv.sent %@", defaultValue: "**Sent in « %@ ».** Its progress shows in the notch."), conv.title) + "\n\n" + quoted
    }

    /// Shows the conversation in the Claude app, puts the cursor in its message box, pastes `text`
    /// and presses Return. False (nothing typed) without Accessibility, if the app isn't in front,
    /// or if its message box can't be found.
    static func pasteAndSend(_ text: String, session id: String) async -> Bool {
        guard AXIsProcessTrusted(), let url = URL(string: "claude://resume?session=\(id)") else { return false }
        NSWorkspace.shared.open(url)
        for _ in 0..<30 where NSWorkspace.shared.frontmostApplication?.bundleIdentifier != bundleId {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == bundleId else { return false }
        try? await Task.sleep(for: .milliseconds(1200))   // the conversation loads
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        // Electron shows its page to accessibility only when asked.
        AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        guard let box = messageBox(ax) else {
            appendAppLog("nb.log", "[ClaudeApp] no message box found")
            return false
        }
        AXUIElementSetAttributeValue(box, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        try? await Task.sleep(for: .milliseconds(250))
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleId, SessionDrop.paste(text) else { return false }
        try? await Task.sleep(for: .milliseconds(500))
        let source = CGEventSource(stateID: .combinedSessionState)
        CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: source, virtualKey: 36, keyDown: false)?.post(tap: .cghidEventTap)
        return true
    }

    /// The text box that has the focus, else the last text area of the window (the message box sits at the bottom).
    private static func messageBox(_ app: AXUIElement) -> AXUIElement? {
        func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
        }
        func role(_ e: AXUIElement) -> String { attr(e, kAXRoleAttribute) as? String ?? "" }
        if let f = attr(app, kAXFocusedUIElementAttribute), CFGetTypeID(f) == AXUIElementGetTypeID() {
            let focused = f as! AXUIElement
            if role(focused) == kAXTextAreaRole { return focused }
        }
        guard let w = attr(app, kAXFocusedWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() else { return nil }
        var queue = [w as! AXUIElement], last: AXUIElement?, seen = 0
        while !queue.isEmpty, seen < 6000 {
            let e = queue.removeFirst()
            seen += 1
            if role(e) == kAXTextAreaRole { last = e }
            queue += (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []
        }
        return last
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
