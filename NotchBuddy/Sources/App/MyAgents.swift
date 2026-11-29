#if !APPSTORE
import AppKit
import SwiftUI

// MARK: - My agents (phase G, design-src/settings/mes-agents.html)
//
// Agents the user makes in Settings → Agents: a name, a cloud colour, instructions, an engine
// (Claude through the user's plan with their connectors, Codex through ChatGPT, or the local Qwen),
// the connectors it may use, a folder, and an optional schedule. Launched with a click, by voice
// ("demande à Mails de…") or on time. Like the fn agent, it can't send, delete or publish.

struct MyAgent: Codable, Identifiable, Equatable {
    enum Engine: String, Codable, CaseIterable { case claude, codex, local }
    enum Repeat: String, Codable, CaseIterable { case never, daily, weekdays, hours }

    var id = UUID().uuidString
    var name: String
    var color: String
    var instructions: String
    var engine: Engine = .claude
    /// Connector families it may use: "Gmail", "Google_Drive", "Google_Docs", "Google_Sheets",
    /// "Google_Calendar", "Shopify", "Web".
    var connectors: Set<String> = ["Web"]
    var folder: String
    var repeatMode: Repeat = .never
    var hour = 8, minute = 0
    var everyHours = 4
    var lastRun: Date?

    static let colors = ["#FF7A6B", "#5AB8FF", "#43CFA0", "#FFC53D", "#A98BFA"]
    static let connectorFamilies: [(id: String, label: String)] = [
        ("Gmail", "Gmail"), ("Google_Drive", "Drive"), ("Google_Docs", "Docs"), ("Google_Sheets", "Sheets"),
        ("Google_Calendar", "Agenda"), ("Shopify", "Shopify"), ("Web", "Web"),
    ]

    static func defaultFolder(for name: String) -> String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/Bobby/\(name.isEmpty ? "Agent" : name)", isDirectory: true).path
    }

    /// The pill that shows it at work in the notch.
    var pillId: String { "myagent_\(id)" }

    /// When it should next run after `after`, nil when it has no schedule.
    func nextRun(after: Date, calendar: Calendar = .current) -> Date? {
        switch repeatMode {
        case .never:
            return nil
        case .hours:
            return after.addingTimeInterval(TimeInterval(max(1, everyHours) * 3600))
        case .daily, .weekdays:
            var day = calendar.startOfDay(for: after)
            for _ in 0..<8 {
                if let at = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day), at > after,
                   repeatMode == .daily || !calendar.isDateInWeekend(at) {
                    return at
                }
                day = calendar.date(byAdding: .day, value: 1, to: day)!
            }
            return nil
        }
    }
}

struct AgentReport: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var agentId: String
    var task: String
    var text: String
    var files: [String] = []
    var date = Date()
    var failed = false
}

@MainActor
final class MyAgentsStore: ObservableObject {
    static let shared = MyAgentsStore()

    @Published var agents: [MyAgent] = [] { didSet { if agents != oldValue { save() } } }
    @Published private(set) var reports: [AgentReport] = []
    /// Agents at work now (their ids).
    @Published private(set) var running: Set<String> = []
    /// The last report not yet opened: a click on the resting notch shows it.
    @Published var unreadReport: AgentReport?

    private var timer: Timer?

    private static var file: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("NotchBuddy/agents.json")
    }
    private struct Saved: Codable { var agents: [MyAgent]; var reports: [AgentReport] }

    private init() {
        if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            agents = saved.agents
            reports = saved.reports
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Saved(agents: agents, reports: reports)) {
            try? data.write(to: Self.file, options: .atomic)
        }
    }

    func reports(for agent: MyAgent) -> [AgentReport] { reports.filter { $0.agentId == agent.id } }

    /// An agent named in the words: "Mails", "mails", "l'agent Mails".
    func agent(named name: String) -> MyAgent? {
        let n = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return agents.first { $0.name.lowercased().folding(options: .diacriticInsensitive, locale: nil) == n }
    }

    // MARK: Schedule

    /// Checks once a minute; a run missed while the Mac slept goes at the next check.
    func startScheduler() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { MyAgentsStore.shared.runDue() }
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
        runDue()
    }

    private func runDue(now: Date = Date()) {
        for agent in agents where !running.contains(agent.id) {
            // Never run yet: the schedule counts from when it was saved (no run at launch).
            guard let last = agent.lastRun ?? scheduleStart[agent.id],
                  let due = agent.nextRun(after: last), due <= now else {
                if agent.lastRun == nil, scheduleStart[agent.id] == nil { scheduleStart[agent.id] = now }
                continue
            }
            appendAppLog("nb.log", "[Agents] \(agent.name) runs on schedule")
            run(agent, task: nil)
        }
    }
    /// For agents never run: when the scheduler first saw them.
    private var scheduleStart: [String: Date] = [:]

    /// The schedule changed in the editor: count from now.
    func scheduleChanged(_ agent: MyAgent) { scheduleStart[agent.id] = Date() }

    // MARK: Run

    /// Runs the agent on `task` (nil: its instructions alone, as on schedule).
    func run(_ agent: MyAgent, task: String?) {
        guard !running.contains(agent.id) else { return }
        running.insert(agent.id)
        if let i = agents.firstIndex(where: { $0.id == agent.id }) { agents[i].lastRun = Date() }
        let state = AppState.shared
        state.removeTask(id: agent.pillId)
        state.addTask(AgentTask(id: agent.pillId, name: agent.name, color: agent.color, state: .working,
                                steps: [task ?? agent.instructions], source: .agent))
        let started = Date()
        let asked = task ?? String(localized: "agents.scheduled", defaultValue: "Scheduled run")
        appendAppLog("nb.log", "[Agents] \(agent.name) started (\(agent.engine.rawValue))")
        Task {
            let (text, failed) = await Self.execute(agent, task: task)
            let files = Assistant.folderFiles(since: started, in: URL(fileURLWithPath: agent.folder))
            let report = AgentReport(agentId: agent.id, task: asked, text: text, files: files, failed: failed)
            self.reports = Array(([report] + self.reports).prefix(200))
            self.save()
            self.running.remove(agent.id)
            appendAppLog("nb.log", "[Agents] \(agent.name) \(failed ? "failed" : "done") in \(Int(Date().timeIntervalSince(started))) s")
            state.updateTask(id: agent.pillId, state: failed ? .error : .finished)
            self.unreadReport = report
            NotificationCenter.default.post(name: .islandNotify, object: failed
                ? String(localized: "agents.failed \(agent.name)")
                : String(localized: "agents.done \(agent.name)"))
            SoundEngine.shared.play(failed ? "error" : "finish")
            try? await Task.sleep(for: .seconds(30))
            state.removeTask(id: agent.pillId)
        }
    }

    /// Opens the report in the notch (the fn assistant's card: bold answer, then bullets).
    func open(_ report: AgentReport) {
        let name = agents.first { $0.id == report.agentId }?.name ?? ""
        Assistant.shared.show(question: "\(name) · \(report.task)", answer: report.text, files: report.files)
        if unreadReport?.id == report.id { unreadReport = nil }
        NotificationCenter.default.post(name: .hookExpand, object: IslandView.assistant)
    }

    private static func rules(_ agent: MyAgent) -> String {
        """
        Tu es « \(agent.name) », un agent de Bobby (l'assistant du Mac de l'utilisateur). Tes consignes : \(agent.instructions)

        Rends un rapport lu dans une petite fenêtre, en Markdown : une phrase en gras qui dit l'essentiel, sans étiquette \
        devant, puis au besoin 3 à 6 puces « - **Mot-clé :** une phrase ». 150 mots au plus, pas de titre ni de tableau. \
        Si tu écris un document, mets-le dans \(agent.folder) et dis-le en une phrase. Tu ne peux rien envoyer, supprimer \
        ni publier : pour un mail, prépare un brouillon. Ne parle jamais de tes outils.
        """ + ProfileStore.promptBlock
    }

    private static func execute(_ agent: MyAgent, task: String?) async -> (String, Bool) {
        try? FileManager.default.createDirectory(atPath: agent.folder, withIntermediateDirectories: true)
        let prompt = task ?? String(localized: "agents.do-it", defaultValue: "Do your job now, following your instructions.")
        switch agent.engine {
        case .claude, .codex:
            var request = CLIRequest(model: agent.engine == .claude ? Assistant.model : nil, system: rules(agent),
                                     prompt: prompt, web: agent.connectors.contains("Web"), readDir: nil,
                                     noWebPolicy: nil, timeout: 600)
            request.thinking = false
            if agent.engine == .claude {
                request.agentDir = URL(fileURLWithPath: agent.folder)
                request.connectors = agent.connectors
            }
            do {
                let reply = try await CLIRelay.ask(agent.engine == .claude ? .claude : .codex, request)
                return (reply.trimmingCharacters(in: .whitespacesAndNewlines), false)
            } catch {
                return (error.localizedDescription, true)
            }
        case .local:
            let session = LocalBrainSession(system: rules(agent))
            if let reply = await session.turn(prompt, onSentence: { _ in }) { return (reply, false) }
            return (String(localized: "agents.local-off", defaultValue: "The local model isn't ready (Settings → Voice)."), true)
        }
    }
}

// MARK: - Settings → Agents → My agents

struct MyAgentsSection: View {
    @ObservedObject private var store = MyAgentsStore.shared
    @State private var editing: MyAgent?
    @State private var history: MyAgent?

    var body: some View {
        GroupBox(String(localized: "agents.title", defaultValue: "My agents")) {
            VStack(alignment: .leading, spacing: 8) {
                Text("agents.lead", tableName: "Localizable")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                ForEach(store.agents) { agent in
                    HStack(spacing: 10) {
                        MiniBotCanvasView(task: AgentTask(id: agent.pillId, name: agent.name, color: agent.color,
                                                          state: store.running.contains(agent.id) ? .working : .idle,
                                                          steps: [], source: .agent))
                            .frame(width: 30, height: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(agent.name).font(.system(size: 13, weight: .semibold))
                                Text(agent.engine.label).font(.system(size: 10.5, weight: .medium))
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.15)))
                            }
                            Text(agent.instructions).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(agent.scheduleLabel).font(.system(size: 11)).foregroundStyle(.secondary)
                        if !store.reports(for: agent).isEmpty {
                            Button(String(localized: "agents.reports", defaultValue: "Reports")) { history = agent }
                        }
                        Button(String(localized: "agents.edit", defaultValue: "Edit")) { editing = agent }
                        Button(store.running.contains(agent.id)
                               ? String(localized: "agents.working", defaultValue: "Working…")
                               : String(localized: "agents.run", defaultValue: "Run")) { store.run(agent, task: nil) }
                            .disabled(store.running.contains(agent.id))
                    }
                    .padding(.vertical, 2)
                }
                Button {
                    editing = MyAgent(name: "", color: MyAgent.colors[store.agents.count % MyAgent.colors.count],
                                      instructions: "", folder: "")
                } label: {
                    Label(String(localized: "agents.new", defaultValue: "New agent"), systemImage: "plus")
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(item: $editing) { agent in
            MyAgentEditor(agent: agent, isNew: !store.agents.contains { $0.id == agent.id }) { editing = nil }
        }
        .sheet(item: $history) { agent in
            MyAgentReports(agent: agent) { history = nil }
        }
    }
}

extension MyAgent.Engine {
    var label: String {
        switch self {
        case .claude: return "Claude"
        case .codex:  return "Codex"
        case .local:  return String(localized: "agents.engine-local", defaultValue: "Local Qwen")
        }
    }
}

extension MyAgent {
    var scheduleLabel: String {
        let time = String(format: "%d:%02d", hour, minute)
        switch repeatMode {
        case .never:    return String(localized: "agents.on-demand", defaultValue: "On demand")
        case .daily:    return String(localized: "agents.daily \(time)")
        case .weekdays: return String(localized: "agents.weekdays \(time)")
        case .hours:    return String(localized: "agents.every-hours \(everyHours)")
        }
    }
}

struct MyAgentEditor: View {
    @State var agent: MyAgent
    let isNew: Bool
    let close: () -> Void
    @ObservedObject private var store = MyAgentsStore.shared
    @State private var time = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                MiniBotCanvasView(task: AgentTask(id: "edit", name: agent.name, color: agent.color, state: .idle, steps: [], source: .agent))
                    .frame(width: 34, height: 28)
                Text(agent.name.isEmpty ? String(localized: "agents.new", defaultValue: "New agent") : agent.name)
                    .font(.system(size: 15, weight: .semibold))
            }
            Form {
                TextField(String(localized: "agents.name", defaultValue: "Name"), text: $agent.name)
                LabeledContent(String(localized: "agents.color", defaultValue: "Colour")) {
                    HStack(spacing: 8) {
                        ForEach(MyAgent.colors, id: \.self) { c in
                            Circle().fill(Color(hex: c)).frame(width: 18, height: 18)
                                .overlay(Circle().stroke(Color.primary, lineWidth: agent.color == c ? 2 : 0).padding(-3))
                                .onTapGesture { agent.color = c }
                        }
                    }
                }
                LabeledContent(String(localized: "agents.instructions", defaultValue: "Instructions")) {
                    TextEditor(text: $agent.instructions).font(.system(size: 12)).frame(height: 70)
                }
                Picker(String(localized: "agents.engine", defaultValue: "Engine"), selection: $agent.engine) {
                    ForEach(MyAgent.Engine.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent(String(localized: "agents.connectors", defaultValue: "Allowed connectors")) {
                    HStack(spacing: 6) {
                        ForEach(MyAgent.connectorFamilies, id: \.id) { f in
                            Toggle(f.label, isOn: Binding(get: { agent.connectors.contains(f.id) },
                                                          set: { on in if on { agent.connectors.insert(f.id) } else { agent.connectors.remove(f.id) } }))
                                .toggleStyle(.button).controlSize(.small)
                        }
                    }
                    .disabled(agent.engine != .claude && true)
                }
                if agent.engine != .claude {
                    Text("agents.connectors-claude", tableName: "Localizable").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                TextField(String(localized: "agents.folder", defaultValue: "Folder"), text: $agent.folder,
                          prompt: Text(MyAgent.defaultFolder(for: agent.name)))
                Picker(String(localized: "agents.schedule", defaultValue: "On a schedule"), selection: $agent.repeatMode) {
                    Text("agents.never", tableName: "Localizable").tag(MyAgent.Repeat.never)
                    Text("agents.every-day", tableName: "Localizable").tag(MyAgent.Repeat.daily)
                    Text("agents.on-weekdays", tableName: "Localizable").tag(MyAgent.Repeat.weekdays)
                    Text("agents.every-n-hours", tableName: "Localizable").tag(MyAgent.Repeat.hours)
                }
                if agent.repeatMode == .daily || agent.repeatMode == .weekdays {
                    DatePicker(String(localized: "agents.at", defaultValue: "At"), selection: $time, displayedComponents: .hourAndMinute)
                }
                if agent.repeatMode == .hours {
                    Stepper(value: $agent.everyHours, in: 1...24) {
                        Text("agents.every-hours \(agent.everyHours)", tableName: "Localizable")
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                if !isNew {
                    Button(String(localized: "agents.delete", defaultValue: "Delete"), role: .destructive) {
                        store.agents.removeAll { $0.id == agent.id }
                        close()
                    }
                }
                Spacer()
                Button(String(localized: "Cancel")) { close() }.keyboardShortcut(.cancelAction)
                Button(String(localized: "agents.save", defaultValue: "Save")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(agent.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 520)
        .onAppear {
            time = Calendar.current.date(bySettingHour: agent.hour, minute: agent.minute, second: 0, of: Date()) ?? Date()
        }
    }

    private func save() {
        var a = agent
        a.name = a.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.folder.trimmingCharacters(in: .whitespaces).isEmpty { a.folder = MyAgent.defaultFolder(for: a.name) }
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        a.hour = c.hour ?? 8
        a.minute = c.minute ?? 0
        if let i = store.agents.firstIndex(where: { $0.id == a.id }) {
            let scheduleMoved = store.agents[i].repeatMode != a.repeatMode || store.agents[i].hour != a.hour
                || store.agents[i].minute != a.minute || store.agents[i].everyHours != a.everyHours
            store.agents[i] = a
            if scheduleMoved { store.scheduleChanged(a) }
        } else {
            store.agents.append(a)
            store.scheduleChanged(a)
        }
        close()
    }
}

struct MyAgentReports: View {
    let agent: MyAgent
    let close: () -> Void
    @ObservedObject private var store = MyAgentsStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(agent.name).font(.system(size: 15, weight: .semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(store.reports(for: agent).prefix(20)) { r in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: "\(r.date.formatted(date: .abbreviated, time: .shortened)) · \(r.task)")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                            Text(LocalizedStringKey(r.text)).font(.system(size: 12)).textSelection(.enabled)
                            ForEach(r.files, id: \.self) { f in
                                Button(URL(fileURLWithPath: f).lastPathComponent) { NSWorkspace.shared.open(URL(fileURLWithPath: f)) }
                                    .buttonStyle(.link).font(.system(size: 11))
                            }
                        }
                        Divider()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack { Spacer(); Button(String(localized: "Close")) { close() }.keyboardShortcut(.defaultAction) }
        }
        .padding(18)
        .frame(width: 520, height: 460)
    }
}
#endif
