import SwiftUI
import AppKit
import QuickLookThumbnailing

// MARK: - Bobby's notch: home, dashboard, stats and the plan pop-up
//
// Home lists the agents' sessions (Claude Code, the Claude app, Codex…), the one that needs you
// first; a finished one opens on its last message, the files it wrote and a reply field.
// The dashboard shows the connected agents with their plan gauges, what waits for you and the
// latest files; Stats the time and numbers. Everything comes from the hooks and RecapStore:
// no AI, no token.

/// Height of the approval card when it shows a plan (AppState.pendingApproval sets it).
enum PlanLayout {
    nonisolated(unsafe) static var height: CGFloat?
}

/// Home's height, from its rows (nil: the layout's own height, as when nothing runs).
enum HomeLayout {
    nonisolated(unsafe) static var height: CGFloat?
    static let range: ClosedRange<CGFloat> = 120...340
}

private struct HomeListHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: - Agents

enum AgentFamily: Equatable {
    case claude, codex, other

    init(pill: String) {
        // Home rows of a pill's other sessions read "<pill>|<session>".
        switch PillCatalog.basePillId(String(pill.split(separator: "|").first ?? Substring(pill))) {
        case "integration_claude", "agent_claude-desktop": self = .claude
        case "agent_codex": self = .codex
        default: self = .other
        }
    }

    var name: String {
        switch self {
        case .claude: "Claude"
        case .codex:  "Codex"
        case .other:  String(localized: "home.agent.other", defaultValue: "Agent")
        }
    }

    var hex: String {
        switch self {
        case .claude: "#FF7A6B"
        case .codex:  "#43CFA0"
        case .other:  "#A98BFA"
        }
    }
}

/// A coding agent's session, as opposed to a service pill (GitHub, n8n…).
func isAgentSession(_ task: AgentTask) -> Bool {
    let base = PillCatalog.basePillId(task.id)
    return base == "integration_claude" || base.hasPrefix("agent_")
}

extension BotState {
    /// What the session is doing, in a few words.
    var homeLabel: String {
        switch self {
        case .working:   String(localized: "home.state.working",   defaultValue: "Working")
        case .thinking:  String(localized: "home.state.thinking",  defaultValue: "Thinking")
        case .searching: String(localized: "home.state.searching", defaultValue: "Searching")
        case .approval:  String(localized: "home.state.approval",  defaultValue: "Waiting for your OK")
        case .question:  String(localized: "home.state.question",  defaultValue: "Has a question")
        case .error:     String(localized: "home.state.error",     defaultValue: "Error")
        case .finished:  String(localized: "home.state.finished",  defaultValue: "Done")
        case .ratelimit: String(localized: "home.state.ratelimit", defaultValue: "Limit reached")
        case .sleeping:  String(localized: "home.state.sleeping",  defaultValue: "Asleep")
        default:         String(localized: "home.state.idle",      defaultValue: "Paused")
        }
    }

    var needsYou: Bool { self == .approval || self == .question || self == .error }

    var homeHex: String {
        switch self {
        case .approval, .question: "#FFC53D"
        case .error, .ratelimit:   "#FF6B6B"
        case .finished:            "#6EE0B8"
        default:                   "#A9A6B2"
        }
    }
}

/// Sessions in the order home shows them: the ones that need you, then working, then the rest.
@MainActor func homeSessions(_ state: AppState) -> [AgentTask] {
    let rank: (AgentTask) -> Int = { t in
        t.state.needsYou ? 0 : (t.state == .working || t.state == .thinking || t.state == .searching) ? 1 : 2
    }
    // A pill with several sessions behind it: one row each (the shown one keeps the pill's id).
    let rows: [AgentTask] = state.tasks.filter(isAgentSession).flatMap { task -> [AgentTask] in
        guard task.sessionLines.count > 1 else { return [task] }
        return task.sessionLines.map { line in
            if line.isShown { return task }
            var t = task
            t.id = task.id + "|" + line.id
            t.name = line.title.isEmpty ? task.name : line.title
            t.state = line.state
            t.steps = Array(repeating: line.lastStep, count: max(1, line.stepCount))
            t.finalLine = line.finalLine
            t.sessionKey = line.id
            t.createdFiles = line.createdFiles
            t.sessionLines = []
            return t
        }
    }
    // Only what runs or waits for you: paused and asleep sessions leave Home.
    return rows.filter { ![.idle, .sleeping, .dizzy].contains($0.state) }.enumerated()
        .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
        .map(\.element)
}

// MARK: - Small parts

struct AgentTag: View {
    let family: AgentFamily
    var body: some View {
        Text(verbatim: family.name)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(Color(hex: family.hex))
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Color(hex: family.hex).opacity(0.16))
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

struct HomePanel<Content: View>: View {
    var title: String? = nil
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(verbatim: title.uppercased())
                    .font(.system(size: 10.5, weight: .bold)).tracking(0.6)
                    .foregroundColor(Color(hex: "#77737F"))
            }
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "#161618"))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: "#26262A"), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Files the agents made

/// A file an agent wrote, with its Quick Look thumbnail; a click opens it (HTML in Chrome).
struct RenduChip: View {
    let path: String
    var large = false
    @State private var thumb: NSImage?

    private var url: URL { URL(fileURLWithPath: path) }

    var body: some View {
        Button(action: { Self.open(url) }) {
            if large {
                VStack(alignment: .leading, spacing: 0) {
                    preview.frame(height: 58).frame(maxWidth: .infinity).clipped()
                    Text(verbatim: url.lastPathComponent)
                        .font(.system(size: 11)).foregroundColor(Color(hex: "#C9C7CF"))
                        .lineLimit(1).truncationMode(.middle)
                        .padding(.horizontal, 7).padding(.vertical, 5)
                }
                .background(Color(hex: "#222226"))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                HStack(spacing: 7) {
                    preview.frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: url.lastPathComponent)
                            .font(.system(size: 11.5)).foregroundColor(Color(hex: "#F3F2F5"))
                            .lineLimit(1).truncationMode(.middle)
                        Text(verbatim: Self.actionLabel(url))
                            .font(.system(size: 10)).foregroundColor(Color(hex: "#77737F"))
                    }
                }
                .padding(.leading, 4).padding(.trailing, 9).padding(.vertical, 4)
                .frame(maxWidth: 190, alignment: .leading)
                .background(Color(hex: "#2B2B30"))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .buttonStyle(.plain)
        .help(path)
        .task(id: path) { thumb = await Self.thumbnail(url) }
    }

    @ViewBuilder private var preview: some View {
        if let thumb {
            Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color(hex: "#E8E6F0")
                Text(verbatim: url.pathExtension.uppercased())
                    .font(.system(size: 9, weight: .bold)).foregroundColor(Color(hex: "#23202B"))
            }
        }
    }

    static func actionLabel(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "html", "htm": String(localized: "rendu.open-chrome", defaultValue: "Open in Chrome")
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "pdf": String(localized: "rendu.preview", defaultValue: "Preview")
        default: String(localized: "rendu.open", defaultValue: "Open")
        }
    }

    static func open(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { NSSound.beep(); return }
        let html = ["html", "htm"].contains(url.pathExtension.lowercased())
        if html, let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
            NSWorkspace.shared.open([url], withApplicationAt: chrome, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    static func thumbnail(_ url: URL) async -> NSImage? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 160, height: 120),
                                                   scale: 2, representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        return rep.nsImage
    }
}

/// A session's files as full paths (Codex can report paths relative to its folder).
func renduPaths(_ task: AgentTask) -> [String] {
    task.createdFiles.map { p in
        p.hasPrefix("/") || p.hasPrefix("~") ? (p as NSString).expandingTildeInPath
            : ((task.sessionCwd ?? "") as NSString).appendingPathComponent(p)
    }
}

// MARK: - Home

struct HomeView: View {
    @ObservedObject var state: AppState
    @State private var openId: String?

    /// Home replaces the old overview unless a service pill (GitHub, n8n…) is focused.
    static func handles(_ state: AppState) -> Bool {
        guard let focus = state.focusTask else { return true }
        return isAgentSession(focus)
    }

    var body: some View {
        let sessions = homeSessions(state)
        Group {
            if sessions.isEmpty {
                emptyState
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(sessions) { task in
                            HomeRow(state: state, task: task, isOpen: isOpen(task, in: sessions),
                                    toggle: { openId = openId == task.id ? "" : task.id })
                        }
                    }
                    .padding(6)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: HomeListHeight.self, value: g.size.height)
                    })
                }
                .background(Color(hex: "#161618"))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: "#26262A"), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
        .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 12)
        // Dynamic Island: as tall as its rows (tab bar 42 + list + padding), the layout's own when empty.
        .onPreferenceChange(HomeListHeight.self) { list in
            let h: CGFloat? = sessions.isEmpty || list <= 0 ? nil
                : min(HomeLayout.range.upperBound, max(HomeLayout.range.lowerBound, 42 + list + 16))
            guard (HomeLayout.height ?? 0) != (h ?? 0), abs((HomeLayout.height ?? 0) - (h ?? 0)) > 2 || h == nil else { return }
            HomeLayout.height = h
            NotificationCenter.default.post(name: .islandResize, object: nil)
        }
        .onDisappear {
            // Another view takes the overview (a service pill): it keeps its own height.
            if HomeLayout.height != nil { HomeLayout.height = nil }
        }
        .onChange(of: sessions.isEmpty) { _, empty in
            guard empty, HomeLayout.height != nil else { return }
            HomeLayout.height = nil
            NotificationCenter.default.post(name: .islandResize, object: nil)
        }
    }

    /// The row the user opened, else the first one that needs you or just finished with something to show.
    private func isOpen(_ task: AgentTask, in sessions: [AgentTask]) -> Bool {
        if let openId { return openId == task.id }
        let auto = sessions.first { $0.state.needsYou || ($0.state == .finished && ($0.finalLine != nil || !$0.createdFiles.isEmpty)) }
        return auto?.id == task.id
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            MiniBotCanvasView(task: AgentTask(id: "home-empty", name: "Bobby", color: "#FF7A6B",
                                              state: .sleeping, steps: [], source: .claudeCode))
                .frame(width: 64, height: 54)
            Text(String(localized: "home.empty.title", defaultValue: "Nothing running"))
                .font(.system(size: 15, weight: .bold)).foregroundColor(Color(hex: "#F3F2F5"))
            Text(String(localized: "home.empty.body", defaultValue: "Your sessions will show here as soon as they start."))
                .font(.system(size: 12.5)).foregroundColor(Color(hex: "#A9A6B2"))
            HStack(spacing: 8) {
                SecondaryButton(String(localized: "home.empty.chat", defaultValue: "Chat with Bobby")) { go(.prompt) }
                PrimaryButton(String(localized: "home.empty.new", defaultValue: "New session")) { go(.launch) }
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#161618"))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: "#26262A"), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func go(_ view: IslandView) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = view }
    }
}

struct HomeRow: View {
    @ObservedObject var state: AppState
    let task: AgentTask
    let isOpen: Bool
    let toggle: () -> Void
    @State private var reply = ""
    @State private var replied = false

    private var family: AgentFamily { AgentFamily(pill: task.id) }
    private var approval: ApprovalInfo? {
        guard let a = state.pendingApproval, a.tool != "ExitPlanMode",
              PillCatalog.basePillId(a.pillId) == PillCatalog.basePillId(task.id) else { return nil }
        return a
    }

    @ObservedObject private var plans = SessionPlans.shared
    /// The steps the agent gave itself (its plan or task list), when it has one.
    private var plan: [PlanStep]? { plans.plan(for: task.sessionKey) }
    private var planStep: String? {
        guard let plan else { return nil }
        return (plan.first { $0.status == .current } ?? plan.first { $0.status == .pending })?.text
    }

    private var status: String {
        if approval == nil, task.state != .finished, let step = planStep {
            return task.state.needsYou ? task.state.homeLabel + " · " + step : step
        }
        var s = task.state.homeLabel
        if task.state == .finished, !task.createdFiles.isEmpty {
            s += " · " + String(format: String(localized: "home.files %lld", defaultValue: "%lld files created"), task.createdFiles.count)
        } else if let a = approval {
            s += " · " + a.command
        } else if let step = task.steps.last, !step.isEmpty, task.state != .finished {
            s += " · " + SessionStepText.readable(step)
        }
        return s
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    MiniBotCanvasView(task: task).frame(width: 30, height: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(verbatim: task.name).font(.system(size: 13, weight: .semibold))
                                .foregroundColor(Color(hex: "#F3F2F5")).lineLimit(1)
                            AgentTag(family: family)
                        }
                        Text(verbatim: status)
                            .font(.system(size: 12, weight: task.state.needsYou || planStep != nil ? .semibold : .regular))
                            .foregroundColor(Color(hex: planStep != nil && !task.state.needsYou ? "#F3F2F5" : task.state.homeHex))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let plan {
                        PlanProgress(plan: plan, color: family.hex)
                    } else if !task.steps.isEmpty {
                        Text(String(format: String(localized: "home.steps %lld", defaultValue: "%lld steps"), task.steps.count))
                            .font(.system(size: 11)).foregroundColor(Color(hex: "#77737F"))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen { detail.padding(.leading, 40) }
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .background(isOpen ? Color(hex: "#202024") : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var detail: some View {
        if let a = approval {
            HStack(spacing: 8) {
                Text(verbatim: a.command).font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(Color(hex: "#F3F2F5")).lineLimit(1)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Color(hex: "#2B2B30")).clipShape(RoundedRectangle(cornerRadius: 6))
                Spacer()
                SecondaryButton(String(localized: "home.deny", defaultValue: "Deny")) {
                    HookServer.shared.sendApprovalDecision("deny", for: a.id)
                }
                PrimaryButton(String(localized: "home.allow", defaultValue: "Allow")) {
                    HookServer.shared.sendApprovalDecision("allow", for: a.id)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 7) {
                if let plan { PlanList(plan: plan) }
                if let line = task.finalLine, !line.isEmpty {
                    Text(verbatim: "« \(line) »").font(.system(size: 12)).foregroundColor(Color(hex: "#A9A6B2"))
                        .lineLimit(2)
                }
                let files = renduPaths(task)
                if !files.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) { ForEach(files, id: \.self) { RenduChip(path: $0) } }
                    }
                }
                #if !APPSTORE
                if let id = backgroundId {
                    // No window: open it in the Claude app (it takes the session over), or end it.
                    HStack(spacing: 8) {
                        SecondaryButton(String(localized: "background.open", defaultValue: "Open in Claude")) {
                            BackgroundClaude.shared.openInClaudeApp(id)
                        }
                        SecondaryButton(String(localized: "background.close", defaultValue: "Close")) {
                            BackgroundClaude.shared.close(id)
                        }
                    }
                }
                #endif
                replyField
            }
        }
    }

    /// v1: the words go to the clipboard and the session's app comes forward, ready for ⌘V.
    private var replyField: some View {
        HStack(spacing: 8) {
            TextField(String(format: String(localized: "home.reply %@", defaultValue: "Reply to %@…"), task.name), text: $reply)
                .textFieldStyle(.plain).font(.system(size: 12)).foregroundColor(Color(hex: "#F3F2F5"))
                .onSubmit(send)
            if replied {
                Text(String(localized: "home.reply.copied", defaultValue: "Copied: paste it with ⌘V"))
                    .font(.system(size: 10.5)).foregroundColor(Color(hex: "#6EE0B8"))
            }
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold)).foregroundColor(.black)
                    .frame(width: 22, height: 22).background(Color.white).clipShape(Circle())
            }
            .buttonStyle(.plain).disabled(reply.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 4)
        .background(Color(hex: "#26262A")).clipShape(RoundedRectangle(cornerRadius: 11))
    }

    /// A session Bobby runs with no window (BackgroundClaude): its id, to reply to it directly.
    private var backgroundId: String? {
        #if !APPSTORE
        if let key = task.sessionKey, BackgroundClaude.shared.isBackground(key) { return key }
        #endif
        return nil
    }

    private func send() {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        #if !APPSTORE
        if let id = backgroundId, BackgroundClaude.shared.send(text, to: id) {
            reply = ""
            return
        }
        #endif
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        if !ClaudeHost.activate(task.hostApp ?? task.sessionBundleId), let id = task.sessionBundleId,
           let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
        reply = ""
        replied = true
    }
}

/// The step text the hooks store, made readable (a diff step becomes "file +a −r").
enum SessionStepText {
    static func readable(_ step: String) -> String {
        guard let diff = step.parseDiffStep() else { return step }
        return "\(diff.filename) +\(diff.added) −\(diff.removed)"
    }
}

// MARK: - Dashboard

struct AgentCard: View {
    let family: AgentFamily
    let sessions: Int
    let usage: PlanUsage?
    let connected: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            MiniBotCanvasView(task: AgentTask(id: "dash-\(family.name)", name: family.name, color: family.hex,
                                              state: connected ? .idle : .sleeping, steps: [], source: .claudeCode))
                .frame(width: 28, height: 24).opacity(connected ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(verbatim: family.name).font(.system(size: 13, weight: .bold)).foregroundColor(Color(hex: "#F3F2F5"))
                    Text(verbatim: "· " + (connected
                        ? String(format: String(localized: "dash.sessions %lld", defaultValue: "%lld sessions"), sessions)
                        : String(localized: "dash.not-connected", defaultValue: "not connected")))
                        .font(.system(size: 12)).foregroundColor(Color(hex: "#77737F"))
                }
                if let usage, connected {
                    HStack(spacing: 10) {
                        gauge(String(localized: "dash.5h", defaultValue: "5 h"), usage.fiveHour)
                        gauge(String(localized: "dash.week", defaultValue: "Week"), usage.sevenDay)
                    }
                    if let five = usage.fiveHour {
                        Text(verbatim: Self.resetText(five.resetsAt, week: usage.sevenDay?.resetsAt))
                            .font(.system(size: 10.5)).foregroundColor(Color(hex: "#77737F")).lineLimit(1)
                    }
                } else if connected {
                    Text(String(localized: "dash.no-gauge", defaultValue: "Gauge not available yet"))
                        .font(.system(size: 11)).foregroundColor(Color(hex: "#77737F"))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "#161618"))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: "#26262A"), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func gauge(_ label: String, _ w: PlanWindow?) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: label).font(.system(size: 10.5)).foregroundColor(Color(hex: "#A9A6B2"))
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: "#2B2B30"))
                Capsule().fill(Color(hex: family.hex)).frame(width: 44 * CGFloat((w?.usedPct ?? 0) / 100))
            }
            .frame(width: 44, height: 5)
            Text(verbatim: w.map { "\(Int($0.usedPct.rounded())) %" } ?? "–")
                .font(.system(size: 10.5)).foregroundColor(Color(hex: "#A9A6B2")).monospacedDigit()
        }
    }

    static func resetText(_ five: Date, week: Date?) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        var s = String(format: String(localized: "dash.reset %@", defaultValue: "Recharges %@"), f.localizedString(for: five, relativeTo: Date()))
        if let week {
            let d = DateFormatter()
            d.setLocalizedDateFormatFromTemplate("EEE H")
            s += " · " + String(format: String(localized: "dash.week-reset %@", defaultValue: "week %@"), d.string(from: week))
        }
        return s
    }
}

struct DashboardView: View {
    @ObservedObject var state: AppState

    var body: some View {
        let sessions = homeSessions(state)
        let waiting = sessions.filter { $0.state.needsYou }
        let files = state.tasks.filter(isAgentSession).flatMap(renduPaths)
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                AgentCard(family: .claude, sessions: sessions.filter { AgentFamily(pill: $0.id) == .claude }.count,
                          usage: state.claudePlanUsage, connected: true)
                AgentCard(family: .codex, sessions: sessions.filter { AgentFamily(pill: $0.id) == .codex }.count,
                          usage: state.codexPlanUsage?.planUsage,
                          connected: state.codexPlanUsage != nil || sessions.contains { AgentFamily(pill: $0.id) == .codex })
            }
            HomePanel(title: String(format: String(localized: "dash.todo %lld", defaultValue: "To do · %lld"), waiting.count)) {
                if waiting.isEmpty {
                    Text(String(localized: "dash.todo.none", defaultValue: "Nothing waits for you."))
                        .font(.system(size: 12)).foregroundColor(Color(hex: "#A9A6B2"))
                } else {
                    ForEach(waiting.prefix(2)) { task in
                        HStack(spacing: 10) {
                            MiniBotCanvasView(task: task).frame(width: 28, height: 24)
                            Text(verbatim: task.name).font(.system(size: 13, weight: .semibold)).foregroundColor(Color(hex: "#F3F2F5"))
                            AgentTag(family: AgentFamily(pill: task.id))
                            Text(verbatim: task.state.homeLabel).font(.system(size: 12, weight: .semibold))
                                .foregroundColor(Color(hex: task.state.homeHex)).lineLimit(1)
                            Spacer()
                            PrimaryButton(String(localized: "dash.see", defaultValue: "See")) {
                                state.focusId = task.id
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { state.view = .overview }
                            }
                        }
                    }
                }
            }
            HomePanel(title: String(localized: "dash.files", defaultValue: "Latest files")) {
                if files.isEmpty {
                    Text(String(localized: "dash.files.none", defaultValue: "The files your agents create will show here."))
                        .font(.system(size: 12)).foregroundColor(Color(hex: "#A9A6B2"))
                } else {
                    HStack(spacing: 8) {
                        ForEach(Array(files.suffix(4).reversed()), id: \.self) { RenduChip(path: $0, large: true).frame(maxWidth: .infinity) }
                        ForEach(0..<max(0, 4 - min(files.count, 4)), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 12)
        .onAppear { state.refreshCodexPlanUsage() }
    }
}

// MARK: - Stats

struct StatsView: View {
    @ObservedObject var state: AppState

    private struct Day: Identifiable { let id: Int; let label: String; let claude: Int; let codex: Int }

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let recap = RecapStore.shared
        let todayTurns = recap.turns(since: today)
        let claudeT = todayTurns.filter { AgentFamily(pill: $0.pillId) == .claude }
        let codexT = todayTurns.filter { AgentFamily(pill: $0.pillId) == .codex }
        let decisions = recap.decisions(since: today)
        let allowed = decisions.filter { $0.decision == "allow" || $0.decision == "always" }.count
        let denied = decisions.filter { $0.decision == "deny" }.count
        let weekStart = cal.date(byAdding: .day, value: -6, to: today) ?? today
        let week = recap.turns(since: weekStart)
        let days: [Day] = (0..<7).map { i in
            let start = cal.date(byAdding: .day, value: i - 6, to: today) ?? today
            let t = week.filter { cal.isDate($0.start, inSameDayAs: start) }
            let d = DateFormatter(); d.setLocalizedDateFormatFromTemplate("EEEEE")
            return Day(id: i, label: d.string(from: start),
                       claude: recap.minutes(t.filter { AgentFamily(pill: $0.pillId) == .claude }),
                       codex: recap.minutes(t.filter { AgentFamily(pill: $0.pillId) == .codex }))
        }
        let projects = Dictionary(grouping: week, by: \.project)
            .map { (name: $0.key, claude: recap.minutes($0.value.filter { AgentFamily(pill: $0.pillId) == .claude }),
                    codex: recap.minutes($0.value.filter { AgentFamily(pill: $0.pillId) == .codex })) }
            .filter { !$0.name.isEmpty }
            .sorted { $0.claude + $0.codex > $1.claude + $1.codex }
            .prefix(3)

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                kpi(Self.duration(recap.minutes(todayTurns)), String(localized: "stats.time", defaultValue: "agents at work"),
                    "Claude \(Self.duration(recap.minutes(claudeT))) · Codex \(Self.duration(recap.minutes(codexT)))")
                kpi("\(Set(todayTurns.map(\.project)).count)", String(localized: "stats.projects", defaultValue: "projects"),
                    String(format: String(localized: "stats.turns %lld", defaultValue: "%lld turns"), todayTurns.count))
                kpi("\(todayTurns.reduce(0) { $0 + $1.filesChanged })", String(localized: "stats.files", defaultValue: "files changed"),
                    "+\(todayTurns.reduce(0) { $0 + $1.linesAdded }) / −\(todayTurns.reduce(0) { $0 + $1.linesRemoved })")
                kpi("\(allowed + denied)", String(localized: "stats.approvals", defaultValue: "approvals"),
                    String(format: String(localized: "stats.yes-no %lld %lld", defaultValue: "%lld yes · %lld no"), allowed, denied))
            }
            HStack(alignment: .top, spacing: 8) {
                HomePanel(title: String(localized: "stats.week", defaultValue: "Last 7 days")) {
                    let maxM = max(1, days.map { $0.claude + $0.codex }.max() ?? 1)
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(days) { d in
                            VStack(spacing: 3) {
                                VStack(spacing: 0) {
                                    Rectangle().fill(Color(hex: AgentFamily.codex.hex)).frame(height: 76 * CGFloat(d.codex) / CGFloat(maxM))
                                    Rectangle().fill(Color(hex: AgentFamily.claude.hex)).frame(height: 76 * CGFloat(d.claude) / CGFloat(maxM))
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .frame(maxWidth: .infinity, minHeight: 76, alignment: .bottom)
                                Text(verbatim: d.label).font(.system(size: 9.5)).foregroundColor(Color(hex: "#77737F"))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                HomePanel(title: String(localized: "stats.top", defaultValue: "Projects")) {
                    if projects.isEmpty {
                        Text(String(localized: "stats.none", defaultValue: "No session this week yet."))
                            .font(.system(size: 12)).foregroundColor(Color(hex: "#A9A6B2"))
                    }
                    ForEach(Array(projects), id: \.name) { p in
                        let total = max(1, projects.first.map { $0.claude + $0.codex } ?? 1)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(verbatim: p.name).font(.system(size: 12)).foregroundColor(Color(hex: "#F3F2F5")).lineLimit(1)
                                Spacer()
                                Text(verbatim: Self.duration(p.claude + p.codex)).font(.system(size: 11)).foregroundColor(Color(hex: "#77737F"))
                            }
                            GeometryReader { g in
                                HStack(spacing: 0) {
                                    Rectangle().fill(Color(hex: AgentFamily.claude.hex)).frame(width: g.size.width * CGFloat(p.claude) / CGFloat(total))
                                    Rectangle().fill(Color(hex: AgentFamily.codex.hex)).frame(width: g.size.width * CGFloat(p.codex) / CGFloat(total))
                                    Spacer(minLength: 0)
                                }
                                .background(Color(hex: "#2B2B30"))
                            }
                            .frame(height: 5).clipShape(Capsule())
                        }
                    }
                }
                .frame(width: 230)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 12)
    }

    private func kpi(_ value: String, _ label: String, _ split: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: value).font(.system(size: 19, weight: .bold)).foregroundColor(Color(hex: "#F3F2F5"))
            Text(verbatim: label).font(.system(size: 11)).foregroundColor(Color(hex: "#A9A6B2"))
            Text(verbatim: split).font(.system(size: 10.5)).foregroundColor(Color(hex: "#77737F")).lineLimit(2)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "#161618"))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(hex: "#26262A"), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    static func duration(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60) h \(String(format: "%02d", minutes % 60))" : "\(minutes) min"
    }
}

// MARK: - Plan pop-up

/// Claude has a plan ready: its title and steps, read from the plan itself, and the choices.
struct PlanPopupView: View {
    @ObservedObject var state: AppState
    @State private var feedback = ""
    @State private var showAll = false

    var body: some View {
        let approval = state.pendingApproval
        let plan = approval?.plan ?? ""
        let summary = PlanSummary(plan)
        let shownId = approval?.id
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(verbatim: approval?.projectName.isEmpty == false ? approval!.projectName : "Claude")
                    .font(.system(size: 13, weight: .semibold)).foregroundColor(Color(hex: "#F3F2F5"))
                AgentTag(family: .claude)
                Text(String(localized: "plan.ready", defaultValue: "Has a plan ready"))
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(Color(hex: "#FFC53D"))
            }
            ScrollView(.vertical, showsIndicators: showAll) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: summary.title).font(.system(size: 13, weight: .bold)).foregroundColor(Color(hex: "#F3F2F5"))
                    if showAll || summary.steps.isEmpty {
                        Text(verbatim: plan).font(.system(size: 11.5)).foregroundColor(Color(hex: "#A9A6B2"))
                            .textSelection(.enabled)
                    } else {
                        ForEach(Array(summary.steps.enumerated()), id: \.offset) { i, step in
                            Text(verbatim: "\(i + 1). \(step)").font(.system(size: 12)).foregroundColor(Color(hex: "#A9A6B2"))
                                .lineLimit(1)
                        }
                        Button(String(format: String(localized: "plan.all %lld", defaultValue: "See the whole plan (%lld lines)"), summary.lineCount)) {
                            showAll = true
                        }
                        .buttonStyle(.plain).font(.system(size: 11.5)).foregroundColor(Color(hex: "#FF7A6B"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(9)
            .background(Color(hex: "#202024")).clipShape(RoundedRectangle(cornerRadius: 11))
            HStack(spacing: 8) {
                TextField(String(localized: "plan.change", defaultValue: "Change the plan: say what's wrong…"), text: $feedback)
                    .textFieldStyle(.plain).font(.system(size: 12)).foregroundColor(Color(hex: "#F3F2F5"))
                    .onSubmit { sendFeedback(shownId) }
                Button(action: { sendFeedback(shownId) }) {
                    Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold)).foregroundColor(.black)
                        .frame(width: 22, height: 22).background(Color.white).clipShape(Circle())
                }
                .buttonStyle(.plain).disabled(feedback.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 4)
            .background(Color(hex: "#26262A")).clipShape(RoundedRectangle(cornerRadius: 11))
            HStack(spacing: 8) {
                Spacer()
                SecondaryButton(String(localized: "plan.manual", defaultValue: "Approve, ask me each action")) {
                    HookServer.shared.sendApprovalDecision("plan_default", for: shownId)
                }
                PrimaryButton(String(localized: "plan.auto", defaultValue: "Approve in auto mode")) {
                    HookServer.shared.sendApprovalDecision("plan_auto", for: shownId)
                }
            }
        }
        .padding(.leading, 110).padding(.trailing, 16).padding(.top, 2).padding(.bottom, 12)
    }

    private func sendFeedback(_ id: UUID?) {
        let text = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        HookServer.shared.sendPlanFeedback(text, for: id)
        feedback = ""
    }
}

/// A plan's title and steps, read from its Markdown: list items first, else its headings.
struct PlanSummary {
    let title: String
    let steps: [String]
    let lineCount: Int

    init(_ plan: String) {
        let lines = plan.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        lineCount = lines.count
        title = HookServer.planTitle(plan)
        func clean(_ s: String) -> String {
            s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        }
        let items = lines.compactMap { line -> String? in
            if line.hasPrefix("- ") || line.hasPrefix("* ") { return clean(String(line.dropFirst(2))) }
            if let dot = line.firstIndex(of: "."), line[..<dot].allSatisfy(\.isNumber), !line[..<dot].isEmpty {
                return clean(String(line[line.index(after: dot)...]).trimmingCharacters(in: .whitespaces))
            }
            return nil
        }
        let headings = lines.dropFirst().filter { $0.hasPrefix("#") }.map { clean(String($0.drop { $0 == "#" || $0 == " " })) }
        steps = Array((items.isEmpty ? headings : items).prefix(5))
    }
}

// MARK: - A session's plan

/// "4/6" with a small bar.
struct PlanProgress: View {
    let plan: [PlanStep]
    let color: String
    var body: some View {
        let done = plan.filter { $0.status == .done }.count
        HStack(spacing: 7) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: "#2B2B30"))
                    Capsule().fill(Color(hex: color)).frame(width: g.size.width * CGFloat(done) / CGFloat(max(1, plan.count)))
                }
            }
            .frame(width: 60, height: 5)
            Text(verbatim: "\(done)/\(plan.count)")
                .font(.system(size: 11).monospacedDigit()).foregroundColor(Color(hex: "#8E8B97"))
        }
    }
}

/// ✓ done, ● now, ○ to come.
struct PlanList: View {
    let plan: [PlanStep]
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(plan.enumerated()), id: \.offset) { _, step in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(verbatim: step.status == .done ? "✓" : step.status == .current ? "●" : "○")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: step.status == .done ? "#43CFA0" : step.status == .current ? "#FF7A6B" : "#77737F"))
                        .frame(width: 12)
                    Text(verbatim: step.text)
                        .font(.system(size: 12, weight: step.status == .current ? .semibold : .regular))
                        .foregroundColor(Color(hex: step.status == .current ? "#F3F2F5" : step.status == .done ? "#8E8B97" : "#B4B1BC"))
                        .lineLimit(2)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: "#1C1C1F")).clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
