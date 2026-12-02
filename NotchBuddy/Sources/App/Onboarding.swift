#if !APPSTORE
import AppKit
import SwiftUI

// MARK: - The user's profile (design-src/settings/accueil-profil.html)
//
// Who the user is, read by all of Bobby's AIs (fn, call, sub-agents, my agents, prompts for Claude):
// they call him by his first name and understand his requests the first time. A small JSON file in
// Bobby's folder; it only leaves with his questions, to the AIs he already uses.

struct UserProfile: Codable, Equatable {
    var name = ""
    var about = ""
    var style = ""
}

@MainActor
final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()
    @Published var profile = UserProfile() { didSet { if profile != oldValue { save() } } }

    private static var file: URL { HookServer.supportDir.appendingPathComponent("profile.json") }

    private init() {
        if let data = try? Data(contentsOf: Self.file), let p = try? JSONDecoder().decode(UserProfile.self, from: data) {
            profile = p
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(profile) { try? data.write(to: Self.file, options: .atomic) }
    }

    /// What every system prompt gets about the user ("" when the profile is empty).
    static var promptBlock: String {
        let p = shared.profile
        var lines: [String] = []
        let name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { lines.append("L'utilisateur s'appelle \(name) : appelle-le par son prénom.") }
        let about = p.about.trimmingCharacters(in: .whitespacesAndNewlines)
        if !about.isEmpty { lines.append("Ce qu'il fait : \(about)") }
        let style = p.style.trimmingCharacters(in: .whitespacesAndNewlines)
        if !style.isEmpty { lines.append("Comment lui répondre : \(style)") }
        let tools = ConnectorLibrary.promptBlock
        return lines.isEmpty && tools.isEmpty ? "" : "\n\n" + lines.joined(separator: "\n") + tools
    }

    /// The first name, or a neutral word.
    static var firstName: String {
        let n = shared.profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "l'utilisateur" : n
    }

    /// A .md or .txt file fills "what you do".
    func importAbout() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .init(filenameExtension: "md") ?? .plainText]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        profile.about = String(text.prefix(4000))
    }
}

// MARK: - Settings → Profile

struct ProfileFields: View {
    @ObservedObject private var store = ProfileStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            field(String(localized: "profile.name", defaultValue: "Your first name")) {
                TextField("", text: $store.profile.name).textFieldStyle(.roundedBorder)
            }
            field(String(localized: "profile.about", defaultValue: "What you do")) {
                TextEditor(text: $store.profile.about).font(.system(size: 12.5)).frame(height: 96)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                HStack {
                    Text("profile.about-hint", tableName: "Localizable").font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "profile.import", defaultValue: "Import from a file…")) { store.importAbout() }
                        .controlSize(.small)
                }
            }
            field(String(localized: "profile.style", defaultValue: "How I answer you")) {
                TextField("", text: $store.profile.style,
                          prompt: Text("profile.style-hint", tableName: "Localizable")).textFieldStyle(.roundedBorder)
            }
        }
    }

    private func field<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            content()
        }
    }
}

struct HubProfilePage: View {
    @ObservedObject private var store = ProfileStore.shared

    /// Ready-made ways to answer: ticking one adds its words to "how I answer you".
    private let styles = ["En français", "Cash et direct", "Réponses courtes", "Tutoiement", "Avec des exemples", "In English"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HubHero(page: .profile, title: String(localized: "profile.title", defaultValue: "Profile"),
                        subtitle: String(localized: "profile.subtitle", defaultValue: "Read by all of Bobby's AIs: they call you by your first name and know what you do."))

                // Who you are
                HStack(spacing: 16) {
                    Text(verbatim: String(store.profile.name.prefix(1)).uppercased())
                        .font(.system(size: 26, weight: .bold)).foregroundColor(.white)
                        .frame(width: 62, height: 62)
                        .background(Circle().fill(LinearGradient(colors: [Color(hex: "#FF7A6B"), Color(hex: "#A78BFA")], startPoint: .topLeading, endPoint: .bottomTrailing)))
                    VStack(alignment: .leading, spacing: 4) {
                        TextField(String(localized: "profile.name", defaultValue: "Your first name"), text: $store.profile.name)
                            .textFieldStyle(.plain).font(.system(size: 24, weight: .bold))
                        Text(String(localized: "profile.name-detail", defaultValue: "All of Bobby's AIs call you this."))
                            .font(.system(size: 12.5)).foregroundColor(HubTheme.secondary)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(card)

                group(String(localized: "profile.about", defaultValue: "What you do"),
                      String(localized: "profile.about-detail", defaultValue: "Bobby tells the AIs before every answer.")) {
                    VStack(alignment: .leading, spacing: 10) {
                        TextEditor(text: $store.profile.about)
                            .font(.system(size: 13.5)).scrollContentBackground(.hidden)
                            .padding(10).frame(minHeight: 110)
                            .background(RoundedRectangle(cornerRadius: 12).fill(HubTheme.field))
                        HStack {
                            Text("profile.about-hint", tableName: "Localizable").font(.system(size: 12)).foregroundColor(HubTheme.secondary)
                            Spacer()
                            Button(String(localized: "profile.import", defaultValue: "Import from a file…")) { store.importAbout() }
                                .buttonStyle(.plain).font(.system(size: 12.5, weight: .semibold)).foregroundColor(HubTheme.accent)
                        }
                    }
                }

                group(String(localized: "profile.style", defaultValue: "How I answer you"),
                      String(localized: "profile.style-detail", defaultValue: "Tick what fits, or write your own rule.")) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            ForEach(styles, id: \.self) { chip($0) }
                        }
                        TextField("", text: $store.profile.style, prompt: Text("profile.style-hint", tableName: "Localizable"))
                            .textFieldStyle(.plain).font(.system(size: 13.5))
                            .padding(10).background(RoundedRectangle(cornerRadius: 12).fill(HubTheme.field))
                    }
                }

                HubCard {
                    HubRow(title: String(localized: "onboarding.replay", defaultValue: "First launch"),
                           detail: String(localized: "onboarding.replay-detail", defaultValue: "Profile, permissions, keys, models and voice, step by step.")) {
                        Button(String(localized: "onboarding.replay-button", defaultValue: "Show again")) { OnboardingController.shared.show() }
                    }
                }
            }
            .padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 28)
        }
        .scrollIndicators(.never)
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(HubTheme.card)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(HubTheme.line))
    }

    private func group<C: View>(_ title: String, _ detail: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.system(size: 13.5, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundColor(HubTheme.secondary)
            }
            .padding(.leading, 4)
            content().padding(16).frame(maxWidth: .infinity, alignment: .leading).background(card)
        }
    }

    /// A ready-made style: on when its words are in "how I answer you".
    private func chip(_ label: String) -> some View {
        let on = store.profile.style.range(of: label, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        return Button {
            var parts = store.profile.style.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if on { parts.removeAll { $0.range(of: label, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }
            else { parts.append(label) }
            store.profile.style = parts.joined(separator: ", ")
        } label: {
            HStack(spacing: 5) {
                if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                Text(verbatim: label).font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundColor(on ? HubTheme.text : HubTheme.secondary)
            .padding(.horizontal, 11).frame(height: 28)
            .background(Capsule().fill(on ? HubTheme.accent.opacity(0.22) : HubTheme.field))
            .overlay(Capsule().strokeBorder(on ? HubTheme.accent.opacity(0.6) : HubTheme.ink.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Settings → Models

/// The models that run on this Mac: dictation, voice, call brain. Same list in the first launch.
struct ModelRows: View {
    @ObservedObject private var parakeet = Parakeet.shared
    @ObservedObject private var voice = OmniVoiceStore.shared
    @ObservedObject private var brain = LocalBrainStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row(String(localized: "models.parakeet", defaultValue: "Dictation (Parakeet)"),
                String(localized: "models.parakeet-detail", defaultValue: "Turns what you say into text · ≈ 650 MB"),
                ready: parakeet.isReady, progress: { if case .downloading(let p) = parakeet.state { return p }; return nil }(),
                download: { parakeet.download() }, remove: nil)
            Divider()
            row(String(localized: "models.voice", defaultValue: "Bobby's voice (OmniVoice)"),
                String(localized: "models.voice-detail", defaultValue: "Speaks with your cloned voice · 1.4 GB"),
                ready: voice.modelReady, progress: voice.downloading ? voice.progress : nil,
                download: { voice.download() }, remove: { voice.removeModel() })
            Divider()
            row(String(localized: "models.brain", defaultValue: "Call brain (Qwen 3.5 4B)"),
                String(localized: "models.brain-detail", defaultValue: "Answers in under a second · 2.7 GB"),
                ready: brain.ready, progress: brain.downloading ? brain.progress : nil,
                download: { brain.download() }, remove: { brain.remove() })
            Text(verbatim: String(format: String(localized: "models.used %@"), Self.usedSpace()))
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 8)
        }
    }

    private func row(_ title: String, _ detail: String, ready: Bool, progress: Double?,
                     download: @escaping () -> Void, remove: (() -> Void)?) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if ready {
                Text("omni.ready", tableName: "Localizable").foregroundStyle(HubTheme.green)
                if let remove { Button(String(localized: "omni.remove")) { remove() }.controlSize(.small) }
            } else if let progress {
                ProgressView(value: progress).frame(width: 110)
                Text(verbatim: "\(Int(progress * 100)) %").monospacedDigit().foregroundStyle(.secondary).font(.system(size: 11))
            } else {
                Button(String(localized: "omni.download")) { download() }.controlSize(.small)
            }
        }
        .padding(.vertical, 8)
    }

    /// What Bobby's models take on disk.
    static func usedSpace() -> String {
        let dirs = [HookServer.supportDir.appendingPathComponent("Models"), OmniVoice.modelsFolder, LocalBrain.modelsFolder]
        var total: Int64 = 0
        for dir in dirs {
            guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { continue }
            for case let url as URL in e {
                total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }
}

struct HubModelsPage: View {
    var body: some View {
        HubPageScaffold(title: String(localized: "models.title", defaultValue: "Models"),
                        subtitle: String(localized: "models.subtitle", defaultValue: "What runs on your Mac: free, private, offline.")) {
            HubCard { ModelRows() }
        }
    }
}

// MARK: - First launch

@MainActor
final class OnboardingController {
    static let shared = OnboardingController()
    private static let doneKey = "onboardingDone"
    private var window: NSWindow?

    /// At launch: the first time only.
    func showIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.doneKey) else { return }
        show()
    }

    func show() {
        if let window { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 600),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.backgroundColor = NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
        w.contentView = NSHostingView(rootView: OnboardingView { [weak self] in self?.finish() })
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func finish() {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        window?.close()
        window = nil
        appendAppLog("nb.log", "[Onboarding] done")
        NotificationCenter.default.post(name: .islandNotify,
                                        object: String(localized: "onboarding.ready", defaultValue: "Ready: hold fn to ask me"))
    }
}

struct OnboardingView: View {
    let done: () -> Void
    @State private var step = 1
    @ObservedObject private var flow = FlowDictation.shared
    @State private var tick = 0   // re-reads the permissions after a request
    private let steps = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                ForEach(1...steps, id: \.self) { i in
                    Capsule().fill(Color(hex: i <= step ? "#FF7A6B" : "#34343A")).frame(height: 4)
                }
            }
            .padding(.top, 8)
            ScrollView { content.frame(maxWidth: .infinity, alignment: .leading) }
            HStack {
                if step > 1 {
                    Button(String(localized: "onboarding.back", defaultValue: "Back")) { step -= 1 }
                }
                Spacer()
                if step < steps {
                    Button(step == 1 ? String(localized: "onboarding.start", defaultValue: "Start")
                                     : String(localized: "onboarding.next", defaultValue: "Continue")) { step += 1 }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(String(localized: "onboarding.finish", defaultValue: "Finish")) { done() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 560, height: 600)
        .foregroundColor(Color(hex: "#F3F2F5"))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case 1:
            VStack(alignment: .leading, spacing: 10) {
                MiniBotCanvasView(task: AgentTask(id: "onboarding", name: "Bobby", color: "#FF7A6B",
                                                  state: .finished, steps: [], source: .claudeCode))
                    .frame(width: 64, height: 54)
                title(String(localized: "onboarding.hello", defaultValue: "Hi, I'm Bobby."))
                lead(String(localized: "onboarding.hello-detail", defaultValue: "I live in your notch. I answer your questions (fn key), I take your calls (« Hey Bobby »), I follow your Claude and Codex sessions, and I start work for you. Three minutes to set me up. No account to create: I use your Claude and Codex plans already on this Mac."))
            }
        case 2:
            VStack(alignment: .leading, spacing: 10) {
                title(String(localized: "onboarding.profile", defaultValue: "Who are you?"))
                lead(String(localized: "onboarding.profile-detail", defaultValue: "All my AIs read it: I call you by your first name and understand your requests the first time."))
                ProfileFields()
            }
        case 3:
            VStack(alignment: .leading, spacing: 10) {
                title(String(localized: "onboarding.permissions", defaultValue: "What I'm allowed to do"))
                lead(String(localized: "onboarding.permissions-detail", defaultValue: "One click each; macOS asks you to confirm. The last two are optional."))
                ForEach([BobbyPermission.microphone, .accessibility, .calendar, .screen]) { kind in
                    HStack(spacing: 10) {
                        Image(systemName: kind.symbol).frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(kind.title).font(.system(size: 13, weight: .medium))
                            Text(kind.detail).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if kind.granted == true {
                            Text("✓").foregroundColor(Color(hex: "#43CFA0")).font(.system(size: 14, weight: .bold))
                        } else {
                            Button(String(localized: "onboarding.allow", defaultValue: "Allow")) {
                                Task { await kind.request(); tick += 1 }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .id("\(kind)-\(tick)")
                }
                // The voice wake word ("Hey Bobby") needs speech recognition too: asked with it.
                HStack(spacing: 10) {
                    Image(systemName: "waveform").frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("onboarding.speech", tableName: "Localizable").font(.system(size: 13, weight: .medium))
                        Text("onboarding.speech-detail", tableName: "Localizable").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if VoiceSettings.speechStatus == .granted {
                        Text("✓").foregroundColor(Color(hex: "#43CFA0")).font(.system(size: 14, weight: .bold))
                    } else {
                        Button(String(localized: "onboarding.allow", defaultValue: "Allow")) {
                            Task { _ = await VoiceSettings.requestPermissions(); tick += 1 }
                        }
                    }
                }
                .id("speech-\(tick)")
            }
        case 4:
            VStack(alignment: .leading, spacing: 10) {
                title(String(localized: "onboarding.keys", defaultValue: "Which keys?"))
                lead(String(localized: "onboarding.keys-detail", defaultValue: "Hold the key, speak, let go. Change them if they bother you."))
                keyRow(String(localized: "onboarding.key-dictation", defaultValue: "Dictation: the text is typed where you are"),
                       key: flow.key, others: flow.assistantKey) { flow.key = $0 }
                keyRow(String(localized: "onboarding.key-assistant", defaultValue: "Assistant: a question, the answer in the notch"),
                       key: flow.assistantKey, others: flow.key) { flow.assistantKey = $0 }
            }
        case 5:
            VStack(alignment: .leading, spacing: 10) {
                title(String(localized: "onboarding.models", defaultValue: "What runs on your Mac"))
                lead(String(localized: "onboarding.models-detail", defaultValue: "Free, private, offline. Skip any of them and add them later in Settings → Models; downloads go on if you continue."))
                ModelRows()
            }
        default:
            VStack(alignment: .leading, spacing: 10) {
                title(String(localized: "onboarding.voice", defaultValue: "Which voice do I speak with?"))
                lead(String(localized: "onboarding.voice-detail", defaultValue: "Record yourself for 6 seconds, import a voice (ElevenLabs…), or keep the Mac's voice."))
                if OmniVoice.modelReady {
                    OmniVoiceSettingsBox()
                } else {
                    Text("onboarding.voice-needs-model", tableName: "Localizable").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func keyRow(_ label: String, key: FlowKey, others: FlowKey, set: @escaping (FlowKey) -> Void) -> some View {
        HStack {
            Text(label).font(.system(size: 13))
            Spacer()
            Menu(key.label) {
                ForEach(FlowKey.presets.filter { $0 != others }) { k in Button(k.label) { set(k) } }
            }
            .frame(width: 170)
        }
        .padding(.vertical, 4)
    }

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 20, weight: .bold)) }
    private func lead(_ s: String) -> some View {
        Text(s).font(.system(size: 13)).foregroundColor(Color(hex: "#B4B1BC")).fixedSize(horizontal: false, vertical: true)
    }
}
#endif
