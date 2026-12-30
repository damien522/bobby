import Foundation

// MARK: - The question a Claude app session ends its turn on
//
// In the Claude app (Code tab), a turn can end on a « next step » box: one question and a few
// buttons (the session's mcp__ccd_turn__wrap_up call, with `ask` and `actions`). No hook carries
// it, so at Stop Bobby reads it from the end of the session's transcript. Foundation only.

struct ClaudeAppAsk: Equatable {
    let question: String
    let choices: [String]

    /// The ask of the turn that just ended: the last wrap_up call after the last prompt the user
    /// typed. nil when this turn ended without a question.
    static func read(transcript path: String) -> ClaudeAppAsk? {
        guard let f = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? f.close() }
        let end = (try? f.seekToEnd()) ?? 0
        try? f.seek(toOffset: end > 262_144 ? end - 262_144 : 0)
        return parse(lines: String(decoding: (try? f.readToEnd()) ?? Data(), as: UTF8.self).split(separator: "\n"))
    }

    static func parse<S: StringProtocol>(lines: [S]) -> ClaudeAppAsk? {
        for line in lines.reversed() {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let message = obj["message"] as? [String: Any] else { continue }
            // A prompt the user typed (text, not tool results): the turn started there, no ask after it.
            if obj["type"] as? String == "user" {
                if message["content"] is String { return nil }
                if let parts = message["content"] as? [[String: Any]],
                   parts.contains(where: { $0["type"] as? String == "text" }) { return nil }
                continue
            }
            guard let parts = message["content"] as? [[String: Any]] else { continue }
            for part in parts.reversed() where (part["name"] as? String)?.hasSuffix("ccd_turn__wrap_up") == true {
                guard let input = part["input"] as? [String: Any],
                      let ask = (input["ask"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !ask.isEmpty else { return nil }
                let actions = input["actions"] as? [[String: Any]]
                    ?? (input["actions"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [[String: Any]] }
                    ?? []
                return ClaudeAppAsk(question: ask, choices: actions.compactMap { $0["label"] as? String })
            }
        }
        return nil
    }
}
