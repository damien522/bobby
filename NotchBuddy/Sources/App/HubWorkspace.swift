#if !APPSTORE
import AppKit
import SwiftUI
import WebKit

// MARK: - Agents → Workspace
//
// The office where you see your agents work (design-src/office/workspace-v2.html): a Bobby per
// session or agent, at a desk while it works, at the door while it waits for you, on the sofa when
// it's done. The drawing is the approved page (Resources/Workspace/workspace.html); Bobby feeds it
// the agents it follows every second, and its buttons answer the notch's real approvals.

struct HubWorkspacePage: View {
    var body: some View { WorkspaceWebView() }
}

/// What the office shows, built from what the notch follows.
@MainActor
enum WorkspaceFeed {
    static func agents() -> [[String: Any]] {
        let state = AppState.shared
        let approval = state.pendingApproval
        var out: [[String: Any]] = []

        for task in state.tasks {
            let lines = task.sessionLines.isEmpty
                ? [SessionLine(id: task.id, title: task.name, state: task.state, lastStep: task.steps.last ?? "", isShown: true)]
                : task.sessionLines
            for line in lines {
                // A pill with nothing behind it (an idle integration) has no one at the office.
                if task.isIntegration && line.state == .idle && task.sessionLines.isEmpty { continue }
                let waits = approval.map { $0.sessionId == line.id || (task.sessionLines.isEmpty && $0.pillId == task.pill) } ?? false
                var steps: [[String]] = []
                if line.isShown {
                    for (i, step) in task.steps.enumerated().suffix(5) {
                        steps.append([i < task.stepIndex ? "ok" : (i == task.stepIndex ? "now" : "todo"), step])
                    }
                } else if !line.lastStep.isEmpty {
                    steps = [["now", line.lastStep]]
                }
                var item: [String: Any] = [
                    "id": task.sessionLines.isEmpty ? task.id : "\(task.id)|\(line.id)",
                    "name": line.title, "tool": tool(task), "color": task.color,
                    "state": waits ? "wait" : place(line.state),
                    "task": line.finalLine ?? (line.lastStep.isEmpty ? line.title : line.lastStep), "steps": steps,
                ]
                if waits, let approval { item["ask"] = approval.command }
                if task.source == .claudeCode, UUID(uuidString: line.id) != nil { item["open"] = true }
                out.append(item)
            }
        }

        // My agents running right now.
        let store = MyAgentsStore.shared
        for agent in store.agents where store.running.contains(agent.id) {
            out.append(["id": "my-\(agent.id)", "name": agent.name, "tool": String(localized: "hub.tab.myagents", defaultValue: "My agents"),
                        "color": agent.color, "state": "work", "task": agent.instructions, "steps": [["now", "Au travail"]]])
        }

        // Bobby's sub-agents (a research): Bobby at the board, the subs at desks.
        if let run = SubAgents.shared.run, run.finished == nil {
            out.append(["id": "bobby", "name": "Bobby", "tool": "Assistant", "color": "#FF7A6B", "state": "think",
                        "task": run.question, "steps": [["now", "Répartit le travail"]]])
            for sub in run.subs {
                out.append(["id": "sub-\(sub.id)", "name": sub.name, "tool": "Sous-agent de Bobby", "color": sub.color,
                            "state": sub.state == .working ? "work" : (sub.state == .done ? "done" : "error"),
                            "task": sub.task, "steps": [[sub.state == .working ? "now" : "ok", sub.task]],
                            "parent": "bobby", "small": true])
            }
        }
        return out
    }

    private static func place(_ state: BotState) -> String {
        switch state {
        case .working, .searching: return "work"
        case .thinking: return "think"
        case .approval, .question: return "wait"
        case .error, .ratelimit, .dizzy: return "error"
        case .finished: return "done"
        case .idle, .sleeping: return "idle"
        }
    }

    private static func tool(_ task: AgentTask) -> String {
        switch PillCatalog.basePillId(task.id) {
        case "integration_claude": return "Claude Code"
        case "agent_codex": return "Codex"
        case "agent_cursor": return "Cursor"
        default: return task.source == .n8n ? "n8n" : task.name
        }
    }

    /// A button of the page: answer the approval shown at the door, or open the conversation.
    static func handle(_ message: [String: Any]) {
        guard let type = message["type"] as? String else { return }
        if type == "decide", let decision = message["decision"] as? String, let approval = AppState.shared.pendingApproval {
            if decision == "always" { HookServer.shared.sendApprovalDecision("always", for: approval.id) }
            else { HookServer.shared.sendApprovalDecision(decision == "allow" ? "allow" : "deny", for: approval.id) }
        } else if type == "open", let id = message["id"] as? String {
            let session = id.split(separator: "|").last.map(String.init) ?? id
            if let url = URL(string: "claude://resume?session=\(session)") { NSWorkspace.shared.open(url) }
        }
    }
}

/// The office page, refreshed every second with the agents.
private struct WorkspaceWebView: NSViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "bobby")
        let web = WKWebView(frame: .zero, configuration: config)
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = context.coordinator
        if let url = Bundle.main.url(forResource: "workspace", withExtension: "html", subdirectory: "Workspace") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            appendAppLog("nb.log", "[Workspace] loading the office")
        } else {
            appendAppLog("nb.log", "[Workspace] office page missing from the app")
        }
        context.coordinator.web = web
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {}

    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
        coordinator.timer?.invalidate()
        web.configuration.userContentController.removeScriptMessageHandler(forName: "bobby")
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let why = error.localizedDescription
            MainActor.assumeIsolated { appendAppLog("nb.log", "[Workspace] office failed: \(why)") }
        }
        nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let why = error.localizedDescription
            MainActor.assumeIsolated { appendAppLog("nb.log", "[Workspace] office failed to start: \(why)") }
        }
        nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            MainActor.assumeIsolated { appendAppLog("nb.log", "[Workspace] web process ended") }
        }
        weak var web: WKWebView?
        var timer: Timer?

        nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            MainActor.assumeIsolated {
                appendAppLog("nb.log", "[Workspace] office loaded")
                push()
                timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.push() }
                }
            }
        }

        func push() {
            guard let web, let data = try? JSONSerialization.data(withJSONObject: WorkspaceFeed.agents()),
                  let json = String(data: data, encoding: .utf8) else { return }
            web.evaluateJavaScript("window.bobbySet(\(json))")
        }

        nonisolated func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            let body = message.body as? [String: Any] ?? [:]
            nonisolated(unsafe) let payload = body
            MainActor.assumeIsolated {
                WorkspaceFeed.handle(payload)
                push()
            }
        }
    }
}

// MARK: - Home

/// The dashboard: what Bobby did for you, and what is running now.
struct HubDashboardPage: View {
    @ObservedObject var router: HubRouter
    @ObservedObject private var store = FlowStore.shared
    @ObservedObject private var state = AppState.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HubHero(page: .home, title: String(format: String(localized: "hub.home.hello %@", defaultValue: "Hi %@"), ProfileStore.firstName),
                        subtitle: String(localized: "hub.home.line", defaultValue: "What Bobby did for you, and what is running now."))
                tiles
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        heading(String(localized: "hub.home.running", defaultValue: "Running now"), action: String(localized: "hub.home.office", defaultValue: "See the office")) { router.page = .workspace }
                        HubCard { running }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        heading(String(localized: "hub.home.latest", defaultValue: "Latest dictations"), action: String(localized: "hub.home.all", defaultValue: "See all")) { router.page = .dictation }
                        HubCard { latest }
                    }
                }
            }
            .padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 28)
        }
        .scrollIndicators(.never)
    }

    /// The minutes saved: the words at 45 words a minute on a keyboard, minus the time spoken.
    private var savedMinutes: Int {
        let typed = Double(store.totalWords) / 45
        let spoken = Double(store.totalWords) / Double(max(store.wordsPerMinute, 1))
        return max(0, Int(typed - spoken))
    }

    private var tiles: some View {
        let busy = state.tasks.filter { [.working, .thinking, .searching].contains($0.state) }.count + MyAgentsStore.shared.running.count
        let saved = savedMinutes >= 60 ? "\(savedMinutes / 60) h \(String(format: "%02d", savedMinutes % 60))" : "\(savedMinutes) min"
        return HStack(spacing: 12) {
            tile("#FF7A6B", "clock", String(localized: "hub.home.saved", defaultValue: "Time saved"), saved)
            tile("#F7B32B", "mic", String(localized: "hub.total-words"), FlowText.shortCount(store.totalWords))
            tile("#43CFA0", "speedometer", String(localized: "hub.wpm"), "\(store.wordsPerMinute)")
            tile("#A78BFA", "person.3", String(localized: "hub.home.busy", defaultValue: "Agents at work"), "\(busy)")
        }
    }

    private func tile(_ color: String, _ symbol: String, _ label: String, _ value: String) -> some View {
        let c = Color(hex: color)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundColor(c)
                    .frame(width: 26, height: 26).background(RoundedRectangle(cornerRadius: 8).fill(c.opacity(0.2)))
                Text(label).font(.system(size: 12.5, weight: .semibold)).foregroundColor(HubTheme.secondary).lineLimit(1)
            }
            Text(verbatim: value).font(.system(size: 26, weight: .bold)).monospacedDigit()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [c.opacity(0.18), HubTheme.card], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(c.opacity(0.3)))
    }

    private func heading(_ title: String, action: String, _ go: @escaping () -> Void) -> some View {
        HStack {
            Text(title).font(.system(size: 14.5, weight: .semibold))
            Spacer()
            Button(action, action: go).buttonStyle(.plain).font(.system(size: 12.5)).foregroundColor(HubTheme.secondary)
        }
    }

    @ViewBuilder private var running: some View {
        let busy = state.tasks.filter { $0.state != .idle || !$0.sessionLines.isEmpty }
        if busy.isEmpty {
            Text(String(localized: "hub.home.nobody", defaultValue: "Nobody is working right now."))
                .font(.system(size: 13)).foregroundColor(HubTheme.secondary).padding(14)
        } else {
            VStack(spacing: 0) {
                ForEach(busy.prefix(5)) { task in
                    HStack(spacing: 10) {
                        Circle().fill(Color(hex: task.color)).frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(task.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                            Text(task.steps.indices.contains(task.stepIndex) ? task.steps[task.stepIndex] : (task.steps.last ?? ""))
                                .font(.system(size: 12)).foregroundColor(HubTheme.secondary).lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
            }
        }
    }

    @ViewBuilder private var latest: some View {
        if store.history.isEmpty {
            Text(String(localized: "hub.home.nodictation", defaultValue: "Your dictations show here."))
                .font(.system(size: 13)).foregroundColor(HubTheme.secondary).padding(14)
        } else {
            VStack(spacing: 0) {
                ForEach(store.history.prefix(4)) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.text).font(.system(size: 13)).lineLimit(1)
                        Text("\(entry.app ?? "") · \(entry.date.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 11.5)).foregroundColor(HubTheme.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                }
            }
        }
    }
}
#endif
