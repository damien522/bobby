#if !APPSTORE
import AppKit
import SwiftUI

/// Settings → Connectors: the library (design-src/settings/connecteurs-bibliotheque.html).
struct ConnectorLibraryPage: View {
    @ObservedObject private var scan = ConnectorScan.shared
    @ObservedObject private var lib = ConnectorLibrary.shared
    @State private var query = ""
    @State private var family: LibFamily = .all
    @State private var selected: LibConnector?
    @FocusState private var searching: Bool
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    private var list: [LibConnector] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return LibConnector.all.filter { c in
            let inFamily = family == .all || (family == .on ? lib.state(c) != .add : c.family == family)
            return inFamily && (q.isEmpty || (c.name + " " + c.line).lowercased().contains(q))
        }
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    hero
                    Section(header: bar) {
                        VStack(alignment: .leading, spacing: 0) {
                            if query.isEmpty && family == .all { picks }
                            library
                        }
                        .padding(.horizontal, 36).padding(.top, 24).padding(.bottom, 40)
                    }
                }
            }
            .scrollIndicators(.automatic)

            if let c = selected {
                Color.black.opacity(0.45).ignoresSafeArea()
                    .onTapGesture { close() }
                    .transition(.opacity)
                LibSheet(connector: c, close: close)
                    .frame(width: 380)
                    .transition(.move(edge: .trailing))
            }
        }
        .background(Color.black)
        .foregroundColor(LibColor.ink)
        .onAppear {
            if scan.scannedAt == nil || scan.claude.isEmpty { scan.scan() }
            lib.refresh()
        }
        .onReceive(timer) { _ in lib.refresh() }
        .onChange(of: scan.claude) { _, _ in lib.refresh() }
        .onExitCommand { close() }
        .background {
            Button("") { searching = true }.keyboardShortcut("k", modifiers: .command).hidden()
        }
    }

    private func open(_ c: LibConnector) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { selected = c }
    }

    private func close() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { selected = nil }
    }

    // MARK: Hero

    private var hero: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 0) {
                Text(String(localized: "lib.hero.title", defaultValue: "Plug Bobby into your tools."))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .lineSpacing(-2)
                    .frame(maxWidth: 360, alignment: .leading)
                    .padding(.bottom, 10)
                Text(String(localized: "lib.hero.line", defaultValue: "He reads your stores, your emails and your campaigns when you ask him something. Nothing is sent without you."))
                    .font(.system(size: 14.5, design: .rounded)).foregroundColor(LibColor.mist)
                    .frame(maxWidth: 380, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 20)
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundColor(LibColor.fog)
                    TextField(String(localized: "lib.search", defaultValue: "Shopify, Gmail, Klaviyo…"), text: $query)
                        .textFieldStyle(.plain).focused($searching)
                        .accessibilityLabel(String(localized: "lib.search.label", defaultValue: "Search a connector"))
                    Text(verbatim: "⌘K").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundColor(LibColor.fog)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(LibColor.hair))
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(searching ? LibColor.coral.opacity(0.6) : Color.white.opacity(0.08)))
                .frame(maxWidth: 400)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LibOrbit(connected: LibConnector.all.filter { lib.state($0) != .add },
                     total: LibConnector.all.count)
                .frame(maxWidth: .infinity).frame(height: 270)
        }
        .padding(.horizontal, 40).padding(.top, 36).padding(.bottom, 24)
        .background(
            RadialGradient(gradient: Gradient(stops: [.init(color: Color(hex: "#16233A"), location: 0),
                                                      .init(color: Color(hex: "#0A0E16"), location: 0.46),
                                                      .init(color: .black, location: 0.8)]),
                           center: UnitPoint(x: 0.78, y: 0.4), startRadius: 0, endRadius: 620)
        )
    }

    // MARK: Families

    private var bar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(LibFamily.allCases) { f in
                    Button { family = f } label: {
                        Text(f.title).font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundColor(family == f ? LibColor.ink : LibColor.mist)
                            .padding(.horizontal, 11).padding(.vertical, 13)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(family == f ? LibColor.coral : .clear).frame(height: 2)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(family == f ? .isSelected : [])
                }
            }
            .padding(.horizontal, 36)
        }
        .background(Color.black)
        .overlay(alignment: .bottom) { Rectangle().fill(LibColor.hair).frame(height: 1) }
    }

    // MARK: Picked for Reclaim

    private var picks: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(String(localized: "lib.picks.title", defaultValue: "For Reclaim")).font(.system(size: 18, weight: .bold, design: .rounded))
                .padding(.bottom, 3)
            Text(String(localized: "lib.picks.hint", defaultValue: "The four that matter most for a Shopify brand."))
                .font(.system(size: 13, design: .rounded)).foregroundColor(LibColor.fog).padding(.bottom, 14)
            HStack(spacing: 12) {
                ForEach(LibConnector.picks.compactMap { id in LibConnector.all.first { $0.id == id } }) { c in
                    LibPick(connector: c, state: lib.state(c)) { open(c) }
                }
            }
            .padding(.bottom, 34)
        }
    }

    // MARK: The library

    private var library: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(!query.isEmpty ? String(format: String(localized: "lib.results %@", defaultValue: "Results for “%@”"), query)
                 : family == .all ? String(localized: "lib.all.title", defaultValue: "All connectors") : family.title)
                .font(.system(size: 18, weight: .bold, design: .rounded)).padding(.bottom, 3)
            Text(String(localized: "lib.all.hint", defaultValue: "The ones with a green dot are already connected."))
                .font(.system(size: 13, design: .rounded)).foregroundColor(LibColor.fog).padding(.bottom, 12)
            if list.isEmpty {
                Text(String(format: String(localized: "lib.empty %@", defaultValue: "No connector is called “%@”. Your Claude account's connectors show here as soon as you add them."), query))
                    .font(.system(size: 13.5, design: .rounded)).foregroundColor(LibColor.mist).padding(.vertical, 20)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .leading), count: 3),
                          alignment: .leading, spacing: 2) {
                    ForEach(list) { c in LibRow(connector: c, state: lib.state(c)) { open(c) } }
                }
            }
        }
    }
}

// MARK: - Pieces

/// Bobby in the middle, the connected services around him on fine threads.
private struct LibOrbit: View {
    let connected: [LibConnector]
    let total: Int

    var body: some View {
        GeometryReader { geo in
            let nodes = Array(connected.filter { LibLogo.image($0.id) != nil }.prefix(9))
            let cx = geo.size.width / 2, cy = geo.size.height / 2
            let rx = min(geo.size.width * 0.42, 200), ry = geo.size.height * 0.4
            let points = nodes.indices.map { i -> CGPoint in
                let a = Double(i) / Double(max(nodes.count, 1)) * .pi * 2 - .pi / 2
                return CGPoint(x: cx + cos(a) * rx, y: cy + sin(a) * ry)
            }
            ZStack {
                Canvas { ctx, _ in
                    for p in points {
                        var path = Path()
                        path.move(to: CGPoint(x: cx, y: cy))
                        path.addLine(to: p)
                        ctx.stroke(path, with: .linearGradient(Gradient(colors: [LibColor.coral.opacity(0.9), LibColor.blue.opacity(0.25)]),
                                                               startPoint: CGPoint(x: cx, y: cy), endPoint: p), lineWidth: 1.2)
                    }
                }
                ForEach(Array(nodes.enumerated()), id: \.element.id) { i, c in
                    LibLogo(connector: c, size: 44)
                        .shadow(color: .black.opacity(0.45), radius: 9, y: 6)
                        .position(points[i])
                        .help(c.name)
                }
                HubLiveBobby(color: "#FF7A6B", size: 96)
                    .shadow(color: LibColor.coral.opacity(0.35), radius: 15, y: 14)
                    .position(x: cx, y: cy)
                Text(String(format: String(localized: "lib.count %lld %lld", defaultValue: "%lld connected out of %lld"), connected.count, total))
                    .font(.system(size: 12.5, design: .rounded)).foregroundColor(LibColor.mist)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: String(localized: "lib.count %lld %lld", defaultValue: "%lld connected out of %lld"), connected.count, total))
    }
}

private func stateLabel(_ s: LibState) -> String? {
    switch s {
    case .on: String(localized: "lib.state.on", defaultValue: "Connected")
    case .viaClaude: String(localized: "lib.state.via", defaultValue: "Via Claude")
    case .add: nil
    }
}

private struct LibPick: View {
    let connector: LibConnector
    let state: LibState
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        let brand = Color(hex: connector.brand ?? "#FF7A6B")
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                LibLogo(connector: connector, size: 44).padding(.bottom, 24)
                Text(verbatim: connector.name).font(.system(size: 15.5, weight: .bold, design: .rounded))
                Text(connector.line).font(.system(size: 12.5, design: .rounded)).foregroundColor(LibColor.mist)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .padding(16)
            .overlay(alignment: .topTrailing) {
                Text(stateLabel(state) ?? String(localized: "lib.connect", defaultValue: "Connect"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                    .padding(14)
            }
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [brand.opacity(hover ? 0.4 : 0.3), LibColor.sky], startPoint: .topLeading, endPoint: UnitPoint(x: 0.6, y: 0.75)))
            )
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(brand.opacity(0.3)))
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct LibRow: View {
    let connector: LibConnector
    let state: LibState
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                LibLogo(connector: connector, size: 38, tick: state == .on)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: connector.name).font(.system(size: 14, weight: .semibold, design: .rounded))
                    Text(connector.line).font(.system(size: 12, design: .rounded)).foregroundColor(LibColor.fog).lineLimit(1)
                }
                Spacer(minLength: 6)
                if let label = stateLabel(state) {
                    Text(label).font(.system(size: 12, design: .rounded))
                        .foregroundColor(state == .on ? LibColor.mint : LibColor.blue)
                } else {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .overlay(Circle().strokeBorder(LibColor.hair))
                        .accessibilityLabel(String(localized: "lib.connect", defaultValue: "Connect"))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(hover ? LibColor.sky : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// The detail of a connector: what to ask it, how to plug it in, what Bobby may do with it.
private struct LibSheet: View {
    let connector: LibConnector
    let close: () -> Void
    @ObservedObject private var lib = ConnectorLibrary.shared

    private enum Way: Hashable { case cli, keys, claude, permission }
    @State private var way: Way?
    @State private var values: [String: String] = [:]
    @State private var readOnly = true
    @State private var drafts = false

    private var ways: [Way] {
        var w: [Way] = []
        if connector.cli != nil { w.append(.cli) }
        if !connector.keys.isEmpty { w.append(.keys) }
        if connector.permission != nil { w.append(.permission) }
        if connector.claudeName != nil || connector.ways.contains(where: { if case .mcp = $0 { true } else { false } }) { w.append(.claude) }
        return w
    }

    var body: some View {
        let state = lib.state(connector)
        let brand = Color(hex: connector.brand ?? "#FF7A6B")
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                LibLogo(connector: connector, size: 56).padding(.bottom, 10)
                Text(verbatim: connector.name).font(.system(size: 21, weight: .bold, design: .rounded))
                Text(connector.line).font(.system(size: 13.5, design: .rounded)).foregroundColor(LibColor.mist)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 26).padding(.bottom, 18)
            .background(LinearGradient(colors: [brand.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .topTrailing) {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 30).background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain).padding(16)
                .accessibilityLabel(String(localized: "lib.close", defaultValue: "Close"))
                .keyboardShortcut(.cancelAction)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading(String(localized: "lib.asks", defaultValue: "What you'll be able to ask him"))
                    ForEach(asks, id: \.self) { a in
                        Text(verbatim: "« \(a) »").font(.system(size: 13, design: .rounded))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 12).fill(LibColor.sky))
                            .padding(.vertical, 3)
                    }
                    heading(state == .add ? String(localized: "lib.how.add", defaultValue: "How to connect it")
                            : String(localized: "lib.how.on", defaultValue: "How it's connected"))
                    if state == .add { choices } else { current(state) }
                    if connector.ways.contains(where: { if case .builtin = $0 { false } else if case .app = $0 { false } else if case .permission = $0 { false } else { true } }) {
                        toggle(String(localized: "lib.readonly", defaultValue: "Read only"), $readOnly)
                        toggle(String(localized: "lib.drafts", defaultValue: "Allow drafts"), $drafts)
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 20)
            }

            if let cta = cta(state) {
                Button(action: cta.1) {
                    Text(cta.0).font(.system(size: 14, weight: .bold, design: .rounded))
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 12).fill(state == .add ? LibColor.coral : Color.white.opacity(0.08)))
                        .foregroundColor(state == .add ? Color(hex: "#1C0E0B") : LibColor.ink)
                }
                .buttonStyle(.plain).disabled(!ctaEnabled(state))
                .opacity(ctaEnabled(state) ? 1 : 0.5)
                .padding(.horizontal, 24).padding(.bottom, 24)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(hex: "#0B0F16"))
        .overlay(alignment: .leading) { Rectangle().fill(LibColor.hair).frame(width: 1) }
        .onAppear(perform: load)
        .onChange(of: connector.id) { _, _ in load() }
        .onChange(of: readOnly) { _, v in UserDefaults.standard.set(v, forKey: "lib.\(connector.id).readOnly") }
        .onChange(of: drafts) { _, v in UserDefaults.standard.set(v, forKey: "lib.\(connector.id).drafts") }
    }

    private var asks: [String] {
        connector.asks.isEmpty
            ? [String(format: String(localized: "lib.ask.default %@", defaultValue: "What changed on %@ this week?"), connector.name)]
            : connector.asks
    }

    private func load() {
        way = ways.first
        values = [:]
        readOnly = ConnectorLibrary.readOnly(connector.id)
        drafts = ConnectorLibrary.drafts(connector.id)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 13.5, weight: .semibold, design: .rounded)).padding(.top, 18).padding(.bottom, 6)
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.system(size: 13.5, design: .rounded)).foregroundColor(LibColor.mist)
            Spacer()
            Toggle(title, isOn: value).toggleStyle(.switch).tint(LibColor.mint).labelsHidden()
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder private var choices: some View {
        ForEach(ways, id: \.self) { w in
            Button { way = w } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: way == w ? "largecircle.fill.circle" : "circle")
                        .foregroundColor(way == w ? LibColor.coral : LibColor.fog).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(w)).font(.system(size: 13.5, weight: .semibold, design: .rounded)).foregroundColor(LibColor.ink)
                        Text(detail(w)).font(.system(size: 12.5, design: .rounded)).foregroundColor(LibColor.mist)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottom) { Rectangle().fill(LibColor.hair).frame(height: 1) }
            if w == .keys && way == .keys {
                ForEach(connector.keys, id: \.self) { key in
                    SecureField(keyLabel(key), text: Binding(get: { values[key] ?? "" }, set: { values[key] = $0 }))
                        .textFieldStyle(.plain).font(.system(size: 13, design: .monospaced))
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 10).fill(LibColor.sky))
                        .padding(.top, 8)
                }
            }
        }
    }

    private func current(_ state: LibState) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark").foregroundColor(LibColor.mint).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(stateLabel(state) ?? "").font(.system(size: 13.5, weight: .semibold, design: .rounded))
                Text(state == .viaClaude ? String(localized: "lib.via.detail", defaultValue: "It comes from your Claude account. You manage it on claude.ai.")
                     : String(localized: "lib.on.detail", defaultValue: "Bobby already uses it."))
                    .font(.system(size: 12.5, design: .rounded)).foregroundColor(LibColor.mist)
            }
        }
        .padding(.vertical, 10)
    }

    private func title(_ w: Way) -> String {
        switch w {
        case .cli: String(localized: "lib.way.cli", defaultValue: "Official tool, recommended")
        case .keys: String(localized: "lib.way.keys", defaultValue: "With a key")
        case .claude: String(localized: "lib.way.claude", defaultValue: "Through your Claude account")
        case .permission: String(localized: "lib.way.permission", defaultValue: "Mac permission")
        }
    }

    private func detail(_ w: Way) -> String {
        switch w {
        case .cli: String(localized: "lib.way.cli.detail", defaultValue: "Bobby installs it, then you sign in in your browser. Bobby never sees your password.")
        case .keys: String(localized: "lib.way.keys.detail", defaultValue: "You paste it yourself; it stays in your Mac's Keychain.")
        case .claude: String(localized: "lib.way.claude.detail", defaultValue: "You add it on claude.ai and it shows here on its own.")
        case .permission: String(localized: "lib.way.permission.detail", defaultValue: "macOS asks you once.")
        }
    }

    private func keyLabel(_ key: String) -> String {
        key.hasSuffix("-url") ? String(localized: "lib.key.url", defaultValue: "Address (https://…)")
            : key.hasSuffix("-secret") ? String(localized: "lib.key.secret", defaultValue: "Secret")
            : String(localized: "lib.key.key", defaultValue: "Key")
    }

    private func ctaEnabled(_ state: LibState) -> Bool {
        guard state == .add, way == .keys else { return true }
        return connector.keys.allSatisfy { !(values[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private func cta(_ state: LibState) -> (String, () -> Void)? {
        switch state {
        case .add:
            guard let way else { return nil }
            let label = String(format: String(localized: "lib.cta.connect %@", defaultValue: "Connect %@"), connector.name)
            return (label, {
                switch way {
                case .cli: lib.connectCLI(connector)
                case .keys:
                    for key in connector.keys {
                        KeychainStore.shared.set(key, value: (values[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    values = [:]
                    lib.refresh()
                case .claude: ConnectorLibrary.openClaudeConnectors()
                case .permission:
                    if let p = connector.permission { Task { await p.request(); lib.refresh() } }
                }
            })
        case .viaClaude:
            return (String(localized: "lib.cta.manage", defaultValue: "Manage on claude.ai"), { ConnectorLibrary.openClaudeConnectors() })
        case .on:
            let hasKeys = !connector.keys.isEmpty && connector.keys.allSatisfy { KeychainStore.shared.get($0) != nil }
            let canLogout = connector.cli.map { !$0.logout.isEmpty && $0.loggedIn != nil } ?? false
            guard hasKeys || canLogout || connector.permission != nil else { return nil }
            return (String(localized: "lib.cta.disconnect", defaultValue: "Disconnect"), { lib.disconnect(connector) })
        }
    }
}
#endif
