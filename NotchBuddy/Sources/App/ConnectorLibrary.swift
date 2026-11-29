#if !APPSTORE
import AppKit
import SwiftUI

// MARK: - The catalogue

/// One way Bobby reaches a service. A connector can have several (GitHub: its CLI, a token, an MCP server).
enum LibWay {
    /// Part of Bobby (Bobbydoro, the local brain, Mail).
    case builtin
    /// A connector of the user's claude.ai account, by its name in `claude mcp list`.
    case claudeAI(String)
    /// An official CLI: installed with `install`, connected with `login` (typed by the user, in Terminal).
    /// `loggedIn`: a file the CLI writes once connected (nil: we can't tell, so it never counts as connected).
    case cli(bin: String, install: String, login: String, logout: String, loggedIn: String?)
    /// A local MCP server, in ~/.claude.json or ~/.codex/config.toml.
    case mcp(String)
    /// Keys the user pastes himself, kept in Bobby's Keychain.
    case keys([String])
    /// A macOS permission.
    case permission(BobbyPermission)
    /// An app installed on this Mac.
    case app(String)
}

enum LibFamily: String, CaseIterable, Identifiable {
    case all, on, commerce, google, dev, web, orga, mac, msg, ia, fin
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: String(localized: "lib.fam.all", defaultValue: "All")
        case .on: String(localized: "lib.fam.on", defaultValue: "Connected")
        case .commerce: String(localized: "lib.fam.commerce", defaultValue: "Commerce")
        case .google: "Google"
        case .dev: String(localized: "lib.fam.dev", defaultValue: "Development")
        case .web: "Web"
        case .orga: String(localized: "lib.fam.orga", defaultValue: "Organisation")
        case .mac: String(localized: "lib.fam.mac", defaultValue: "On the Mac")
        case .msg: String(localized: "lib.fam.msg", defaultValue: "Messages")
        case .ia: String(localized: "lib.fam.ia", defaultValue: "Your AIs")
        case .fin: String(localized: "lib.fam.fin", defaultValue: "Finance")
        }
    }
}

struct LibConnector: Identifiable {
    let id: String
    let name: String
    let family: LibFamily
    let line: String
    let ways: [LibWay]
    var brand: String? = nil
    var asks: [String] = []

    /// Its first CLI, if it has one: the recommended way to plug it in.
    var cli: (bin: String, install: String, login: String, logout: String, loggedIn: String?)? {
        for w in ways { if case let .cli(b, i, l, o, f) = w { return (b, i, l, o, f) } }
        return nil
    }
    var keys: [String] {
        ways.flatMap { w -> [String] in if case let .keys(k) = w { return k }; return [] }
    }
    var claudeName: String? {
        for w in ways { if case let .claudeAI(n) = w { return n } }
        return nil
    }
    var permission: BobbyPermission? {
        for w in ways { if case let .permission(p) = w { return p } }
        return nil
    }
}

enum LibState { case on, viaClaude, add }

extension LibConnector {
    static let home = NSHomeDirectory()

    static let all: [LibConnector] = [
        // Your AIs
        LibConnector(id: "claude", name: "Claude", family: .ia, line: String(localized: "lib.claude", defaultValue: "Your plan"),
                     ways: [.cli(bin: "claude", install: "curl -fsSL https://claude.ai/install.sh | bash", login: "claude", logout: "", loggedIn: nil)]),
        LibConnector(id: "codex", name: "Codex", family: .ia, line: String(localized: "lib.codex", defaultValue: "Your ChatGPT plan"),
                     ways: [.cli(bin: "codex", install: "npm install -g @openai/codex", login: "codex login", logout: "codex logout", loggedIn: nil)]),
        LibConnector(id: "qwen", name: "Qwen local", family: .ia, line: String(localized: "lib.qwen", defaultValue: "The call's brain, on this Mac"), ways: [.builtin]),
        LibConnector(id: "gemini", name: "Gemini", family: .ia, line: String(localized: "lib.gemini", defaultValue: "Your Google AI plan"),
                     ways: [.cli(bin: "gemini", install: "npm install -g @google/gemini-cli", login: "gemini", logout: "", loggedIn: nil)]),
        // Google
        LibConnector(id: "gmail", name: "Gmail", family: .google, line: String(localized: "lib.gmail", defaultValue: "Search, read, prepare drafts"),
                     ways: [.claudeAI("Gmail")], brand: "#EA4335",
                     asks: [String(localized: "lib.gmail.ask1", defaultValue: "Sum up this morning's emails"),
                            String(localized: "lib.gmail.ask2", defaultValue: "When did Émilien last write to me?")]),
        LibConnector(id: "googledrive", name: "Google Drive", family: .google, line: String(localized: "lib.drive", defaultValue: "Search and read your files"), ways: [.claudeAI("Google Drive")], brand: "#4285F4"),
        LibConnector(id: "googledocs", name: "Google Docs", family: .google, line: String(localized: "lib.docs", defaultValue: "Read and create documents"), ways: [.claudeAI("Google Docs")]),
        LibConnector(id: "googlesheets", name: "Google Sheets", family: .google, line: String(localized: "lib.sheets", defaultValue: "Read and fill spreadsheets"), ways: [.claudeAI("Google Sheets")]),
        LibConnector(id: "googlecalendar", name: "Google Agenda", family: .google, line: String(localized: "lib.gcal", defaultValue: "Your appointments"), ways: [.claudeAI("Google Calendar")]),
        // Commerce
        LibConnector(id: "shopify", name: "Shopify", family: .commerce, line: String(localized: "lib.shopify", defaultValue: "Orders, products, customers"),
                     ways: [.claudeAI("Shopify")], brand: "#5E8E3E",
                     asks: [String(localized: "lib.shopify.ask1", defaultValue: "How many orders yesterday?"),
                            String(localized: "lib.shopify.ask2", defaultValue: "Which product sells best this month?")]),
        LibConnector(id: "klaviyo", name: "Klaviyo", family: .commerce, line: String(localized: "lib.klaviyo", defaultValue: "Campaigns, flows, profiles"),
                     ways: [.claudeAI("Klaviyo"), .keys(["klaviyo-api-key"])], brand: "#9B87F5",
                     asks: [String(localized: "lib.klaviyo.ask1", defaultValue: "How much did Friday's campaign bring in?"),
                            String(localized: "lib.klaviyo.ask2", defaultValue: "Which flows are running right now?")]),
        LibConnector(id: "metaads", name: "Meta Ads", family: .commerce, line: String(localized: "lib.metaads", defaultValue: "Campaigns and spend"),
                     ways: [.claudeAI("Meta Ads"), .keys(["meta-ads-token"])], brand: "#2D88FF",
                     asks: [String(localized: "lib.metaads.ask1", defaultValue: "Which ad has the best ROAS this week?"),
                            String(localized: "lib.metaads.ask2", defaultValue: "How much did I spend yesterday?")]),
        LibConnector(id: "stripe", name: "Stripe", family: .commerce, line: String(localized: "lib.stripe", defaultValue: "Today's sales"),
                     ways: [.cli(bin: "stripe", install: "brew install stripe/stripe-cli/stripe", login: "stripe login", logout: "stripe logout",
                                 loggedIn: home + "/.config/stripe/config.toml"), .keys(["stripe-api-key"])]),
        LibConnector(id: "trendtrack", name: "Trendtrack", family: .commerce, line: String(localized: "lib.trendtrack", defaultValue: "Product and ad watch"), ways: [.claudeAI("Trendtrack")]),
        // Development
        LibConnector(id: "github", name: "GitHub", family: .dev, line: String(localized: "lib.github", defaultValue: "Pull requests and CI"),
                     ways: [.cli(bin: "gh", install: "brew install gh", login: "gh auth login", logout: "gh auth logout",
                                 loggedIn: home + "/.config/gh/hosts.yml"), .mcp("github"), .keys(["github-token"])]),
        LibConnector(id: "vercel", name: "Vercel", family: .dev, line: String(localized: "lib.vercel", defaultValue: "Deployments"),
                     ways: [.cli(bin: "vercel", install: "npm install -g vercel", login: "vercel login", logout: "vercel logout",
                                 loggedIn: home + "/Library/Application Support/com.vercel.cli/auth.json"),
                            .mcp("vercel"), .claudeAI("Vercel"), .keys(["vercel-token"])]),
        LibConnector(id: "supabase", name: "Supabase", family: .dev, line: String(localized: "lib.supabase", defaultValue: "Your databases"),
                     ways: [.cli(bin: "supabase", install: "brew install supabase/tap/supabase", login: "supabase login", logout: "supabase logout", loggedIn: nil),
                            .claudeAI("Supabase")]),
        LibConnector(id: "n8n", name: "n8n", family: .dev, line: String(localized: "lib.n8n", defaultValue: "Your automations"), ways: [.keys(["n8n-url", "n8n-api-key"])]),
        LibConnector(id: "resend", name: "Resend", family: .dev, line: String(localized: "lib.resend", defaultValue: "Transactional emails"), ways: [.keys(["resend-api-key"])]),
        // Web
        LibConnector(id: "firecrawl", name: "Firecrawl", family: .web, line: String(localized: "lib.firecrawl", defaultValue: "Search and read web pages"), ways: [.mcp("firecrawl")]),
        LibConnector(id: "apify", name: "Apify", family: .web, line: String(localized: "lib.apify", defaultValue: "Scraping robots"), ways: [.mcp("apify"), .claudeAI("Apify")]),
        LibConnector(id: "context7", name: "Context7", family: .web, line: String(localized: "lib.context7", defaultValue: "Library docs"), ways: [.mcp("context7"), .claudeAI("Context7")]),
        LibConnector(id: "clarity", name: "Microsoft Clarity", family: .web, line: String(localized: "lib.clarity", defaultValue: "Sessions and heatmaps"),
                     ways: [.mcp("clarity"), .claudeAI("Microsoft Clarity")]),
        // Organisation
        LibConnector(id: "atlas", name: "Atlas", family: .orga, line: String(localized: "lib.atlas", defaultValue: "Your second brain"), ways: [.mcp("atlas"), .claudeAI("Atlas")]),
        LibConnector(id: "notion", name: "Notion", family: .orga, line: String(localized: "lib.notion", defaultValue: "Pages and databases"), ways: [.claudeAI("Notion"), .keys(["notion-api-key"])]),
        LibConnector(id: "calcom", name: "Cal.com", family: .orga, line: String(localized: "lib.calcom", defaultValue: "Bookings"), ways: [.keys(["calcom-api-key"])]),
        LibConnector(id: "bobbydoro", name: "Bobbydoro", family: .orga, line: String(localized: "lib.bobbydoro", defaultValue: "Bobby's timer"), ways: [.builtin]),
        // On the Mac
        LibConnector(id: "mail", name: "Mail", family: .mac, line: String(localized: "lib.mail", defaultValue: "Your Mac's mailboxes"), ways: [.app("/System/Applications/Mail.app")]),
        LibConnector(id: "calendar", name: String(localized: "lib.calendar.name", defaultValue: "Calendar"), family: .mac,
                     line: String(localized: "lib.calendar", defaultValue: "Your Mac's calendars"), ways: [.permission(.calendar)]),
        LibConnector(id: "contacts", name: String(localized: "lib.contacts.name", defaultValue: "Contacts"), family: .mac,
                     line: String(localized: "lib.contacts", defaultValue: "Find an address"), ways: [.permission(.contacts)]),
        LibConnector(id: "spotify", name: "Spotify", family: .mac, line: String(localized: "lib.spotify", defaultValue: "Your music"), ways: [.app("/Applications/Spotify.app")]),
        // Messages
        LibConnector(id: "whatsapp", name: "WhatsApp", family: .msg, line: String(localized: "lib.whatsapp", defaultValue: "Read and reply"), ways: [.keys(["whatsapp-url", "whatsapp-api-key"])]),
        LibConnector(id: "slack", name: "Slack", family: .msg, line: String(localized: "lib.slack", defaultValue: "Your channels"), ways: [.claudeAI("Slack")]),
        // Finance
        LibConnector(id: "crypto", name: "Crypto", family: .fin, line: String(localized: "lib.crypto", defaultValue: "Your portfolio"),
                     ways: [.keys(["portfolio-coinbase-key", "portfolio-coinbase-secret"])]),
    ]

    static let picks = ["shopify", "metaads", "gmail", "googledrive"]
}

// MARK: - What is connected, found on its own

@MainActor
final class ConnectorLibrary: ObservableObject {
    static let shared = ConnectorLibrary()
    @Published private(set) var states: [String: LibState] = [:]

    func state(_ c: LibConnector) -> LibState { states[c.id] ?? .add }

    /// Cheap (a few file reads): run when the page opens and every few seconds while it's open.
    func refresh() {
        let claude = Dictionary(ConnectorScan.shared.claude.map { ($0.name.lowercased(), $0.connected) }, uniquingKeysWith: { $0 || $1 })
        let mcp = Self.localMCP()
        var next: [String: LibState] = [:]
        for c in LibConnector.all {
            let local = c.ways.contains { way in
                switch way {
                case .builtin: return c.id != "qwen" || LocalBrain.modelReady
                case .claudeAI: return false
                case let .cli(bin, _, _, _, loggedIn):
                    guard let loggedIn else {
                        // Claude, Codex, Gemini: installed means usable (they sign in on first run).
                        if let sub = SubscriptionCLI(rawValue: bin) { return CLILocator.shared.isInstalled(sub) }
                        return false
                    }
                    return FileManager.default.fileExists(atPath: loggedIn)
                case let .mcp(name): return mcp.contains(name.lowercased())
                case let .keys(keys): return keys.allSatisfy { !(KeychainStore.shared.get($0) ?? "").isEmpty }
                case let .permission(p): return p.granted == true
                case let .app(path): return FileManager.default.fileExists(atPath: path)
                }
            }
            let via = c.claudeName.map { claude[$0.lowercased()] == true } ?? false
            next[c.id] = local ? .on : via ? .viaClaude : .add
        }
        if next != states {
            states = next
            // Kept for the prompts, which are built off the main actor.
            UserDefaults.standard.set(LibConnector.all.filter { next[$0.id] != .add }.map(\.id), forKey: "lib.connected")
        }
    }

    /// The MCP servers set up on this Mac, for Claude Code and Codex.
    nonisolated static func localMCP() -> Set<String> {
        var names = Set<String>()
        let home = NSHomeDirectory()
        if let data = FileManager.default.contents(atPath: home + "/.claude.json"),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let servers = json["mcpServers"] as? [String: Any] { names.formUnion(servers.keys.map { $0.lowercased() }) }
            let projects = json["projects"] as? [String: Any] ?? [:]
            for case let project as [String: Any] in projects.values {
                if let servers = project["mcpServers"] as? [String: Any] { names.formUnion(servers.keys.map { $0.lowercased() }) }
            }
        }
        if let toml = try? String(contentsOfFile: home + "/.codex/config.toml", encoding: .utf8) {
            for line in toml.split(separator: "\n") where line.hasPrefix("[mcp_servers.") {
                let name = line.dropFirst("[mcp_servers.".count).prefix { $0 != "]" && $0 != "." }
                names.insert(name.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "\"")))
            }
        }
        return names
    }

    // MARK: Actions

    /// Opens Terminal with the command: the user signs in himself, in his browser (Bobby never sees a password).
    func runInTerminal(_ command: String, id: String) {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("fr.damien.bobby", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("brancher-\(id).command")
        let script = "#!/bin/zsh -l\nclear\n\(command)\necho\necho 'C’est fait : tu peux fermer cette fenêtre et revenir dans Bobby.'\n"
        do {
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            NSWorkspace.shared.open(file)
        } catch {
            NSLog("[Library] couldn't write \(file.path): \(error)")
        }
    }

    func connectCLI(_ c: LibConnector) {
        guard let cli = c.cli else { return }
        runInTerminal("command -v \(cli.bin) >/dev/null || \(cli.install)\n\(cli.login)", id: c.id)
    }

    func disconnect(_ c: LibConnector) {
        switch state(c) {
        case .viaClaude: Self.openClaudeConnectors()
        case .add: break
        case .on:
            if !c.keys.isEmpty, c.keys.allSatisfy({ KeychainStore.shared.get($0) != nil }) {
                c.keys.forEach { KeychainStore.shared.remove($0) }
            } else if let cli = c.cli, !cli.logout.isEmpty {
                runInTerminal(cli.logout, id: c.id)
            } else if let p = c.permission {
                p.openSettings()
            }
        }
        refresh()
    }

    static func openClaudeConnectors() {
        if let url = URL(string: "https://claude.ai/settings/connectors") { NSWorkspace.shared.open(url) }
    }

    // MARK: What Bobby may do with each one

    nonisolated static func readOnly(_ id: String) -> Bool { UserDefaults.standard.object(forKey: "lib.\(id).readOnly") as? Bool ?? true }
    nonisolated static func drafts(_ id: String) -> Bool { UserDefaults.standard.bool(forKey: "lib.\(id).drafts") }

    /// Told to every AI with the profile: what it may write, connector by connector.
    nonisolated static var promptBlock: String {
        let ids = Set(UserDefaults.standard.stringArray(forKey: "lib.connected") ?? [])
        let on = LibConnector.all.filter { ids.contains($0.id) }
        guard !on.isEmpty else { return "" }
        let ro = on.filter { readOnly($0.id) && !drafts($0.id) }.map(\.name)
        var lines = ["Outils branchés : " + on.map(\.name).joined(separator: ", ") + "."]
        if !ro.isEmpty { lines.append("En lecture seule (ne rien créer, modifier ni envoyer) : " + ro.joined(separator: ", ") + ".") }
        let wr = on.filter { !readOnly($0.id) }.map(\.name)
        let dr = on.filter { readOnly($0.id) && drafts($0.id) }.map(\.name)
        if !dr.isEmpty { lines.append("Brouillons autorisés, jamais d'envoi sans accord : " + dr.joined(separator: ", ") + ".") }
        if !wr.isEmpty { lines.append("Écriture autorisée (créer et modifier des docs, fichiers, brouillons ; jamais envoyer, partager ni supprimer) : " + wr.joined(separator: ", ") + ".") }
        return "\n" + lines.joined(separator: "\n")
    }
}

// MARK: - Logos

struct LibLogo: View {
    let connector: LibConnector
    var size: CGFloat = 40
    var tick = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            content
                .frame(width: size, height: size)
            if tick {
                Circle().fill(LibColor.mint).frame(width: size * 0.4, height: size * 0.4)
                    .overlay(Circle().strokeBorder(Color.black, lineWidth: 2))
                    .offset(x: size * 0.1, y: size * 0.1)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        if let icon = appIcon {
            Image(nsImage: icon).resizable().interpolation(.high)
        } else if let image = Self.image(connector.id) {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Color.white)
                .overlay(Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(size * 0.2))
        } else if connector.id == "bobbydoro" || connector.id == "qwen" {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(LibColor.sky2)
                .overlay(HubBobby(size: size * 0.55))
        } else {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(LibColor.sky2)
                .overlay(Text(verbatim: String(connector.name.prefix(1))).font(.system(size: size * 0.42, weight: .bold, design: .rounded)))
        }
    }

    private var appIcon: NSImage? {
        for w in connector.ways {
            if case let .app(path) = w, FileManager.default.fileExists(atPath: path) { return NSWorkspace.shared.icon(forFile: path) }
            if case let .permission(p) = w {
                let path = p == .calendar ? "/System/Applications/Calendar.app" : "/System/Applications/Contacts.app"
                return NSWorkspace.shared.icon(forFile: path)
            }
        }
        return nil
    }

    @MainActor private static var cache: [String: NSImage] = [:]
    @MainActor static func image(_ id: String) -> NSImage? {
        if let i = cache[id] { return i }
        guard let url = Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "ConnectorLogos"),
              let i = NSImage(contentsOf: url) else { return nil }
        cache[id] = i
        return i
    }
}

enum LibColor {
    static let sky = Color(hex: "#0E1118")
    static let sky2 = Color(hex: "#151A24")
    static let hair = Color(hex: "#232A37")
    static let ink = Color(hex: "#F4F3F7")
    static let mist = Color(hex: "#9AA0AE")
    static let fog = Color(hex: "#8C92A2")
    static let coral = Color(hex: "#FF7A6B")
    static let mint = Color(hex: "#43CFA0")
    static let blue = Color(hex: "#5AB8FF")
}
#endif
