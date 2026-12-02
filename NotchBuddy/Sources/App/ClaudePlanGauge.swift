import Foundation

// MARK: - Plan window

struct PlanWindow: Codable, Equatable {
    let usedPct: Double   // 0–100, clamped
    let resetsAt: Date
}

// MARK: - Plan usage

struct PlanUsage: Codable {
    var fiveHour: PlanWindow?
    var sevenDay: PlanWindow?
    var updatedAt: Date
}

// MARK: - Parsing + helpers (Foundation-only, no AppKit/SwiftUI)

enum ClaudePlanGauge {

    /// Parses rate_limits from a statusline payload dict. Returns nil if absent/malformed.
    static func parse(payload: [String: Any]) -> PlanUsage? {
        guard let limits = payload["rate_limits"] as? [String: Any] else { return nil }
        let fh = parseWindow(limits["five_hour"])
        let sd = parseWindow(limits["seven_day"])
        guard fh != nil || sd != nil else { return nil }
        return PlanUsage(fiveHour: fh, sevenDay: sd, updatedAt: Date())
    }

    private static func parseWindow(_ raw: Any?) -> PlanWindow? {
        guard let d = raw as? [String: Any] else { return nil }
        let rawPct: Double
        if let v = d["used_percentage"] as? Double { rawPct = v }
        else if let v = d["used_percentage"] as? Int { rawPct = Double(v) }
        else { return nil }
        guard rawPct >= 0, rawPct <= 200 else { return nil }
        let pct = min(100, rawPct)   // clamp 100–200 down to 100
        let rawEpoch: Double
        if let v = d["resets_at"] as? Double { rawEpoch = v }
        else if let v = d["resets_at"] as? Int { rawEpoch = Double(v) }
        else { return nil }
        guard rawEpoch > 0 else { return nil }
        // Reject if more than 400 days in the future (likely milliseconds, not seconds)
        let maxEpoch = Date().timeIntervalSince1970 + 400 * 86400
        guard rawEpoch <= maxEpoch else { return nil }
        return PlanWindow(usedPct: pct, resetsAt: Date(timeIntervalSince1970: rawEpoch))
    }

    /// Every Claude Code session relays its own copy of rate_limits, and some copies are
    /// older or partial. Merge per window so a stale session never moves the gauge back:
    /// a newer window wins, the same window keeps the higher %, a missing window is kept.
    static func merge(_ current: PlanUsage?, with incoming: PlanUsage) -> PlanUsage {
        PlanUsage(fiveHour: latest(current?.fiveHour, incoming.fiveHour),
                  sevenDay: latest(current?.sevenDay, incoming.sevenDay),
                  updatedAt: incoming.updatedAt)
    }

    private static func latest(_ current: PlanWindow?, _ incoming: PlanWindow?) -> PlanWindow? {
        guard let current else { return incoming }
        guard let incoming else { return current }
        if incoming.resetsAt != current.resetsAt {
            return incoming.resetsAt > current.resetsAt ? incoming : current
        }
        return incoming.usedPct >= current.usedPct ? incoming : current
    }

    /// Effective % for display: 0 if the reset time is in the past.
    static func effectivePct(_ w: PlanWindow) -> Double {
        w.resetsAt <= Date() ? 0 : w.usedPct
    }

    /// The higher of the two effective percentages. nil if both windows absent.
    static func dominantPct(_ usage: PlanUsage) -> Double? {
        let p1 = usage.fiveHour.map { effectivePct($0) }
        let p2 = usage.sevenDay.map { effectivePct($0) }
        switch (p1, p2) {
        case (.none, .none): return nil
        case (let x?, .none): return x
        case (.none, let y?): return y
        case (let x?, let y?): return max(x, y)
        }
    }

    /// Hex color for a given percentage (nil → grey).
    static func color(for pct: Double?) -> String {
        guard let p = pct else { return "#6B7079" }
        if p < 50  { return "#22C55E" }
        if p < 80  { return "#F59E0B" }
        return "#F4505E"
    }

    // MARK: Account usage (the numbers behind /usage, for every session: terminal and Claude app)

    /// Parses Anthropic's /api/oauth/usage answer: { "five_hour": { "utilization": 54.0,
    /// "resets_at": "2026-01-14T07:00:00.248722+00:00" }, "seven_day": {…} }.
    static func parseAccount(_ json: [String: Any], now: Date = Date()) -> PlanUsage? {
        func window(_ raw: Any?) -> PlanWindow? {
            guard let d = raw as? [String: Any],
                  let pct = (d["utilization"] as? Double) ?? (d["utilization"] as? Int).map(Double.init),
                  pct >= 0, let iso = d["resets_at"] as? String, let at = isoDate(iso) else { return nil }
            return PlanWindow(usedPct: min(100, pct), resetsAt: at)
        }
        let fh = window(json["five_hour"]), sd = window(json["seven_day"])
        guard fh != nil || sd != nil else { return nil }
        return PlanUsage(fiveHour: fh, sevenDay: sd, updatedAt: now)
    }

    /// ISO 8601 with or without fractional seconds (Anthropic sends microseconds).
    static func isoDate(_ s: String) -> Date? {
        let plain = s.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: plain)
    }

    /// Reads the sign-in Claude Code keeps in the Keychain and asks Anthropic for the plan usage.
    /// nil when Claude Code is not signed in, the token has expired (Claude Code renews it on its
    /// next run; Bobby never refreshes it, that would sign Claude Code out) or the call fails.
    static func fetchAccount() async -> PlanUsage? {
        await Task.detached { () -> PlanUsage? in
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
            p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard p.terminationStatus == 0,
                  let creds = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let oauth = creds["claudeAiOauth"] as? [String: Any],
                  let token = oauth["accessToken"] as? String else { return nil }
            if let ms = oauth["expiresAt"] as? Double, ms / 1000 < Date().timeIntervalSince1970 { return nil }
            var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!, timeoutInterval: 10)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
            req.setValue("Bobby (macOS)", forHTTPHeaderField: "User-Agent")
            guard let (body, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
            return parseAccount(json)
        }.value
    }

    /// Label shown in the island pill chip.
    static func pillLabel(_ usage: PlanUsage?) -> String {
        guard let usage, let pct = dominantPct(usage) else { return "Claude plan" }
        return "Claude \(Int(pct.rounded()))%"
    }
}
