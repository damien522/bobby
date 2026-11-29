import Combine
import Foundation

// MARK: - Each session's plan (design-src/notch/accueil-plans.html)
//
// The steps an agent gave itself, read from its own plan tool as it calls it (PreToolUse):
// the Claude app's sessions (mcp__ccd_turn__update_plan: a whole list, or advance / done / start),
// Claude Code's task list (TodoWrite) and Codex's plan (update_plan). Kept in memory per session,
// forgotten when the session ends. Foundation only (tests/SessionPlanTests.swift).

struct PlanStep: Equatable, Sendable {
    enum Status: Equatable, Sendable { case pending, current, done }
    var text: String
    var status: Status
}

enum SessionPlanParser {
    /// The plan after `tool` was called with `input`, or nil when the tool isn't a plan tool
    /// (or says nothing usable).
    static func apply(tool: String, input: [String: Any], to old: [PlanStep]) -> [PlanStep]? {
        switch tool {
        case "mcp__ccd_turn__update_plan":
            if let items = input["items"] as? [[String: Any]] {
                return list(items, text: "content", status: "status")
            }
            var plan = old
            guard !plan.isEmpty else { return nil }
            if input["advance"] as? Bool == true {
                if let i = plan.firstIndex(where: { $0.status == .current }) { plan[i].status = .done }
                if let j = plan.firstIndex(where: { $0.status == .pending }) { plan[j].status = .current }
            }
            for n in (input["done"] as? [Int]) ?? [] where (1...plan.count).contains(n) {
                plan[n - 1].status = .done
            }
            if let n = input["start"] as? Int, (1...plan.count).contains(n) {
                for i in plan.indices where plan[i].status == .current { plan[i].status = .pending }
                plan[n - 1].status = .current
            }
            return plan
        case "TodoWrite":
            return (input["todos"] as? [[String: Any]]).flatMap { list($0, text: "content", status: "status") }
        case "update_plan":
            return (input["plan"] as? [[String: Any]]).flatMap { list($0, text: "step", status: "status") }
        default:
            return nil
        }
    }

    private static func list(_ items: [[String: Any]], text: String, status: String) -> [PlanStep]? {
        let steps = items.compactMap { item -> PlanStep? in
            guard let t = item[text] as? String, !t.isEmpty else { return nil }
            switch (item[status] as? String ?? "").lowercased() {
            case "completed", "done", "complete": return PlanStep(text: t, status: .done)
            case "in_progress", "in-progress", "active": return PlanStep(text: t, status: .current)
            default: return PlanStep(text: t, status: .pending)
            }
        }
        return steps.isEmpty ? nil : steps
    }
}

@MainActor
final class SessionPlans: ObservableObject {
    static let shared = SessionPlans()
    /// Session key (as HookServer's board keys it) → its plan.
    @Published private(set) var plans: [String: [PlanStep]] = [:]

    func update(session: String, tool: String, input: [String: Any]) {
        guard let plan = SessionPlanParser.apply(tool: tool, input: input, to: plans[session] ?? []),
              plan != plans[session] else { return }
        plans[session] = plan
        appendAppLog("nb.log", "[Plans] \(session.prefix(8)) \(plan.filter { $0.status == .done }.count)/\(plan.count)")
    }

    func end(session: String) { plans[session] = nil }

    func plan(for session: String?) -> [PlanStep]? {
        session.flatMap { plans[$0] }
    }
}
