#if !APPSTORE
import AppKit
import AVFoundation
import SwiftUI
import FluidAudio

// MARK: - OmniVoice: Bobby's local voice
//
// omnivoice.cpp (MIT) runs OmniVoice (Apache-2.0) on the Mac's GPU. Bobby ships its server in
// Resources (scripts/build-omnivoice.sh), downloads the model once from Hugging Face, and clones a
// voice from a short reference: a recording made in Bobby or an imported file (an ElevenLabs voice,
// say), transcribed by Parakeet so the reference text matches the audio word for word (a wrong
// transcript makes the clone drift into another language). The server keeps the model loaded and
// stops after a few idle minutes; 16 decode steps (Bobby's patch) halve the time.

enum OmniVoice {
    static let repo = "https://huggingface.co/Serveurperso/OmniVoice-GGUF/resolve/main/"
    /// File name, size in bytes (to tell a finished download from a partial one).
    static let files: [(name: String, bytes: Int64)] = [
        ("omnivoice-base-Q8_0.gguf", 656_395_008),
        ("omnivoice-tokenizer-F32.gguf", 734_300_704),
    ]
    static let steps = 12
    static let port = 47863

    static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("NotchBuddy/omnivoice", isDirectory: true)
    }
    static var modelsFolder: URL { folder.appendingPathComponent("models", isDirectory: true) }
    static var voicesFolder: URL { folder.appendingPathComponent("voices", isDirectory: true) }
    static var serverBinary: URL? { Bundle.main.url(forResource: "tts-server", withExtension: nil, subdirectory: "omnivoice") }

    static var modelReady: Bool {
        files.allSatisfy { f in
            let size = (try? FileManager.default.attributesOfItem(atPath: modelsFolder.appendingPathComponent(f.name).path)[.size] as? Int64) ?? 0
            return size == f.bytes
        }
    }

    /// The voice Bobby speaks with (a folder name under voices/).
    static var selectedVoice: String? {
        get { UserDefaults.standard.string(forKey: "omnivoiceVoice") }
        set { UserDefaults.standard.set(newValue, forKey: "omnivoiceVoice") }
    }

    /// Bobby answers with OmniVoice: chosen in Settings → Voice, model downloaded, a voice set.
    static var isActive: Bool {
        VoiceSettings.ttsEngine == "omnivoice" && modelReady && serverBinary != nil
            && selectedVoice.map { voiceExists($0) } == true
    }

    static func voiceExists(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: voicesFolder.appendingPathComponent(id).appendingPathComponent("ref.wav").path)
    }

    /// Splits an answer into sentences so the first one is heard while the rest is being made.
    /// Very short pieces join the next one (a clone needs a few words to sound right).
    static func sentences(_ text: String) -> [String] {
        var out: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ".!?…".contains(ch) {
                let piece = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if piece.count >= 20 { out.append(piece); current = "" }
            }
        }
        let rest = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty {
            if let last = out.last, rest.count < 20 { out[out.count - 1] = last + " " + rest } else { out.append(rest) }
        }
        return out
    }
}

// MARK: - The server

/// Starts tts-server on demand, registers the chosen voice, makes one sentence at a time.
actor OmniVoiceServer {
    static let shared = OmniVoiceServer()
    private var process: Process?
    private var registered: Set<String> = []
    private var idleTask: Task<Void, Never>?
    private let base = URL(string: "http://127.0.0.1:\(OmniVoice.port)")!

    /// WAV audio of `text` in the chosen voice, or nil (the speaker then falls back to the Mac voice).
    /// The sentence being made: the next one waits for it (made together, the first came last).
    private var tail: Task<Data?, Never>?

    func speech(_ text: String) async -> Data? {
        let previous = tail
        let job = Task { () -> Data? in
            _ = await previous?.value
            return await self.synthesize(text)
        }
        tail = job
        return await job.value
    }

    private func synthesize(_ text: String) async -> Data? {
        guard let voice = OmniVoice.selectedVoice else { return nil }
        let t0 = Date()
        do {
            try await ensureRunning()
            try await register(voice)
            let lang = VoiceSettings.language == "en" ? "English" : "French"
            let body: [String: Any] = ["input": text, "voice": voice, "language": lang,
                                       "response_format": "wav", "steps": OmniVoice.steps]
            let data = try await post("/v1/audio/speech", body, timeout: 60)
            scheduleIdleStop()
            appendAppLog("nb.log", String(format: "[OmniVoice] %.2f s for %d chars", Date().timeIntervalSince(t0), text.count))
            return data.count > 44 ? data : nil
        } catch {
            appendAppLog("nb.log", "[OmniVoice] speech failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Starts the server and loads the voice ahead of time (about 9 s cold), while you're still talking.
    func warmUp() async {
        guard let voice = OmniVoice.selectedVoice else { return }
        do { try await ensureRunning(); try await register(voice); scheduleIdleStop() }
        catch { appendAppLog("nb.log", "[OmniVoice] warm-up failed: \(error.localizedDescription)") }
    }

    /// Forget a voice (its files changed): it registers again on the next sentence.
    func invalidate(_ voice: String) { registered.remove(voice) }

    func stop() {
        idleTask?.cancel()
        process?.terminate()
        process = nil
        registered.removeAll()
    }

    private var quitObserver = false

    /// The launch under way: a second sentence asked meanwhile waits for it (the actor lets it
    /// in at the first await, when the process runs but doesn't answer yet).
    private var starting: Task<Void, Error>?

    private func ensureRunning() async throws {
        if let starting { return try await starting.value }
        if let process, process.isRunning { return }
        let launch = Task { try await self.launch() }
        starting = launch
        defer { starting = nil }
        try await launch.value
    }

    private func launch() async throws {
        guard let exe = OmniVoice.serverBinary else { throw OmniError.missing("server") }
        // A server left by a crashed Bobby still holds the port and 1.4 GB: end it first.
        let old = Process()
        old.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        old.arguments = ["-f", exe.path]
        try? old.run()
        old.waitUntilExit()
        if !quitObserver {
            quitObserver = true
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
                let pk = Process()
                pk.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
                pk.arguments = ["-f", exe.path]
                try? pk.run()
                pk.waitUntilExit()
            }
        }
        let models = OmniVoice.modelsFolder
        let p = Process()
        p.executableURL = exe
        p.arguments = ["--model", models.appendingPathComponent(OmniVoice.files[0].name).path,
                       "--codec", models.appendingPathComponent(OmniVoice.files[1].name).path,
                       "--port", String(OmniVoice.port)]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        process = p
        registered.removeAll()
        appendAppLog("nb.log", "[OmniVoice] server started")
        // Ready once it answers HTTP (loading the model takes a few seconds).
        for _ in 0..<240 {
            if !p.isRunning { throw OmniError.missing("server exited") }
            var req = URLRequest(url: base.appendingPathComponent("v1/audio/voices"), timeoutInterval: 1)
            req.httpMethod = "GET"
            if (try? await URLSession.shared.data(for: req)) != nil { return }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw OmniError.missing("server did not start")
    }

    private func register(_ voice: String) async throws {
        guard !registered.contains(voice) else { return }
        let dir = OmniVoice.voicesFolder.appendingPathComponent(voice)
        let wav = try Data(contentsOf: dir.appendingPathComponent("ref.wav"))
        let text = try String(contentsOf: dir.appendingPathComponent("ref.txt"), encoding: .utf8)
        _ = try await post("/v1/audio/voices", ["name": voice, "ref_text": text.trimmingCharacters(in: .whitespacesAndNewlines),
                                                "wav_b64": wav.base64EncodedString()], timeout: 60)
        registered.insert(voice)
    }

    private func post(_ path: String, _ body: [String: Any], timeout: TimeInterval) async throws -> Data {
        var req = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw OmniError.server(String(decoding: data.prefix(300), as: UTF8.self))
        }
        return data
    }

    /// The model stays loaded while Bobby talks, and goes after 5 quiet minutes (memory back).
    private func scheduleIdleStop() {
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard !Task.isCancelled, !VoiceSettings.isEnabled else { return }
            await self?.stop()
            appendAppLog("nb.log", "[OmniVoice] server stopped (idle)")
        }
    }
}

enum OmniError: LocalizedError {
    case missing(String), server(String), audio(String)
    var errorDescription: String? {
        switch self {
        case .missing(let s): "OmniVoice: \(s)"
        case .server(let s): "OmniVoice server: \(s)"
        case .audio(let s): s
        }
    }
}

// MARK: - Model download and voices (Settings)

@MainActor
final class OmniVoiceStore: ObservableObject {
    static let shared = OmniVoiceStore()

    struct Voice: Identifiable, Equatable { let id: String; var text: String }

    @Published private(set) var modelReady = OmniVoice.modelReady
    @Published private(set) var downloading = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var voices: [Voice] = []
    @Published var selected: String? = OmniVoice.selectedVoice {
        didSet { OmniVoice.selectedVoice = selected }
    }
    @Published private(set) var working = false
    @Published var lastError: String?

    init() { reloadVoices() }

    func reloadVoices() {
        let fm = FileManager.default
        let ids = ((try? fm.contentsOfDirectory(atPath: OmniVoice.voicesFolder.path)) ?? []).filter(OmniVoice.voiceExists).sorted()
        voices = ids.map { id in
            Voice(id: id, text: (try? String(contentsOf: OmniVoice.voicesFolder.appendingPathComponent(id).appendingPathComponent("ref.txt"), encoding: .utf8)) ?? "")
        }
        if selected == nil || !ids.contains(selected!) { selected = ids.first }
        modelReady = OmniVoice.modelReady
    }

    // MARK: Download

    func download() {
        guard !downloading else { return }
        downloading = true
        progress = 0
        lastError = nil
        Task {
            do {
                try FileManager.default.createDirectory(at: OmniVoice.modelsFolder, withIntermediateDirectories: true)
                let total = Double(OmniVoice.files.reduce(0) { $0 + $1.bytes })
                var done: Int64 = 0
                for f in OmniVoice.files {
                    let dest = OmniVoice.modelsFolder.appendingPathComponent(f.name)
                    if (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int64) == f.bytes { done += f.bytes; continue }
                    let offset = done
                    let tmp = try await Self.fetch(URL(string: OmniVoice.repo + f.name)!) { written in
                        Task { @MainActor in self.progress = Double(offset + written) / total }
                    }
                    try? FileManager.default.removeItem(at: dest)
                    try FileManager.default.moveItem(at: tmp, to: dest)
                    done += f.bytes
                }
            } catch {
                lastError = error.localizedDescription
            }
            downloading = false
            modelReady = OmniVoice.modelReady
            if modelReady { progress = 1 }
        }
    }

    func removeModel() {
        Task { await OmniVoiceServer.shared.stop() }
        try? FileManager.default.removeItem(at: OmniVoice.modelsFolder)
        modelReady = false
    }

    nonisolated static func fetch(_ url: URL, progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        let (bytes, response) = try await URLSession.shared.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw OmniError.audio("Download failed (\(url.lastPathComponent))") }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        FileManager.default.createFile(atPath: tmp.path, contents: nil)
        let handle = try FileHandle(forWritingTo: tmp)
        defer { try? handle.close() }
        var buffer = Data()
        buffer.reserveCapacity(1 << 20)
        var written: Int64 = 0
        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= 1 << 20 {
                try handle.write(contentsOf: buffer)
                written += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                progress(written)
            }
        }
        try handle.write(contentsOf: buffer)
        progress(written + Int64(buffer.count))
        return tmp
    }

    // MARK: Voices

    /// A voice from any audio file (a recording, an ElevenLabs sample…): 24 kHz mono, leading
    /// silence cut, normalised, the first 3–8 s ending on a sentence, transcribed by Parakeet.
    func addVoice(from source: URL, name: String) async {
        working = true
        lastError = nil
        defer { working = false }
        do {
            let samples24 = try Self.load(source, rate: 24_000)
            var clip = Self.trimSilence(samples24, rate: 24_000)
            guard clip.count > 24_000 * 2 else { throw OmniError.audio(String(localized: "voice.too-short", defaultValue: "The recording is too short: say at least two sentences.")) }
            clip = Array(clip.prefix(24_000 * 20))
            var text = ""
            var cut = min(clip.count, 24_000 * 7)
            if Parakeet.shared.isReady {
                let r = try await Parakeet.shared.transcribeWithTimings(Self.resample(clip, from: 24_000, to: 16_000))
                (text, cut) = Self.sentenceCut(r, maxSeconds: 8, rate: 24_000, total: clip.count)
            }
            clip = Self.normalise(Array(clip.prefix(cut)))
            let id = Self.slug(name)
            let dir = OmniVoice.voicesFolder.appendingPathComponent(id)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Self.writeWAV(clip, rate: 24_000, to: dir.appendingPathComponent("ref.wav"))
            try text.write(to: dir.appendingPathComponent("ref.txt"), atomically: true, encoding: .utf8)
            await OmniVoiceServer.shared.invalidate(id)
            reloadVoices()
            selected = id
            if text.isEmpty { lastError = String(localized: "voice.type-text", defaultValue: "Type exactly what the recording says, below.") }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func setText(_ text: String, for id: String) {
        try? text.write(to: OmniVoice.voicesFolder.appendingPathComponent(id).appendingPathComponent("ref.txt"), atomically: true, encoding: .utf8)
        Task { await OmniVoiceServer.shared.invalidate(id) }
        reloadVoices()
    }

    func remove(_ id: String) {
        try? FileManager.default.removeItem(at: OmniVoice.voicesFolder.appendingPathComponent(id))
        Task { await OmniVoiceServer.shared.invalidate(id) }
        reloadVoices()
    }

    // MARK: Audio helpers

    nonisolated static func load(_ url: URL, rate: Double) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        guard let out = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let conv = AVAudioConverter(from: file.processingFormat, to: out),
              let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw OmniError.audio("Unreadable audio file")
        }
        try file.read(into: input)
        let capacity = AVAudioFrameCount(Double(input.frameLength) * rate / file.processingFormat.sampleRate) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: out, frameCapacity: capacity) else { throw OmniError.audio("Audio conversion failed") }
        var fed = false
        var err: NSError?
        conv.convert(to: output, error: &err) { _, status in
            if fed { status.pointee = .endOfStream; return nil }
            fed = true
            status.pointee = .haveData
            return input
        }
        if let err { throw err }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    nonisolated static func resample(_ s: [Float], from: Double, to: Double) -> [Float] {
        let n = Int(Double(s.count) * to / from)
        return (0..<n).map { i in
            let x = Double(i) * from / to
            let a = Int(x), b = min(a + 1, s.count - 1)
            let t = Float(x - Double(a))
            return s[a] * (1 - t) + s[b] * t
        }
    }

    /// Drops what comes before the first word (20 ms windows above −45 dBFS), keeping 0.1 s.
    nonisolated static func trimSilence(_ s: [Float], rate: Int) -> [Float] {
        let win = rate / 50
        var start = 0
        var i = 0
        while i + win < s.count {
            let rms = sqrt(s[i..<(i + win)].reduce(0) { $0 + $1 * $1 } / Float(win))
            if rms > 0.0056 { start = max(0, i - rate / 10); break }
            i += win
        }
        return Array(s[start...])
    }

    /// Peak at −3 dBFS.
    nonisolated static func normalise(_ s: [Float]) -> [Float] {
        let peak = s.map(abs).max() ?? 0
        guard peak > 0.001 else { return s }
        let g = 0.708 / peak
        return s.map { $0 * g }
    }

    /// The reference ends on the last sentence finished before `maxSeconds` (at least 3 s), and
    /// its text is what Parakeet heard up to there.
    nonisolated static func sentenceCut(_ r: ASRResult, maxSeconds: Double, rate: Int, total: Int) -> (String, Int) {
        guard let tokens = r.tokenTimings, !tokens.isEmpty else {
            return (r.text, min(total, rate * Int(maxSeconds)))
        }
        var end = -1
        for (i, t) in tokens.enumerated() where t.endTime <= maxSeconds && t.endTime >= 3 {
            if let last = t.token.trimmingCharacters(in: .whitespaces).last, ".!?".contains(last) { end = i }
        }
        if end < 0 { end = tokens.lastIndex { $0.endTime <= maxSeconds } ?? (tokens.count - 1) }
        let text = tokens[...end].map(\.token).joined()
            .replacingOccurrences(of: "▁", with: " ").trimmingCharacters(in: .whitespaces)
        let cut = min(total, Int((tokens[end].endTime + 0.25) * Double(rate)))
        return (text, cut)
    }

    nonisolated static func writeWAV(_ s: [Float], rate: Int, to url: URL) throws {
        var data = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(s.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes); data.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        data.append(contentsOf: Array("data".utf8)); u32(bytes)
        for v in s { u16(UInt16(bitPattern: Int16(max(-1, min(1, v)) * 32767))) }
        try data.write(to: url)
    }

    nonisolated static func slug(_ name: String) -> String {
        let s = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            .map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let out = String(s).split(separator: "-").joined(separator: "-")
        return out.isEmpty ? "voix" : out
    }
}
#endif

#if !APPSTORE
// MARK: - Settings → Voice: Bobby's local voice

/// The model (download, remove), the voices (record, import, the reference text), and a test.
struct OmniVoiceSettingsBox: View {
    @ObservedObject private var store = OmniVoiceStore.shared
    @StateObject private var recorder = VoiceRecorder()
    @State private var newName = ""

    static let readMe = "Bonjour, c'est moi. Je règle la voix de Bobby, mon assistant sur le Mac. Il me lira ses réponses avec cette voix."

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The model
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "omni.model", defaultValue: "OmniVoice model")).font(.system(size: 13, weight: .semibold))
                    Text(String(localized: "omni.model-detail", defaultValue: "About 1.4 GB, downloaded once. Runs on this Mac, nothing leaves it."))
                        .font(.system(size: 11.5)).foregroundColor(.secondary)
                }
                Spacer()
                if store.downloading {
                    ProgressView(value: store.progress).frame(width: 120)
                    Text(verbatim: "\(Int(store.progress * 100)) %").font(.system(size: 11)).monospacedDigit()
                } else if store.modelReady {
                    Label(String(localized: "omni.ready", defaultValue: "Ready"), systemImage: "checkmark.circle.fill").foregroundColor(.green)
                    Button(String(localized: "omni.remove", defaultValue: "Remove")) { store.removeModel() }
                } else {
                    Button(String(localized: "omni.download", defaultValue: "Download")) { store.download() }
                }
            }
            Divider()

            // The voices
            Text(String(localized: "omni.voices", defaultValue: "Voice")).font(.system(size: 13, weight: .semibold))
            if store.voices.isEmpty {
                Text(String(localized: "omni.no-voice", defaultValue: "No voice yet: record yours, or import a short sample (an ElevenLabs voice, for example)."))
                    .font(.system(size: 11.5)).foregroundColor(.secondary)
            }
            ForEach(store.voices) { v in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: store.selected == v.id ? "largecircle.fill.circle" : "circle")
                        .foregroundColor(store.selected == v.id ? .accentColor : .secondary)
                        .onTapGesture { store.selected = v.id }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: v.id).font(.system(size: 12.5, weight: .medium))
                        ReferenceTextField(text: v.text) { store.setText($0, for: v.id) }
                    }
                    Button { store.remove(v.id) } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                }
            }

            // Add a voice
            HStack(spacing: 8) {
                TextField(String(localized: "omni.name", defaultValue: "Name (e.g. my voice)"), text: $newName)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 170)
                if recorder.isRecording {
                    Button(String(format: String(localized: "omni.stop %lld", defaultValue: "Stop (%lld s)"), recorder.seconds)) {
                        if let url = recorder.stop() { add(url) }
                    }
                } else {
                    Button(String(localized: "omni.record", defaultValue: "Record my voice")) { recorder.start() }
                }
                Button(String(localized: "omni.import", defaultValue: "Import a file…")) { importFile() }
                if store.working { ProgressView().controlSize(.small) }
            }
            if recorder.isRecording {
                Text(String(format: String(localized: "omni.read %@", defaultValue: "Read aloud, calmly: « %@ »"), Self.readMe))
                    .font(.system(size: 12)).foregroundColor(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let err = store.lastError {
                Text(err).font(.system(size: 11.5)).foregroundColor(.orange)
            }

            Text(String(localized: "omni.how", defaultValue: "The text under a voice must be exactly what it says: Bobby fills it in, correct it if needed."))
                .font(.system(size: 11)).foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
        .onAppear { store.reloadVoices() }
    }

    private func add(_ url: URL) {
        let name = newName.trimmingCharacters(in: .whitespaces).isEmpty ? "ma-voix" : newName
        Task { await store.addVoice(from: url, name: name); newName = "" }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if newName.trimmingCharacters(in: .whitespaces).isEmpty { newName = url.deletingPathExtension().lastPathComponent }
        add(url)
    }
}

/// The reference text, saved when you press Return or leave the field.
private struct ReferenceTextField: View {
    @State var text: String
    let save: (String) -> Void
    var body: some View {
        TextField("", text: $text, axis: .vertical)
            .textFieldStyle(.roundedBorder).font(.system(size: 11.5)).lineLimit(1...3)
            .onSubmit { save(text) }
            .onDisappear { save(text) }
    }
}

/// Records the microphone to a file, up to 20 s.
@MainActor
final class VoiceRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var seconds = 0
    private var recorder: AVAudioRecorder?
    private var timer: Timer?

    func start() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bobby-voice-\(UUID().uuidString).wav")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 24_000,
                                       AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16]
        guard let r = try? AVAudioRecorder(url: url, settings: settings), r.record(forDuration: 20) else { return }
        recorder = r
        isRecording = true
        seconds = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.seconds += 1
                if self.seconds >= 20 { _ = self.stop() }
            }
        }
    }

    func stop() -> URL? {
        timer?.invalidate()
        timer = nil
        isRecording = false
        guard let r = recorder else { return nil }
        r.stop()
        recorder = nil
        return r.url
    }
}
#endif
