#if !APPSTORE
import AppKit

// MARK: - Permissions asked in the Claude app
//
// A Claude Code session in the Claude app (Code tab) shows its permission prompts itself and sends
// Bobby no hook for them, unlike Claude Code or Codex in a terminal. The app does write each one in
// its own log (~/Library/Logs/Claude/main.log): "Emitted tool permission request <id> for <Tool> in
// session <id>", then "Received permission response for <id>". Bobby reads the new lines of that log
// (only those two kinds; nothing else of it) and lights the notch while one waits; a click opens the
// app on the sessions waiting for you.

@MainActor
final class ClaudeAppPermissions {
    static let shared = ClaudeAppPermissions()
    private let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Claude/main.log")
    private var offset: UInt64 = 0
    private var timer: Timer?
    /// Requests waiting for an answer: id → tool.
    private var pending: [String: String] = [:]
    /// When each request was seen. A session stopped or closed while asking never logs an answer:
    /// without this, its question stayed on the notch for days.
    private var seen: [String: Date] = [:]
    static let staleAfter: TimeInterval = 10 * 60

    func start() {
        guard timer == nil else { return }
        // Only what happens from now on.
        offset = (try? FileManager.default.attributesOfItem(atPath: log.path)[.size] as? UInt64) ?? 0
        let t = Timer(timeInterval: 0.8, repeats: true) { _ in
            MainActor.assumeIsolated { ClaudeAppPermissions.shared.read() }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func read() {
        let before = pending
        let old = seen.filter { Date().timeIntervalSince($0.value) > Self.staleAfter }.map(\.key)
        for id in old { pending[id] = nil; seen[id] = nil }
        readNewLines()
        seen = seen.filter { pending[$0.key] != nil }
        for id in pending.keys where seen[id] == nil { seen[id] = Date() }
        guard pending != before else { return }
        publish()
    }

    private func readNewLines() {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: log.path)[.size] as? UInt64) else { return }
        if size < offset { offset = 0 }            // the app started a new log
        guard size > offset, let h = try? FileHandle(forReadingFrom: log) else { return }
        defer { try? h.close() }
        try? h.seek(toOffset: offset)
        let data = (try? h.readToEnd()) ?? Data()
        // Up to the last full line; the rest is read next time.
        guard let lastNewline = data.lastIndex(of: 0x0A) else { return }
        offset += UInt64(lastNewline + 1)
        for line in String(decoding: data[..<(lastNewline + 1)], as: UTF8.self).split(separator: "\n") {
            Self.apply(String(line), to: &pending)
        }
    }

    private func publish() {
        if let tool = pending.values.first {
            appendAppLog("nb.log", "[ClaudeApp] permission waiting (\(tool)), \(pending.count) in all")
            let text = tool == "AskUserQuestion"
                ? String(localized: "claude-app.question", defaultValue: "Claude is asking you something")
                : String(localized: "claude-app.permission \(tool)")
            NotificationCenter.default.post(name: .islandWaiting, object: IslandWaiting(
                pill: "claude-app", bundleId: ClaudeDesktopChatWatcher.bundleId, text: text,
                url: URL(string: "claude://code/needs-input")))
            SoundEngine.shared.play("approval")
        } else {
            appendAppLog("nb.log", "[ClaudeApp] no permission waiting any more")
            NotificationCenter.default.post(name: .islandWaiting, object: nil)
        }
    }

    /// One log line: a request opens (id → tool) or gets its answer.
    static func apply(_ line: String, to pending: inout [String: String]) {
        if let r = line.range(of: "Emitted tool permission request ") {
            let parts = line[r.upperBound...].split(separator: " ")
            if parts.count >= 3, parts[1] == "for" { pending[String(parts[0])] = String(parts[2]) }
        } else if let r = line.range(of: "Received permission response for ") {
            let id = line[r.upperBound...].split(separator: ":").first.map(String.init) ?? ""
            pending[id] = nil
        } else if let r = line.range(of: "Permission request "), line.hasSuffix(" aborted") {
            // Answered elsewhere (Bobby's card, through the hook): the app drops its own prompt.
            let id = line[r.upperBound...].split(separator: " ").first.map(String.init) ?? ""
            pending[id] = nil
        } else if let r = line.range(of: "respondToToolPermission: requestId=") {
            let id = line[r.upperBound...].split(separator: ",").first.map(String.init) ?? ""
            pending[id] = nil
        }
    }
}
#endif
