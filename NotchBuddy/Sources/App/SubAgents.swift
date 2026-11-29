#if !APPSTORE
import AppKit
import SwiftUI

// MARK: - Bobby's sub-agents (design-src/notch/sous-agents.html)
//
// A research, a comparison, an analysis: Claude Sonnet decides whether it truly holds several
// distinct searches (most don't: then one Sonnet answers), splits it into 2 to 4 pieces, runs one
// Sonnet per piece at the same time (web and the user's connectors, through their plan), each with
// its little cloud in the notch, then gathers what they found into one short answer.

@MainActor
final class SubAgents: ObservableObject {
    static let shared = SubAgents()

    struct Sub: Identifiable, Equatable {
        enum State: Equatable { case working, done, failed }
        let id: String
        let name: String
        let task: String
        let color: String
        var agent: MyAgent?
        var state: State = .working
        var result = ""
    }

    struct Run: Equatable {
        let id = UUID().uuidString
        let question: String
        var subs: [Sub]
        let started = Date()
        var finished: Date?
    }

    /// The run shown in the assistant's card (the last one).
    @Published private(set) var run: Run?

    private static let colors = ["#5AB8FF", "#43CFA0", "#A98BFA", "#FFC53D"]

    /// Worth asking the planner: words that call for a search or an analysis. Anything else is
    /// answered straight away, with no planning cost.
    static func looksLikeResearch(_ text: String) -> Bool {
        let t = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return t.range(of: #"\b(recherche|cherche|renseigne|compare|comparaison|analyse|etudie|etude|enquete|benchmark|concurren|veille|fais le point|research|look into|investigate|analy[sz]e)"#,
                       options: .regularExpression) != nil
    }

    /// The whole job: plan, run in parallel, gather. Nil when the planner says one answer is enough
    /// (then the assistant answers as usual).
    func research(_ question: String, context: String) async -> String? {
        let t0 = Date()
        guard let plan = await Self.plan(question, context: context), plan.count >= 2 else {
            appendAppLog("nb.log", "[SubAgents] no split (\(Int(Date().timeIntervalSince(t0) * 1000)) ms)")
            return nil
        }
        appendAppLog("nb.log", "[SubAgents] \(plan.count) sub-agents planned in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        var subs: [Sub] = []
        for (i, p) in plan.prefix(4).enumerated() {
            subs.append(Sub(id: "sub_\(i)", name: p.name, task: p.task, color: Self.colors[i % Self.colors.count],
                            agent: p.agent.flatMap { MyAgentsStore.shared.agent(named: $0) }))
        }
        run = Run(question: question, subs: subs)
        // Only during an fn question (a call's research shows no spinner).
        if AppState.shared.assistantStatus != nil {
            AppState.shared.assistantStatus = String(localized: "subagents.status \(subs.count)")
        }
        let state = AppState.shared
        for s in subs {
            state.removeTask(id: s.id)
            state.addTask(AgentTask(id: s.id, name: s.name, color: s.color, state: .working, steps: [s.task], source: .agent))
        }
        // All at once; each one lands in the card as it finishes.
        let jobs = subs.map { s in
            Task { @MainActor [weak self] in
                let (text, failed) = await Self.execute(s, question: question)
                self?.finish(s.id, text: text, failed: failed, since: t0)
            }
        }
        for job in jobs { await job.value }
        let answer = await Self.gather(question: context, subs: run?.subs ?? subs)
        run?.finished = Date()
        appendAppLog("nb.log", "[SubAgents] gathered in \(Int(Date().timeIntervalSince(t0))) s total")
        Task {
            try? await Task.sleep(for: .seconds(30))
            for s in subs { state.removeTask(id: s.id) }
        }
        return answer
    }

    private func finish(_ id: String, text: String, failed: Bool, since t0: Date) {
        guard var r = run, let i = r.subs.firstIndex(where: { $0.id == id }) else { return }
        r.subs[i].result = text
        r.subs[i].state = failed ? .failed : .done
        run = r
        AppState.shared.updateTask(id: id, state: failed ? .error : .finished)
        appendAppLog("nb.log", "[SubAgents] \(r.subs[i].name) \(failed ? "failed" : "done") at \(Int(Date().timeIntervalSince(t0))) s")
    }

    // MARK: Plan

    struct Piece { let name: String; let task: String; let agent: String? }

    private static func planPrompt() -> String {
        let mine = MyAgentsStore.shared.agents.map { "- \($0.name) : \($0.instructions)" }.joined(separator: "\n")
        return """
        Tu décides si une demande mérite des sous-agents qui travaillent en parallèle (chacun est un Claude complet, avec \
        le web et ses comptes : Gmail, Drive, Shopify). Ne découpe que si la demande contient au moins deux recherches \
        vraiment distinctes, assez lourdes pour mériter chacune un agent. Si un seul agent ferait aussi bien, ou si la \
        demande est simple, réponds {"split": false}. Appuie-toi sur les échanges précédents pour comprendre le sujet. Sinon réponds {"split": true, "subtasks": [{"name": "Prix", "task": "…", \
        "agent": null}, …]} avec 2 à 4 sous-tâches indépendantes : "name" en un ou deux mots en français avec une majuscule, "task" une consigne \
        complète et autonome en français. Chaque sous-tâche doit pouvoir se faire seule, sans le résultat d'une autre : \
        nomme toujours le sujet en entier (jamais « ces concurrents identifiés »). \(mine.isEmpty ? "" : "S'il convient, mets dans \"agent\" le nom d'un de ses agents :\n\(mine)\n")\
        Réponds uniquement en JSON.
        """ + ProfileStore.promptBlock
    }

    /// Sub-agents and the planner think with Sonnet: smart enough to be worth splitting for.
    static let model = "sonnet"

    private static func plan(_ question: String, context: String) async -> [Piece]? {
        var request = CLIRequest(model: model, system: planPrompt(), prompt: context, web: false,
                                 readDir: nil, noWebPolicy: nil, timeout: 60)
        request.thinking = false
        let json = try? await CLIRelay.ask(.claude, request)
        guard let json, let start = json.firstIndex(of: "{"), let end = json.lastIndex(of: "}"),
              let obj = try? JSONSerialization.jsonObject(with: Data(json[start...end].utf8)) as? [String: Any],
              obj["split"] as? Bool == true, let list = obj["subtasks"] as? [[String: Any]] else { return nil }
        let pieces = list.compactMap { d -> Piece? in
            guard let name = d["name"] as? String, let task = d["task"] as? String, !task.isEmpty else { return nil }
            return Piece(name: String(name.prefix(18)), task: task, agent: d["agent"] as? String)
        }
        return pieces.count >= 2 ? pieces : nil
    }

    // MARK: Run one

    private static func execute(_ sub: Sub, question: String) async -> (String, Bool) {
        let agentPart = sub.agent.map { "\nTes consignes d'agent « \($0.name) » : \($0.instructions)" } ?? ""
        let system = """
        Tu es un sous-agent de Bobby, l'assistant du Mac de l'utilisateur. La demande d'origine : « \(question) ». \
        Ta part : \(sub.task)\(agentPart)
        Cherche vraiment (web, et ses comptes si c'est utile), puis rends un compte rendu factuel en 5 puces au plus, \
        avec les chiffres et le nom des sources. 150 mots au plus. Tu ne peux rien envoyer, supprimer ni publier.
        """ + ProfileStore.promptBlock
        var request = CLIRequest(model: model, system: system, prompt: sub.task, web: true,
                                 readDir: nil, noWebPolicy: nil, timeout: 300)
        request.thinking = false
        request.agentDir = URL(fileURLWithPath: sub.agent?.folder ?? Assistant.agentFolder.path)
        request.connectors = sub.agent?.connectors
        do {
            return (try await CLIRelay.ask(.claude, request).trimmingCharacters(in: .whitespacesAndNewlines), false)
        } catch {
            return (error.localizedDescription, true)
        }
    }

    // MARK: Gather

    private static func gather(question: String, subs: [Sub]) async -> String {
        let reports = subs.map { "## \($0.name)\($0.state == .failed ? " (échec)" : "")\n\($0.result)" }.joined(separator: "\n\n")
        var request = CLIRequest(model: model, system: Assistant.gatherSystem,
                                 prompt: "Question : \(question)\n\nComptes rendus des sous-agents :\n\n\(reports)",
                                 web: false, readDir: nil, noWebPolicy: nil, timeout: 90)
        request.thinking = false
        if let text = try? await CLIRelay.ask(.claude, request) {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Claude unreachable: their own reports, one after the other.
        return subs.map { "**\($0.name) :** \($0.result)" }.joined(separator: "\n\n")
    }
}

// MARK: - In the assistant's card

/// The sub-agents of the current question: working, then a one-line summary with details on demand.
struct SubAgentsCardView: View {
    @ObservedObject private var subs = SubAgents.shared
    @ObservedObject private var assistant = Assistant.shared
    @State private var open: String?

    var body: some View {
        if let run = subs.run, run.question == assistant.question {
            VStack(alignment: .leading, spacing: 6) {
                if run.finished == nil {
                    Text("subagents.launched \(run.subs.count)", tableName: "Localizable")
                        .font(.system(size: 12.5, weight: .semibold)).foregroundColor(Color(hex: "#F3F2F5"))
                }
                ForEach(run.subs) { s in
                    if run.finished == nil || open == s.id {
                        HStack(alignment: .top, spacing: 8) {
                            MiniBotCanvasView(task: AgentTask(id: s.id, name: s.name, color: s.color,
                                                              state: s.state == .working ? .working : .finished,
                                                              steps: [], source: .agent))
                                .frame(width: 22, height: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.name).font(.system(size: 12, weight: .semibold)).foregroundColor(Color(hex: "#F3F2F5"))
                                if open == s.id {
                                    ChatMarkdownView(markdown: s.result)
                                } else {
                                    Text(s.task).font(.system(size: 11)).foregroundColor(Color(hex: "#A9A6B2")).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 6)
                            Text(s.state == .working ? String(localized: "subagents.working", defaultValue: "searching…")
                                 : s.state == .failed ? String(localized: "subagents.failed", defaultValue: "failed") : "✓")
                                .font(.system(size: 11)).foregroundColor(Color(hex: s.state == .done ? "#43CFA0" : "#A9A6B2"))
                        }
                    }
                }
                if let end = run.finished {
                    HStack(spacing: 6) {
                        ForEach(run.subs) { s in
                            Button(s.name) { open = open == s.id ? nil : s.id }
                                .buttonStyle(.plain).font(.system(size: 11))
                                .foregroundColor(Color(hex: open == s.id ? "#F3F2F5" : "#A9A6B2"))
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Capsule().stroke(Color(hex: s.color).opacity(0.7), lineWidth: 1))
                        }
                        Text(verbatim: "· \(Int(end.timeIntervalSince(run.started))) s")
                            .font(.system(size: 11)).foregroundColor(Color(hex: "#77737F"))
                    }
                    .padding(.top, 2)
                }
            }
        }
    }
}
#endif
