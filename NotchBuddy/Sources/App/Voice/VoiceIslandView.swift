#if !APPSTORE
import SwiftUI

// MARK: - The living notch (design-src/notch/encoche-vivante.html)

/// The light around the notch: a notification (coral, pulsing), dictation (coral → sun →
/// green, turning), the words sent (a green flash).
enum IslandGlow: Equatable {
    case none, notify, dictation, sent

    /// In the colour chosen in Notch → Appearance (Bobby's coral by default).
    var colors: [Color] {
        let h = NotchLook.halo
        let coral = h.id == "coral"
        switch self {
        case .none:      return []
        case .notify:    return [h.base, h.soft, h.base].map { Color(hex: $0) }
        case .dictation: return (coral ? ["#FF7A6B", "#FFC53D", "#43CFA0", "#FF7A6B"] : [h.base, h.soft, h.base]).map { Color(hex: $0) }
        case .sent:      return [Color(hex: "#43CFA0"), Color(hex: "#9FF0D0"), Color(hex: "#43CFA0")]
        }
    }
}

/// Drawn behind the black island: a blurred, turning halo that bleeds out from under it.
/// The timeline only runs while there is a glow.
struct IslandGlowView: View {
    let glow: IslandGlow
    let width: CGFloat, height: CGFloat, cornerRadius: CGFloat, topRadius: CGFloat

    var body: some View {
        if glow != .none {
            TimelineView(.animation) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                // Discreet (Notch → Appearance): still, neither turning nor pulsing.
                let calm = NotchLook.calm
                let angle = Angle.degrees(calm ? 0 : t.truncatingRemainder(dividingBy: 2.4) / 2.4 * 360)
                // A notification pulses; the others hold steady.
                let pulse = glow == .notify && !calm ? 0.55 + 0.45 * abs(sin(t * 2.6)) : 1
                let shape = IslandShape(width: width, height: height, cornerRadius: cornerRadius, topRadius: topRadius)
                let gradient = AngularGradient(colors: glow.colors, center: .center, angle: angle)
                ZStack {
                    shape.fill(gradient).blur(radius: 12).opacity(0.95 * pulse)
                    shape.stroke(gradient, lineWidth: 3).opacity(pulse)
                }
            }
            .frame(width: width, height: height)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}

/// Live levels as small bars; reads `levels` each frame, so nothing is published 60 times a second.
struct LevelBars: View {
    let color: Color
    let count: Int
    let levels: () -> [Float]

    var body: some View {
        TimelineView(.animation) { _ in
            let l = levels()
            HStack(spacing: 2) {
                ForEach(0..<count, id: \.self) { i in
                    let v = l.isEmpty ? 0 : Double(l[i % l.count])
                    Capsule().fill(color).frame(width: 3, height: 3 + 13 * min(1, v))
                }
            }
            .frame(height: 16)
        }
    }
}

/// The resting notch, widened: what Bobby has to say without opening (a notification, the
/// dictation, a call). Laid out to the right of the camera; Bobby stays on the left.
struct IslandStripView: View {
    @ObservedObject var state: AppState
    let islandW: CGFloat
    let islandH: CGFloat

    var body: some View {
        let left = islandW / 2 + state.notchWidth / 2 + 6
        HStack(spacing: 8) {
            content
        }
        .frame(width: max(0, islandW - left - 8), height: islandH, alignment: .leading)
        .offset(x: left)
    }

    @ViewBuilder private var content: some View {
        if let status = state.assistantStatus, state.callStart == nil {
            Text(verbatim: status)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(Color(hex: "#B4B1BC"))
                .lineLimit(1)
            Spacer(minLength: 0)
            ProgressView().controlSize(.mini).tint(Color(hex: "#FF7A6B"))
        } else if let start = state.callStart {
            LevelBars(color: callColor, count: 5) { callLevels(speaking: state.voiceSubState == .speaking) }
            Spacer(minLength: 0)
            TimelineView(.periodic(from: start, by: 1)) { ctx in
                Text(verbatim: callDuration(since: start, now: ctx.date))
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundColor(Color(hex: "#A9A6B2"))
            }
            HangUpButton(size: 20)
        } else if state.islandGlow == .dictation {
            // Thin notch: the light says "I'm listening", the bars follow the voice.
            LevelBars(color: Color(hex: "#FFC53D"), count: 6) { FlowDictation.shared.pill.bands.levels }
            Spacer(minLength: 0)
        } else if state.islandGlow == .sent {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(hex: "#43CFA0"))
            Spacer(minLength: 0)
        } else if !state.stripText.isEmpty {
            Text(state.stripText)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(Color(hex: "#F3F2F5"))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
    }

    private var callColor: Color {
        switch state.voiceSubState {
        case .thinking: return Color(hex: "#FFC53D")
        case .speaking: return Color(hex: "#FF7A6B")
        default:        return Color(hex: "#43CFA0")
        }
    }
}

/// The call's bars: the microphone while I speak; a gentle sway while Bobby speaks (the mic
/// is ignored then, it would stay flat).
@MainActor
func callLevels(speaking: Bool) -> [Float] {
    let t = Date().timeIntervalSinceReferenceDate
    let base = speaking ? 0.45 : min(1, VoiceEngine.shared.micLevel * 1.6)
    return (0..<9).map { i in Float(base * (0.45 + 0.55 * abs(sin(Double(i) * 1.7 + t * 7)))) }
}

func callDuration(since start: Date, now: Date) -> String {
    let s = max(0, Int(now.timeIntervalSince(start)))
    return String(format: "%d:%02d", s / 60, s % 60)
}

/// The red button that ends the call.
struct HangUpButton: View {
    let size: CGFloat
    var body: some View {
        Button {
            NotificationCenter.default.post(name: .callHangUp, object: nil)
        } label: {
            Image(systemName: "phone.down.fill")
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Color(hex: "#FF453A")))
        }
        .buttonStyle(.plain)
        .help(String(localized: "call.hang-up", defaultValue: "Hang up"))
    }
}

extension Notification.Name {
    /// The red button: the call with Bobby ends.
    static let callHangUp = Notification.Name("notchBuddy.callHangUp")
}

// MARK: - VoiceListeningView

/// The call, opened (a click on the resting notch): what Bobby is doing, what was said,
/// the last exchange, the duration and the red button. Shown when `AppState.view == .listening`.
struct VoiceListeningView: View {
    let isActive: Bool
    @ObservedObject private var voice = VoiceEngine.shared
    @ObservedObject private var state = AppState.shared
    @ObservedObject private var assistant = Assistant.shared

    var body: some View {
        ZStack {
            CardBackground(wash: .cyan)

            HStack(alignment: .center, spacing: 0) {
                Spacer().frame(width: 110)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Circle().fill(stateColor).frame(width: 8, height: 8)
                            .background(Circle().fill(stateColor.opacity(0.25)).frame(width: 16, height: 16))
                        Text(stateLabel)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color(hex: "#F5F6F8"))
                    }
                    Text(currentLine)
                        .font(.system(size: 12.5))
                        .foregroundColor(Color(hex: "#C8CBD0"))
                        .lineLimit(2)
                        .animation(.easeOut(duration: 0.1), value: currentLine)
                    if isActive {
                        LevelBars(color: stateColor, count: 22) { callLevels(speaking: state.voiceSubState == .speaking) }
                    }
                    if let last = assistant.callTurns.last, state.voiceSubState == .listening {
                        Text(verbatim: "\(last.q) · \(last.a)")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: "#77737F"))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 12)

                if state.callStart != nil {
                    VStack(spacing: 6) {
                        HangUpButton(size: 38)
                        if let start = state.callStart {
                            TimelineView(.periodic(from: start, by: 1)) { ctx in
                                Text(verbatim: callDuration(since: start, now: ctx.date))
                                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                                    .foregroundColor(Color(hex: "#77737F"))
                            }
                        }
                    }
                    .padding(.trailing, 22)
                }
            }
        }
    }

    private var stateColor: Color {
        switch state.voiceSubState {
        case .thinking: return Color(hex: "#FFC53D")
        case .speaking: return Color(hex: "#FF7A6B")
        default:        return Color(hex: "#43CFA0")
        }
    }

    private var stateLabel: String {
        switch state.voiceSubState {
        case .thinking: return String(localized: "call.thinking", defaultValue: "Thinking")
        case .speaking: return String(localized: "call.speaking", defaultValue: "Speaking")
        default:        return String(localized: "call.listening", defaultValue: "Listening")
        }
    }

    private var currentLine: String {
        switch state.voiceSubState {
        case .thinking: return assistant.question
        case .speaking: return assistant.answer
        default:        return voice.commandTranscript
        }
    }
}
#endif
