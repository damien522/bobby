#if !APPSTORE
import AppKit
import AVFoundation
import Contacts
import EventKit
import SwiftUI

// MARK: - Permissions

/// The macOS permissions Bobby uses, read live, each with its button (like Lemon's page).
enum BobbyPermission: String, CaseIterable, Identifiable {
    case microphone, accessibility, screen, calendar, reminders, contacts, automation
    var id: String { rawValue }

    var title: String {
        switch self {
        case .microphone:    String(localized: "perm.mic", defaultValue: "Microphone")
        case .accessibility: String(localized: "perm.ax", defaultValue: "Accessibility")
        case .screen:        String(localized: "perm.screen", defaultValue: "Screen recording")
        case .calendar:      String(localized: "perm.calendar", defaultValue: "Calendar")
        case .reminders:     String(localized: "perm.reminders", defaultValue: "Reminders")
        case .contacts:      String(localized: "perm.contacts", defaultValue: "Contacts")
        case .automation:    String(localized: "perm.automation", defaultValue: "Automation")
        }
    }

    var detail: String {
        switch self {
        case .microphone:    String(localized: "perm.mic.detail", defaultValue: "Bobby hears you only while you hold your key.")
        case .accessibility: String(localized: "perm.ax.detail", defaultValue: "To catch your keys and paste the text into any app.")
        case .screen:        String(localized: "perm.screen.detail", defaultValue: "Optional: the assistant sees the app you speak into, for sharper answers.")
        case .calendar:      String(localized: "perm.calendar.detail", defaultValue: "Optional: \"what do I have tomorrow?\"")
        case .reminders:     String(localized: "perm.reminders.detail", defaultValue: "Optional: \"remind me to…\"")
        case .contacts:      String(localized: "perm.contacts.detail", defaultValue: "Optional: find an address when you ask for an email.")
        case .automation:    String(localized: "perm.automation.detail", defaultValue: "To jump to the terminal, prepare an email, drive Music and Spotify.")
        }
    }

    var symbol: String {
        switch self {
        case .microphone: "mic.fill"
        case .accessibility: "accessibility"
        case .screen: "rectangle.dashed.badge.record"
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .contacts: "person.crop.circle"
        case .automation: "gearshape.2"
        }
    }

    /// nil: macOS doesn't say (Automation is asked app by app).
    var granted: Bool? {
        switch self {
        case .microphone:    AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .accessibility: AXIsProcessTrusted()
        case .screen:        CGPreflightScreenCaptureAccess()
        case .calendar:      EKEventStore.authorizationStatus(for: .event) == .fullAccess
        case .reminders:     EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        case .contacts:      CNContactStore.authorizationStatus(for: .contacts) == .authorized
        case .automation:    nil
        }
    }

    private var pane: String {
        switch self {
        case .microphone: "Privacy_Microphone"
        case .accessibility: "Privacy_Accessibility"
        case .screen: "Privacy_ScreenCapture"
        case .calendar: "Privacy_Calendars"
        case .reminders: "Privacy_Reminders"
        case .contacts: "Privacy_Contacts"
        case .automation: "Privacy_Automation"
        }
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }

    /// Asks macOS (its own prompt); once refused, macOS no longer asks: then its settings open.
    @MainActor func request() async {
        switch self {
        case .microphone:
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined { _ = await AVCaptureDevice.requestAccess(for: .audio) } else { openSettings() }
        case .accessibility:
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        case .screen:
            if !CGRequestScreenCaptureAccess() { openSettings() }
        case .calendar:
            if EKEventStore.authorizationStatus(for: .event) == .notDetermined { _ = try? await EKEventStore().requestFullAccessToEvents() } else { openSettings() }
        case .reminders:
            if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined { _ = try? await EKEventStore().requestFullAccessToReminders() } else { openSettings() }
        case .contacts:
            if CNContactStore.authorizationStatus(for: .contacts) == .notDetermined { _ = try? await CNContactStore().requestAccess(for: .contacts) } else { openSettings() }
        case .automation:
            openSettings()
        }
    }
}

struct HubStatusTag: View {
    let on: Bool
    var onText = String(localized: "perm.granted", defaultValue: "Granted")
    var offText = String(localized: "perm.not-granted", defaultValue: "Not granted")
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(on ? HubTheme.green : Color(hex: "#FFC53D")).frame(width: 6, height: 6)
            Text(on ? onText : offText).font(.system(size: 11, weight: .semibold))
                .foregroundColor(on ? HubTheme.green : Color(hex: "#FFC53D"))
        }
        .padding(.horizontal, 7).padding(.vertical, 2)
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(HubTheme.line))
    }
}

struct HubPermissionsPage: View {
    @State private var tick = 0
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        HubPageScaffold(title: String(localized: "perm.title", defaultValue: "Permissions"),
                        subtitle: String(localized: "perm.subtitle", defaultValue: "Granted in System Settings. Bobby never asks twice.")) {
            HubCard {
                ForEach(Array(BobbyPermission.allCases.enumerated()), id: \.element) { i, p in
                    if i > 0 { HubDivider() }
                    let granted = p.granted
                    HStack(spacing: 14) {
                        Image(systemName: p.symbol).font(.system(size: 16)).frame(width: 36, height: 36)
                            .background(RoundedRectangle(cornerRadius: 9).fill(HubTheme.field))
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(p.title).font(.system(size: 13.5, weight: .semibold))
                                if let granted { HubStatusTag(on: granted) }
                            }
                            Text(p.detail).font(.system(size: 12)).foregroundColor(HubTheme.secondary)
                        }
                        Spacer()
                        if granted == false {
                            Button(String(localized: "perm.allow", defaultValue: "Allow")) { Task { await p.request(); tick += 1 } }
                                .buttonStyle(HubButtonStyle(primary: true))
                        } else {
                            Button(String(localized: "perm.open", defaultValue: "Open settings")) { p.openSettings() }
                                .buttonStyle(HubButtonStyle())
                        }
                    }
                    .id("\(p.rawValue)-\(tick)")
                }
            }
            Text(String(localized: "perm.note", defaultValue: "The assistant works without the screen: its answers are just less precise about what you're looking at."))
                .font(.system(size: 12)).foregroundColor(HubTheme.muted)
        }
        .onReceive(timer) { _ in tick += 1 }
    }
}

// MARK: - Connectors

/// What Bobby can reach, found on its own: the AIs, the connectors of the user's Claude account
/// (claude mcp list), OpenClaw, a local MLX model, and the Mac's own apps.
@MainActor
final class ConnectorScan: ObservableObject {
    static let shared = ConnectorScan()

    struct ClaudeConnector: Identifiable, Equatable { let name: String; let connected: Bool; var id: String { name } }

    @Published private(set) var claude: [ClaudeConnector] = []
    @Published private(set) var scanning = false
    @Published private(set) var scannedAt: Date?

    var claudeInstalled: Bool { CLILocator.shared.isInstalled(.claude) }
    var codexInstalled: Bool { CLILocator.shared.isInstalled(.codex) }
    var openClaw: Bool { FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.openclaw") }

    /// MLX models LM Studio downloaded (Bobby can run them itself later).
    var localModels: [String] {
        let root = NSHomeDirectory() + "/.lmstudio/models"
        let fm = FileManager.default
        return ((try? fm.contentsOfDirectory(atPath: root)) ?? []).flatMap { owner in
            ((try? fm.contentsOfDirectory(atPath: root + "/" + owner)) ?? []).filter { $0.localizedCaseInsensitiveContains("mlx") }
        }
    }

    func scan() {
        guard !scanning, let exe = CLILocator.shared.path(.claude) else { return }
        scanning = true
        Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = ["mcp", "list"]
            // Like the chat relay: Node found next to claude, no stdin to wait on.
            var env = ProcessInfo.processInfo.environment
            let dir = (exe as NSString).deletingLastPathComponent
            env["PATH"] = ([dir, "/opt/homebrew/bin", "/usr/local/bin"] + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
            p.environment = env
            p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            p.standardInput = FileHandle.nullDevice
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            try? p.run()
            DispatchQueue.global().asyncAfter(deadline: .now() + 60) { if p.isRunning { p.terminate() } }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let found = Self.parse(String(decoding: data, as: UTF8.self))
            await MainActor.run {
                self.claude = found
                self.scanning = false
                self.scannedAt = Date()
            }
        }
    }

    /// "claude.ai Gmail: https://… - ✔ Connected" → Gmail, connected.
    nonisolated static func parse(_ text: String) -> [ClaudeConnector] {
        text.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("claude.ai "), let colon = line.firstIndex(of: ":") else { return nil }
            let name = String(line[line.index(line.startIndex, offsetBy: 10)..<colon])
            return ClaudeConnector(name: name, connected: line.contains("✔"))
        }
    }

    static let googleNames: Set<String> = ["Gmail", "Google Drive", "Google Docs", "Google Sheets", "Google Calendar", "Google Agenda"]
}

struct HubConnectorsPage: View {
    @ObservedObject private var scan = ConnectorScan.shared
    private let claudeSettings = URL(string: "https://claude.ai/settings/connectors")!

    var body: some View {
        let google = scan.claude.filter { ConnectorScan.googleNames.contains($0.name) }
        let others = scan.claude.filter { !ConnectorScan.googleNames.contains($0.name) }
        let found = scan.claude.filter(\.connected).count + (scan.claudeInstalled ? 1 : 0) + (scan.codexInstalled ? 1 : 0)
            + (scan.openClaw ? 1 : 0) + (scan.localModels.isEmpty ? 0 : 1)
        HubPageScaffold(title: String(localized: "conn.title", defaultValue: "Connectors"),
                        subtitle: String(localized: "conn.subtitle", defaultValue: "What Bobby can read and do for you, when you ask.")) {
            HStack(spacing: 10) {
                Image(systemName: scan.scanning ? "arrow.triangle.2.circlepath" : "checkmark.circle.fill")
                    .foregroundColor(HubTheme.green)
                Text(scan.scanning ? String(localized: "conn.scanning", defaultValue: "Looking for your connectors…")
                     : String(format: String(localized: "conn.found %lld", defaultValue: "%lld connectors found on their own. Nothing to set up."), found))
                    .font(.system(size: 12.5, weight: .medium))
                Spacer()
                Button(String(localized: "conn.rescan", defaultValue: "Look again")) { scan.scan() }.buttonStyle(HubButtonStyle())
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(HubTheme.green.opacity(0.08)))

            HubLabel(String(localized: "conn.ai", defaultValue: "Your AIs"))
            HubCard {
                row("Claude", String(localized: "conn.claude.detail", defaultValue: "Your plan, through Claude Code"), on: scan.claudeInstalled,
                    onText: String(localized: "conn.plan", defaultValue: "Plan"))
                HubDivider()
                row("Codex", String(localized: "conn.codex.detail", defaultValue: "Your ChatGPT plan"), on: scan.codexInstalled,
                    onText: String(localized: "conn.plan", defaultValue: "Plan"))
                HubDivider()
                row(String(localized: "conn.local", defaultValue: "Local model"),
                    scan.localModels.first.map { String(format: String(localized: "conn.local.found %@", defaultValue: "%@ found in LM Studio · runs in Bobby later"), $0) }
                        ?? String(localized: "conn.local.none", defaultValue: "No MLX model found"),
                    on: !scan.localModels.isEmpty, onText: String(localized: "conn.found", defaultValue: "Found"))
                HubDivider()
                row("OpenClaw", String(localized: "conn.openclaw.detail", defaultValue: "Your agents, on this Mac"), on: scan.openClaw,
                    onText: String(localized: "conn.detected", defaultValue: "Detected"))
            }

            HubLabel(String(localized: "conn.google", defaultValue: "Google Workspace · through your Claude account"))
            claudeCard(google.isEmpty && !scan.scanning ? [ConnectorScan.ClaudeConnector(name: "Gmail", connected: false)] : google)

            if !others.isEmpty {
                HubLabel(String(localized: "conn.others", defaultValue: "Your other connectors · through your Claude account"))
                claudeCard(others)
            }

            HubLabel(String(localized: "conn.mac", defaultValue: "On your Mac · direct access, no account"))
            HubCard {
                ForEach(Array([BobbyPermission.calendar, .reminders, .contacts].enumerated()), id: \.element) { i, p in
                    if i > 0 { HubDivider() }
                    HubRow(title: p.title, detail: p.detail) {
                        if p.granted == true { HubStatusTag(on: true) }
                        else { Button(String(localized: "perm.allow", defaultValue: "Allow")) { Task { await p.request() } }.buttonStyle(HubButtonStyle(primary: true)) }
                    }
                }
            }
            Text(String(localized: "conn.how", defaultValue: "\"Through Claude\": when you ask Bobby's agent \"summarise my mails from this morning\", it hands the question to Claude Code, which uses your claude.ai connectors. Add or connect one on claude.ai and it shows here."))
                .font(.system(size: 12)).foregroundColor(HubTheme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { if scan.scannedAt == nil { scan.scan() } }
    }

    private func row(_ title: String, _ detail: String, on: Bool, onText: String) -> some View {
        HubRow(title: title, detail: detail) {
            HubStatusTag(on: on, onText: onText, offText: String(localized: "conn.missing", defaultValue: "Not found"))
        }
    }

    private func claudeCard(_ list: [ConnectorScan.ClaudeConnector]) -> some View {
        HubCard {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                if i > 0 { HubDivider() }
                HubRow(title: c.name) {
                    if c.connected {
                        HubStatusTag(on: true, onText: String(localized: "conn.via-claude", defaultValue: "Through Claude"))
                    } else {
                        Button(String(localized: "conn.connect", defaultValue: "Connect")) { NSWorkspace.shared.open(claudeSettings) }
                            .buttonStyle(HubButtonStyle(primary: true))
                    }
                }
            }
        }
    }
}
#endif
