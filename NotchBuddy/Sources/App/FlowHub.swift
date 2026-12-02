#if !APPSTORE
import AppKit
import Carbon
import SwiftUI

/// The pages of the Bobby window: Flow (the dictation, the Notetaker) and the notch's settings.
enum HubPage: String, CaseIterable, Identifiable {
    case dictation, notes, insights, dictionary, snippets, styles, settings
    case room, general, profile, models, pills, agents, chat, integrations, voice, shortcuts, permissions, connectors, skills
    case mailOverview, mailRules, mailBanned, mailVIP
    case home, workspace, appearance

    var id: String { rawValue }

    static let flowPages: [HubPage] = [.dictation, .notes, .insights, .dictionary, .snippets, .styles, .settings]
    static let notchPages: [HubPage] = [.room, .general, .profile, .permissions, .connectors, .models, .pills, .agents, .chat, .integrations, .voice, .shortcuts]
    static let mailPages: [HubPage] = [.mailOverview, .mailRules, .mailBanned, .mailVIP]

    /// The section of Settings this page shows, for the notch's pages.
    var settingsSection: String? {
        switch self {
        case .general:      return "general"
        case .pills:        return "activepills"
        case .agents:       return "agents"
        case .chat:         return "chat"
        case .integrations: return "integrations"
        case .voice:        return "voice"
        case .shortcuts:    return "shortcuts"
        default:            return nil
        }
    }

    /// The page showing a section of Settings ("chat", "voice"…).
    static func forSettings(_ section: String) -> HubPage {
        notchPages.first { $0.settingsSection == section } ?? .general
    }

    var title: String {
        switch self {
        case .room:         return String(localized: "room.title")
        case .general:      return String(localized: "hub.tab.behaviour", defaultValue: "Behaviour")
        case .pills:        return String(localized: "hub.tab.pills", defaultValue: "Pills")
        case .agents:       return String(localized: "Agents")
        case .chat:         return String(localized: "Chat")
        case .integrations: return String(localized: "Integrations")
        case .voice:        return String(localized: "Voice")
        case .shortcuts:    return String(localized: "Shortcuts")
        case .permissions:  return String(localized: "perm.title", defaultValue: "Permissions")
        case .connectors:   return String(localized: "conn.title", defaultValue: "Connectors")
        case .skills:       return String(localized: "skills.title", defaultValue: "Skills")
        case .profile:      return String(localized: "profile.title", defaultValue: "Profile")
        case .models:       return String(localized: "models.title", defaultValue: "Models")
        case .dictation:  return String(localized: "hub.page.dictation")
        case .notes:      return String(localized: "hub.page.notes")
        case .insights:   return String(localized: "hub.page.insights")
        case .dictionary: return String(localized: "hub.page.dictionary")
        case .snippets:   return String(localized: "hub.page.snippets")
        case .styles:     return String(localized: "hub.page.styles")
        case .settings:   return String(localized: "hub.page.settings")
        case .mailOverview: return String(localized: "hub.mail.overview")
        case .mailRules:    return String(localized: "hub.mail.rules")
        case .mailBanned:   return String(localized: "hub.mail.banned")
        case .mailVIP:      return String(localized: "hub.mail.vip")
        case .home:         return String(localized: "hub.nav.home", defaultValue: "Home")
        case .appearance:   return String(localized: "hub.tab.appearance", defaultValue: "Appearance")
        case .workspace:    return String(localized: "hub.nav.workspace", defaultValue: "Workspace")
        }
    }

    var symbol: String {
        switch self {
        case .home:       return "house"
        case .appearance: return "paintpalette"
        case .workspace:  return "person.3"
        case .dictation:  return "mic"
        case .notes:      return "record.circle"
        case .insights:   return "chart.bar"
        case .dictionary: return "book.closed"
        case .snippets:   return "bolt"
        case .styles:     return "textformat"
        case .settings:   return "slider.horizontal.3"
        case .room:         return "door.left.hand.open"
        case .general:      return "gearshape"
        case .pills:        return "square.grid.2x2"
        case .agents:       return "terminal"
        case .chat:         return "bubble.left.and.bubble.right"
        case .integrations: return "puzzlepiece.extension"
        case .voice:        return "waveform"
        case .shortcuts:    return "keyboard"
        case .permissions:  return "lock.shield"
        case .connectors:   return "link"
        case .skills:       return "book"
        case .profile:      return "person.crop.circle"
        case .models:       return "cpu"
        case .mailOverview: return "tray"
        case .mailRules:    return "line.3.horizontal.decrease"
        case .mailBanned:   return "nosign"
        case .mailVIP:      return "star"
        }
    }
}

/// The colors of the Bobby Flow window: the island's dark, with Bobby's orange; or its light look
/// (Mode clair, the sun/moon switch by the name).
enum HubTheme {
    /// The light look is on (the switch at the top of the sidebar).
    static let lightKey = "hub.light"

    /// OLED black: the window and the sidebar.
    static let window = Color.hub("#000000", "#EFEEEA")
    static let sidebar = window
    /// The big card on the right, where the pages are.
    static let panel = Color.hub("#0E0F11", "#F7F6F3")
    static let card = Color.hub("#18191C", "#FFFFFF")
    static let field = Color.hub("#1F2024", "#EEEFF2")
    /// White on the dark look, black on the light one: hovers, hairlines, selections.
    static let ink = Color.hub("#FFFFFF", "#000000")
    static let line = ink.opacity(0.07)
    static let text = Color.hub("#F5F6F8", "#16181D")
    static let body = Color.hub("#E1E3E6", "#2A2E36")
    static let soft = Color.hub("#B7BBC2", "#4A505C")
    static let secondary = Color.hub("#8E939C", "#5F6573")
    static let muted = Color.hub("#6B7079", "#7C8290")
    static let accent = Color.hub("#FB923C", "#EA7317")
    static let onAccent = Color(hex: "#170C04")
    static let green = Color.hub("#34D399", "#0F9F72")
    static let red = Color.hub("#FF453A", "#E0342B")
    /// One color per person in a call: you first, then the others.
    static let speakers: [Color] = ["#3B9EFF", "#34D399", "#A78BFA", "#F7B32B", "#F472B6", "#22D3EE"].map { Color(hex: $0) }

    static func speaker(_ index: Int) -> Color { speakers[max(0, index) % speakers.count] }
}

extension Color {
    /// A bright colour used for text or icons: as is on the dark look, darkened on the light one
    /// so it still reads on white.
    static func hubInk(_ hex: String) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = NSColor(Color(hex: hex))
            guard appearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua else { return c }
            return c.blended(withFraction: 0.38, of: .black) ?? c
        })
    }

    /// A colour of the Bobby window: one for its dark look, one for its light look.
    static func hub(_ dark: String, _ light: String) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor(Color(hex: appearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua ? light : dark))
        })
    }
}

private struct HubPageKey: EnvironmentKey {
    static let defaultValue: HubPage = .dictation
}

extension EnvironmentValues {
    /// The page shown, for the colour and the Bobbys of its top band.
    var hubPage: HubPage {
        get { self[HubPageKey.self] }
        set { self[HubPageKey.self] = newValue }
    }
}

extension HubPage {
    /// The line under the title of the notch's pages.
    static func notchSubtitle(_ page: HubPage) -> String? {
        switch page {
        case .general:      return String(localized: "hub.notch.general")
        case .pills:        return String(localized: "hub.notch.pills")
        case .agents:       return String(localized: "hub.notch.agents")
        case .chat:         return String(localized: "hub.notch.chat")
        case .integrations: return String(localized: "hub.notch.integrations")
        case .voice:        return String(localized: "hub.notch.voice")
        case .shortcuts:    return String(localized: "hub.notch.shortcuts")
        default:            return nil
        }
    }
}

/// A line of the sidebar: one page, or several shown as tabs at the top of the page.
struct HubEntry: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let pages: [HubPage]
}

/// The sidebar, by how often things are used: every day first, set-once things under Settings.
enum HubNav {
    static let home = HubEntry(id: "home", title: HubPage.home.title, symbol: "house", pages: [.home])
    static let daily: [HubEntry] = [
        HubEntry(id: "dictation", title: HubPage.dictation.title, symbol: "mic", pages: [.dictation, .insights]),
        HubEntry(id: "meetings", title: HubPage.notes.title, symbol: "record.circle", pages: [.notes]),
        HubEntry(id: "agents", title: String(localized: "Agents"), symbol: "person.3", pages: [.workspace, .agents]),
        HubEntry(id: "connectors", title: HubPage.connectors.title, symbol: "link", pages: [.connectors, .skills, .chat]),
        HubEntry(id: "mail", title: String(localized: "hub.nav.mail", defaultValue: "Mailbox"), symbol: "tray",
                 pages: [.mailOverview, .mailRules, .mailVIP, .mailBanned]),
    ]
    static let custom: [HubEntry] = [
        HubEntry(id: "notch", title: String(localized: "hub.nav.notch", defaultValue: "Notch"), symbol: "macbook", pages: [.pills, .appearance, .general]),
    ]
    static let settings: [HubEntry] = [
        HubEntry(id: "profile", title: HubPage.profile.title, symbol: "person.crop.circle", pages: [.profile]),
        HubEntry(id: "voicekeys", title: String(localized: "hub.nav.voicekeys", defaultValue: "Voice and keys"), symbol: "keyboard",
                 pages: [.shortcuts, .settings, .voice]),
        HubEntry(id: "writing", title: String(localized: "hub.nav.writing", defaultValue: "Writing"), symbol: "pencil",
                 pages: [.dictionary, .snippets, .styles]),
        HubEntry(id: "models", title: HubPage.models.title, symbol: "cpu", pages: [.models]),
        HubEntry(id: "permissions", title: HubPage.permissions.title, symbol: "lock.shield", pages: [.permissions]),
    ]

    static func entry(for page: HubPage) -> HubEntry? {
        ([home] + daily + custom + settings).first { $0.pages.contains(page) }
    }

    /// A page's name as a tab of its line.
    static func tabTitle(_ page: HubPage) -> String {
        switch page {
        case .dictation:    return String(localized: "hub.tab.history", defaultValue: "History")
        case .insights:     return String(localized: "hub.tab.stats", defaultValue: "Statistics")
        case .workspace:    return String(localized: "hub.nav.workspace", defaultValue: "Workspace")
        case .agents:       return String(localized: "hub.tab.myagents", defaultValue: "My agents")
        case .connectors:   return String(localized: "hub.tab.library", defaultValue: "Library")
        case .chat:         return String(localized: "hub.tab.ai", defaultValue: "AI and keys")
        case .mailOverview: return String(localized: "hub.tab.follow", defaultValue: "Overview")
        case .mailRules:    return String(localized: "hub.tab.rules", defaultValue: "Rules")
        case .pills:        return String(localized: "hub.tab.pills", defaultValue: "Pills")
        case .general:      return String(localized: "hub.tab.behaviour", defaultValue: "Behaviour")
        case .shortcuts:    return String(localized: "hub.tab.keys", defaultValue: "Keys")
        case .settings:     return String(localized: "hub.tab.dictation", defaultValue: "Dictation")
        default:            return page.title
        }
    }
}

@MainActor
final class HubRouter: ObservableObject {
    @Published var page: HubPage = .home
}

/// Opens the Bobby Flow window: the history of the dictations, the Notetaker, the numbers, the
/// dictionary, the snippets, the styles and the settings of the dictation.
@MainActor
final class FlowHubController {
    static let shared = FlowHubController()
    let router = HubRouter()
    let windowState = HubWindowState()
    private var window: NSWindow?

    static let showInDockKey = "bobbyShowInDock"
    static let openAtLaunchKey = "bobbyOpenAtLaunch"

    /// Bobby in the Dock, like a regular app (on by default in the GitHub build).
    static var showInDock: Bool {
        get { UserDefaults.standard.object(forKey: showInDockKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: showInDockKey)
            NSApp.setActivationPolicy(newValue ? .regular : .accessory)
            if newValue { NSApp.activate(ignoringOtherApps: true) }
        }
    }

    /// The window opens when Bobby is opened by hand (never at login).
    static var openAtLaunch: Bool {
        get { UserDefaults.standard.object(forKey: openAtLaunchKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: openAtLaunchKey) }
    }

    /// Whether macOS opened Bobby at login, rather than you from the Finder, the Dock or Spotlight.
    static func launchedAtLogin() -> Bool {
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) {
            return true
        }
        // A login item started by launchd may come without that flag: the first minutes after
        // the Mac starts count as a login.
        return ProcessInfo.processInfo.systemUptime < 180
    }

    /// Puts the window in its dark or light look (Mode clair).
    func refreshLook() { if let window { Self.applyLook(window) } }

    static func applyLook(_ win: NSWindow) {
        let light = UserDefaults.standard.bool(forKey: HubTheme.lightKey)
        win.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
        win.backgroundColor = light ? NSColor(Color(hex: "#EFEEEA")) : .black
    }

    func show(_ page: HubPage? = nil) {
        if let page { router.page = page }
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                           backing: .buffered, defer: false)
        win.title = "Bobby"
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        Self.applyLook(win)
        win.contentView = NSHostingView(rootView: FlowHubView(router: router, windowState: windowState))
        windowState.watch(win)
        win.contentMinSize = NSSize(width: 940, height: 600)
        win.isReleasedWhenClosed = false
        win.setFrameAutosaveName("BobbyFlowWindow")
        if !win.setFrameUsingName("BobbyFlowWindow") { win.center() }
        window = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct FlowHubView: View {
    @ObservedObject var router: HubRouter
    @ObservedObject var windowState: HubWindowState
    @AppStorage(HubTheme.lightKey) private var light = false

    var body: some View {
        HStack(spacing: 0) {
            HubSidebar(router: router)
            // The pages sit in one big card, like Wispr Flow's window.
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .topTrailing) {
                    if let entry = HubNav.entry(for: router.page), entry.pages.count > 1 {
                        HubTabs(entry: entry, router: router).padding(.top, 34).padding(.trailing, 44)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(HubTheme.panel)
                )
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(HubTheme.ink.opacity(0.07)))
                .padding(.top, 10)
                .padding(.bottom, 10)
                .padding(.trailing, 10)
        }
        .background(HubTheme.window)
        .foregroundColor(HubTheme.text)
        .preferredColorScheme(light ? .light : .dark)
        .tint(HubTheme.accent)
        .environment(\.hubVisible, windowState.visible)
        .environment(\.hubPage, router.page)
    }

    @ViewBuilder private var page: some View {
        switch router.page {
        case .dictation:  HubHomePage(router: router)
        case .notes:      HubNotesPage()
        case .insights:   HubInsightsPage()
        case .dictionary: HubDictionaryPage()
        case .snippets:   HubSnippetsPage()
        case .styles:     HubStylesPage(router: router)
        case .settings:   HubSettingsPage()
        case .permissions: HubPermissionsPage()
        case .connectors:  ConnectorLibraryPage()
        case .skills:      HubSkillsPage()
        case .profile:     HubProfilePage()
        case .models:      HubModelsPage()
        case .room:       HubRoomPage(router: router)
        case .mailOverview: HubMailOverviewPage()
        case .mailRules:    HubMailRulesPage()
        case .mailBanned:   HubMailBannedPage()
        case .mailVIP:      HubMailVIPPage()
        case .home:         HubDashboardPage(router: router)
        case .appearance:   HubAppearancePage()
        case .workspace:    HubWorkspacePage()
        default:
            if let section = router.page.settingsSection {
                VStack(alignment: .leading, spacing: 0) {
                    HubHero(page: router.page, title: router.page.title, subtitle: HubPage.notchSubtitle(router.page))
                        .padding(.horizontal, 28)
                        .padding(.top, 24)
                    SettingsView(embeddedSection: section)
                        .id(section)
                }
            }
        }
    }
}

// MARK: - Sidebar

/// Mode clair: a small moon/sun switch by Bobby's name.
private struct HubLookSwitch: View {
    @AppStorage(HubTheme.lightKey) private var light = false

    var body: some View {
        Button {
            light.toggle()
            FlowHubController.shared.refreshLook()
        } label: {
            ZStack(alignment: light ? .trailing : .leading) {
                Capsule().fill(HubTheme.field).overlay(Capsule().strokeBorder(HubTheme.line))
                HStack {
                    Image(systemName: "moon.fill")
                    Spacer(minLength: 0)
                    Image(systemName: "sun.max.fill")
                }
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(HubTheme.muted)
                .padding(.horizontal, 6)
                Circle().fill(HubTheme.card).shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    .frame(width: 18, height: 18).padding(2)
                    .overlay(Image(systemName: light ? "sun.max.fill" : "moon.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(light ? HubTheme.accent : HubTheme.soft))
            }
            .frame(width: 46, height: 22)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: light)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "hub.look.light", defaultValue: "Light mode"))
        .accessibilityValue(light ? "1" : "0")
        .help(String(localized: "hub.look.light", defaultValue: "Light mode"))
    }
}

private struct HubSidebar: View {
    @ObservedObject var router: HubRouter
    @AppStorage("hub.settingsOpen") private var settingsOpen = false
    @ObservedObject private var flow = FlowDictation.shared
    @ObservedObject private var search = SettingsSearch.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                // The scene draws Bobby a little below its middle (room for his
                // hops and hats): lifted so his body lines up with the name.
                HubLiveBobby(size: 28)
                    .offset(y: -4)
                Text(verbatim: "Bobby")
                    .font(.system(size: 18, weight: .bold))
                Spacer(minLength: 0)
                HubLookSwitch()
            }
            .padding(.horizontal, 8)
            // Halfway between the window's buttons and "FLOW".
            .padding(.top, 25)
            .padding(.bottom, 16)

            HubSearchField()
                .padding(.bottom, 14)

            ScrollView {
                if !search.query.trimmingCharacters(in: .whitespaces).isEmpty {
                    HubSearchResults(router: router)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        HubEntryRow(entry: HubNav.home, router: router)
                        HubSidebarHeader(text: String(localized: "hub.section.daily", defaultValue: "Every day")).padding(.top, 14)
                        ForEach(HubNav.daily) { HubEntryRow(entry: $0, router: router) }
                        HubSidebarHeader(text: String(localized: "hub.section.custom", defaultValue: "Make it yours")).padding(.top, 14)
                        ForEach(HubNav.custom) { HubEntryRow(entry: $0, router: router) }
                        // Set-once things: folded under Settings.
                        HubSettingsToggle(open: $settingsOpen).padding(.top, 14)
                        if settingsOpen || HubNav.settings.contains(where: { $0.pages.contains(router.page) }) {
                            ForEach(HubNav.settings) { HubEntryRow(entry: $0, router: router, indent: true) }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            status
                .padding(.top, 8)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(width: 228)
        .frame(maxHeight: .infinity)
        .background(HubTheme.sidebar)
    }

    @ViewBuilder private var status: some View {
        let ready = flow.isEnabled && flow.trusted
        Button { router.page = .settings } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(ready ? HubTheme.green : (flow.isEnabled ? HubTheme.accent : HubTheme.muted))
                    .frame(width: 7, height: 7)
                Text(ready ? String(format: String(localized: "hub.status-ready %@"), flow.key.label)
                     : (flow.isEnabled ? String(localized: "hub.status-access") : String(localized: "hub.status-off")))
                    .font(.system(size: 12))
                    .foregroundColor(HubTheme.soft)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(HubTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(HubTheme.ink.opacity(0.06)))
        }
        .buttonStyle(.plain)
    }
}

/// "FLOW", "NOTCH": the small capitals above a group of pages.
private struct HubSidebarHeader: View {
    let text: String

    var body: some View {
        Text(text.uppercased(with: .current))
            .font(.system(size: 10.5, weight: .bold))
            .tracking(1.2)
            .foregroundColor(HubTheme.muted)
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
    }
}

/// One line of the sidebar; selected when its page (or one of its tabs) is shown.
private struct HubEntryRow: View {
    let entry: HubEntry
    @ObservedObject var router: HubRouter
    var indent = false
    @State private var hover = false

    var body: some View {
        let selected = entry.pages.contains(router.page)
        Button { if !selected { router.page = entry.pages[0] } } label: {
            HStack(spacing: 10) {
                Image(systemName: entry.symbol).font(.system(size: indent ? 13 : 14, weight: .medium)).frame(width: 20)
                Text(entry.title).font(.system(size: indent ? 13.5 : 14, weight: selected ? .semibold : .regular))
                Spacer(minLength: 0)
            }
            .foregroundColor(selected ? HubTheme.text : HubTheme.soft)
            .padding(.leading, indent ? 22 : 10).padding(.trailing, 10)
            .frame(height: indent ? 30 : 32)
            .background(RoundedRectangle(cornerRadius: 9).fill(HubTheme.ink.opacity(selected ? 0.08 : (hover ? 0.04 : 0))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// "Settings ›": opens and folds the set-once pages.
private struct HubSettingsToggle: View {
    @Binding var open: Bool
    @State private var hover = false

    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.18)) { open.toggle() } } label: {
            HStack(spacing: 10) {
                Image(systemName: "gearshape").font(.system(size: 14, weight: .medium)).frame(width: 20)
                Text(String(localized: "hub.nav.settings", defaultValue: "Settings")).font(.system(size: 14))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    .rotationEffect(.degrees(open ? 90 : 0)).foregroundColor(HubTheme.muted)
            }
            .foregroundColor(HubTheme.soft)
            .padding(.horizontal, 10).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 9).fill(HubTheme.ink.opacity(hover ? 0.04 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityValue(open ? String(localized: "hub.open", defaultValue: "Open") : String(localized: "hub.closed", defaultValue: "Closed"))
    }
}

/// The tabs of a line that groups several pages: pills, the shown one filled.
struct HubTabs: View {
    let entry: HubEntry
    @ObservedObject var router: HubRouter

    var body: some View {
        HStack(spacing: 4) {
            ForEach(entry.pages) { page in
                let on = router.page == page
                Button { router.page = page } label: {
                    Text(HubNav.tabTitle(page))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(on ? HubTheme.panel : HubTheme.body)
                        .padding(.horizontal, 12).frame(height: 28)
                        .background(Capsule().fill(on ? HubTheme.text : Color.clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(.ultraThinMaterial))
        .overlay(Capsule().strokeBorder(HubTheme.ink.opacity(0.1)))
    }
}

private struct HubSidebarItem: View {
    let page: HubPage
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: page.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 20)
                Text(page.title)
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                Spacer(minLength: 0)
            }
            .foregroundColor(selected ? HubTheme.text : HubTheme.soft)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 9)
                .fill(HubTheme.ink.opacity(selected ? 0.08 : (hover ? 0.04 : 0))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Shared pieces

/// Bobby as a small logo: the white body and its two eyes.
struct HubBobby: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.33, style: .continuous)
                .fill(LinearGradient(colors: [.white, Color(hex: "#C9CBD1")], startPoint: .top, endPoint: .bottom))
            HStack(spacing: size * 0.2) {
                Capsule().fill(Color(hex: "#1A1412")).frame(width: size * 0.11, height: size * 0.22)
                Capsule().fill(Color(hex: "#1A1412")).frame(width: size * 0.11, height: size * 0.22)
            }
        }
        .frame(width: size, height: size * 0.72)
    }
}

/// A page: its title, an optional line under it, and the content, scrolling.
struct HubPageScaffold<Trailing: View, Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    @Environment(\.hubPage) private var page

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HubHero(page: page, title: title, subtitle: subtitle, trailing: trailing)
                    content()
                }
                .padding(.horizontal, 28)
                .padding(.top, 24)
                .padding(.bottom, 28)
                .frame(maxWidth: 1100, alignment: .leading)
            }
            .scrollIndicators(.automatic)
            .settingsSearchScroll(proxy)
        }
    }
}

extension HubPageScaffold where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = { EmptyView() }
        self.content = content
    }
}

/// A dark rounded card.
struct HubCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HubTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HubTheme.line))
    }
}

/// "AUJOURD'HUI": the small capitals above a list.
struct HubLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        // Sentence case, like the cards' titles (the small capitals looked like another app).
        Text(text)
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundColor(HubTheme.text)
            .padding(.leading, 4)
    }
}

/// A row of a settings card: the label on the left, the control on the right.
struct HubRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13.5, weight: .medium))
                if let detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundColor(HubTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.vertical, 2)
    }
}

struct HubDivider: View {
    var body: some View { Rectangle().fill(HubTheme.ink.opacity(0.06)).frame(height: 1) }
}

/// Orange (primary) or dark (secondary) button.
struct HubButtonStyle: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: primary ? .bold : .semibold))
            .foregroundColor(primary ? HubTheme.onAccent : HubTheme.text)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(primary ? HubTheme.accent : HubTheme.field))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(primary ? Color.clear : HubTheme.ink.opacity(0.1)))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// A small square icon button (copy, delete).
struct HubIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(hover ? HubTheme.text : HubTheme.soft)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(HubTheme.ink.opacity(hover ? 0.1 : 0.05)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hover = $0 }
    }
}

/// A text field drawn like the rest of the window.
struct HubField: View {
    let placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void = {}

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(HubTheme.field))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HubTheme.ink.opacity(0.1)))
            .onSubmit(onSubmit)
    }
}

/// Lays its children out in rows, wrapping to the next row when one is full (the dictionary's words).
struct HubWrap: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

extension NSPasteboard {
    /// Copies plain text, as the copy buttons of the window do.
    @MainActor static func copyText(_ text: String) {
        general.clearContents()
        general.setString(text, forType: .string)
    }
}
#endif
