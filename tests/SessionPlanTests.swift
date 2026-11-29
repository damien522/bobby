import Foundation

@main
enum SessionPlanTests {
    static func main() {
        // The Claude app's plan tool: a whole list, then advance / done / start.
        var plan = SessionPlanParser.apply(tool: "mcp__ccd_turn__update_plan", input: ["items": [
            ["content": "Lire", "status": "in_progress"], ["content": "Coder", "status": "pending"],
            ["content": "Tester", "status": "pending"]]], to: [])!
        precondition(plan.map(\.status) == [.current, .pending, .pending])
        plan = SessionPlanParser.apply(tool: "mcp__ccd_turn__update_plan", input: ["advance": true], to: plan)!
        precondition(plan.map(\.status) == [.done, .current, .pending])
        plan = SessionPlanParser.apply(tool: "mcp__ccd_turn__update_plan", input: ["done": [2], "start": 3], to: plan)!
        precondition(plan.map(\.status) == [.done, .done, .current])
        // advance with no plan known yet: nothing to show.
        precondition(SessionPlanParser.apply(tool: "mcp__ccd_turn__update_plan", input: ["advance": true], to: []) == nil)
        // Claude Code's task list.
        let todo = SessionPlanParser.apply(tool: "TodoWrite", input: ["todos": [
            ["content": "A", "status": "completed", "activeForm": "Doing A"], ["content": "B", "status": "in_progress"]]], to: [])!
        precondition(todo == [PlanStep(text: "A", status: .done), PlanStep(text: "B", status: .current)])
        // Codex's plan.
        let codex = SessionPlanParser.apply(tool: "update_plan", input: ["plan": [
            ["step": "X", "status": "completed"], ["step": "Y", "status": "pending"]]], to: [])!
        precondition(codex.map(\.status) == [.done, .pending])
        // Other tools: not a plan.
        precondition(SessionPlanParser.apply(tool: "Bash", input: ["command": "ls"], to: plan) == nil)
        print("pass")
    }
}
