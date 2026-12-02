#if !APPSTORE
import SwiftUI

// MARK: - Notch → Appearance (design-src/app/navigation.html, « Apparence »)

/// How the notch looks: its halo, the size of the answers, how lively it is.
enum NotchLook {
    static let haloKey = "notch.halo"
    static let textKey = "notch.textSize"
    static let calmKey = "notch.calm"

    /// The halo's colours: Bobby's (coral, then sun and green while you dictate) or one colour.
    struct Halo { let id: String; let base: String; let soft: String }
    static let halos = [Halo(id: "coral", base: "#FF7A6B", soft: "#FFB3A8"), Halo(id: "blue", base: "#5AB8FF", soft: "#B8E0FF"),
                        Halo(id: "green", base: "#43CFA0", soft: "#9FF0D0"), Halo(id: "amber", base: "#F7B32B", soft: "#FFE19A")]

    static var halo: Halo { halos.first { $0.id == UserDefaults.standard.string(forKey: haloKey) } ?? halos[0] }
    /// Discreet: the halo neither turns nor pulses.
    static var calm: Bool { UserDefaults.standard.bool(forKey: calmKey) }
    /// The answers' text: small (as before), medium, large.
    static var textScale: CGFloat { [1, 1.12, 1.25][min(2, max(0, UserDefaults.standard.integer(forKey: textKey)))] }
}

/// Bobby's colours offered here, and the outfits (Auto follows the seasons).
private let bobbyColors = ["#FF7A6B", "#5AB8FF", "#43CFA0", "#A78BFA", "#F5F6F8"]
private let outfits: [Outfit] = [.auto, .none, .roundGlasses, .sunglasses, .beanie, .crown, .partyHat]

struct HubAppearancePage: View {
    @ObservedObject private var state = AppState.shared
    @AppStorage(NotchLook.haloKey) private var halo = "coral"
    @AppStorage(NotchLook.textKey) private var textSize = 0
    @AppStorage(NotchLook.calmKey) private var calm = false
    @AppStorage("notch.eyes") private var eyes = 1
    @AppStorage("notch.size") private var size = 1

    private var mainColor: String {
        state.pillColors[state.mainPillId] ?? PillCatalog.definition(for: state.mainPillId)?.color ?? "#FF7A6B"
    }

    var body: some View {
        HubPageScaffold(title: String(localized: "hub.tab.appearance", defaultValue: "Appearance"),
                        subtitle: String(localized: "hub.appearance.line", defaultValue: "Make it yours: what Bobby looks like, and how the notch shines and moves.")) {
            preview
            HubLabel(String(localized: "hub.appearance.bobby", defaultValue: "Bobby"))
            HubCard {
                HubRow(title: String(localized: "hub.appearance.color", defaultValue: "His colour")) {
                    swatches(bobbyColors, selected: mainColor.uppercased()) { state.setPillColor(state.mainPillId, $0) }
                }
                HubDivider()
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "hub.appearance.outfit", defaultValue: "His outfit")).font(.system(size: 13.5, weight: .medium))
                    HubWrap(spacing: 6) {
                        ForEach(outfits, id: \.self) { o in
                            chip(o.displayName, on: state.bobbyOutfitSelection == o) { state.bobbyOutfitSelection = o }
                                .fixedSize()
                        }
                    }
                }
                HubDivider()
                HubRow(title: String(localized: "hub.appearance.eyes", defaultValue: "His eyes"),
                       detail: String(localized: "hub.appearance.eyes.detail", defaultValue: "Curious: he glances aside now and then.")) {
                    segment([String(localized: "hub.appearance.eyes.calm", defaultValue: "Calm"),
                             String(localized: "hub.appearance.eyes.curious", defaultValue: "Curious"),
                             String(localized: "hub.appearance.eyes.follow", defaultValue: "Follow the pointer")], $eyes)
                }
            }
            HubLabel(String(localized: "hub.appearance.notch", defaultValue: "The notch"))
            HubCard {
                HubRow(title: String(localized: "hub.appearance.size", defaultValue: "Open size"),
                       detail: String(localized: "hub.appearance.size.detail", defaultValue: "How wide the notch opens. Takes effect the next time it opens.")) {
                    segment([String(localized: "hub.appearance.compact", defaultValue: "Compact"),
                             String(localized: "hub.appearance.normal", defaultValue: "Normal"),
                             String(localized: "hub.appearance.large", defaultValue: "Large")], $size)
                }
                HubDivider()
                HubRow(title: String(localized: "hub.appearance.text", defaultValue: "Answer text")) {
                    segment([String(localized: "hub.appearance.small", defaultValue: "Small"),
                             String(localized: "hub.appearance.medium", defaultValue: "Medium"),
                             String(localized: "hub.appearance.large", defaultValue: "Large")], $textSize)
                }
                HubDivider()
                HubRow(title: String(localized: "hub.appearance.halo", defaultValue: "Halo colour"),
                       detail: String(localized: "hub.appearance.halo.detail", defaultValue: "For notifications and dictation.")) {
                    HStack(spacing: 8) {
                        ForEach(NotchLook.halos, id: \.id) { h in
                            swatch(h.id == "coral" ? [h.base, "#FFC53D", "#43CFA0"] : [h.base, h.soft], on: halo == h.id) { halo = h.id }
                        }
                    }
                }
                HubDivider()
                HubRow(title: String(localized: "hub.appearance.motion", defaultValue: "Animations"),
                       detail: String(localized: "hub.appearance.motion.detail", defaultValue: "Discreet: the halo stays still instead of turning and pulsing.")) {
                    segment([String(localized: "hub.appearance.calm", defaultValue: "Discreet"),
                             String(localized: "hub.appearance.lively", defaultValue: "Lively")],
                            Binding(get: { calm ? 0 : 1 }, set: { calm = $0 == 0 }))
                }
            }
        }
    }

    /// The notch as it will look: Bobby in his colour and outfit, the halo, an answer at its size.
    private var preview: some View {
        let h = NotchLook.halos.first { $0.id == halo } ?? NotchLook.halos[0]
        let colors = (h.id == "coral" ? ["#FF7A6B", "#FFC53D", "#43CFA0", "#FF7A6B"] : [h.base, h.soft, h.base]).map { Color(hex: $0) }
        let scale: CGFloat = [1, 1.12, 1.25][min(2, max(0, textSize))]
        return HStack(spacing: 14) {
            HubLiveBobby(color: mainColor, size: 40, outfit: state.bobbyOutfitSelection == .auto ? .none : state.bobbyOutfitSelection)
                .id("\(mainColor)-\(state.bobbyOutfitSelection)")
            VStack(alignment: .leading, spacing: 3) {
                Text(String(localized: "hub.appearance.sample.title", defaultValue: "Done: 3 mails sorted"))
                    .font(.system(size: 14 * scale, weight: .bold))
                Text(String(localized: "hub.appearance.sample.line", defaultValue: "Two went to Invoices, one to Newsletters."))
                    .font(.system(size: 12.5 * scale))
                    .foregroundColor(Color(hex: "#B4B1BC"))
            }
            .foregroundColor(Color(hex: "#F5F6F8"))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
        .frame(maxWidth: 520)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black))
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(AngularGradient(colors: colors, center: .center)).blur(radius: 10).opacity(0.8))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(AngularGradient(colors: colors, center: .center), lineWidth: 2))
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func swatches(_ hexes: [String], selected: String, pick: @escaping (String) -> Void) -> some View {
        HStack(spacing: 8) {
            ForEach(hexes, id: \.self) { hex in swatch([hex], on: selected == hex.uppercased()) { pick(hex) } }
        }
    }

    private func swatch(_ hexes: [String], on: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Circle()
                .fill(LinearGradient(colors: hexes.map { Color(hex: $0) } + (hexes.count == 1 ? [Color(hex: hexes[0])] : []),
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(HubTheme.ink.opacity(0.15)))
                .padding(3)
                .overlay(Circle().strokeBorder(on ? HubTheme.text : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func chip(_ title: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 10).frame(height: 28)
                .foregroundColor(on ? HubTheme.text : HubTheme.secondary)
                .background(Capsule().fill(on ? HubTheme.accent.opacity(0.18) : HubTheme.field))
                .overlay(Capsule().strokeBorder(on ? HubTheme.accent.opacity(0.6) : HubTheme.line))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func segment(_ titles: [String], _ value: Binding<Int>) -> some View {
        Picker("", selection: value) {
            ForEach(titles.indices, id: \.self) { Text(titles[$0]).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}
#endif
