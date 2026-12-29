import SwiftUI

/// Tamanhos das fotos de canal, os mesmos em toda a app
enum AvatarSize {
    static let row: CGFloat = 24       // listas (barra lateral, destaques pequenos)
    static let card: CGFloat = 36      // cartões de vídeo, comentários, contas
    static let header: CGFloat = 40    // por baixo do vídeo
    static let tile: CGFloat = 56      // canais em destaque (pesquisa, Subscrições)
}

@MainActor
private final class SidebarState: ObservableObject {
    @Published var showAll = false
}

/// Barra lateral opcional (⌘0), para quem prefere o estilo do site: as secções, a biblioteca e os canais
/// subscritos com a foto e um ponto azul quando há vídeos novos.
struct LibrarySidebar: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject private var subs = SubscribedChannels.shared
    @StateObject private var state = SidebarState()
    static let width: CGFloat = 236
    private let collapsedCount = 8

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach([Destination.home, .subscriptions, .shorts], id: \.self) { row($0) }
                section("Biblioteca")
                ForEach([Destination.history, .watchLater, .liked, .playlists, .stats], id: \.self) { row($0) }
                section("Subscrições")
                if browser.home.loggedIn { SidebarGroups(model: browser.pages) }
                channels
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.automatic)
        .frame(width: Self.width)
        .background(.primary.opacity(0.025))
        .onAppear { load() }
        .task { await subs.loadRecencyIfNeeded(store: browser.webView.configuration.websiteDataStore) }
        .onChange(of: browser.home.loggedIn) { load() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Barra lateral")
    }

    private func load() {
        if browser.home.loggedIn { subs.refresh(store: browser.webView.configuration.websiteDataStore) }
    }

    @ViewBuilder private var channels: some View {
        if !browser.home.loggedIn {
            Button { browser.signIn() } label: {
                Label("Inicia sessão para veres os teus canais", systemImage: "person.crop.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 10).padding(.vertical, 6)
            }
            .buttonStyle(.plain)
        } else if !subs.loaded {
            ForEach(0..<6, id: \.self) { _ in
                HStack(spacing: 12) {
                    Circle().fill(.primary.opacity(0.08)).frame(width: AvatarSize.row, height: AvatarSize.row)
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: 110, height: 11)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
            }
            .shimmer()
        } else {
            // primeiro os que têm vídeos por ver, do que publicou há menos tempo para o mais antigo
            let sorted = subs.recency.sorted(subs.channels, new: subs.newAtLoad)
            let list = state.showAll ? sorted : Array(sorted.prefix(collapsedCount))
            ForEach(list) { channelRow($0) }
            if subs.channels.count > collapsedCount {
                SidebarRow(selected: false, action: { withAnimation(.smooth(duration: 0.25)) { state.showAll.toggle() } }) {
                    Image(systemName: state.showAll ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: AvatarSize.row)
                    if state.showAll { Text("Mostrar menos") } else { Text("Mostrar mais (\(subs.channels.count - collapsedCount))") }
                }
            }
        }
    }

    private func section(_ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().padding(.vertical, 10).padding(.horizontal, 6)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func row(_ d: Destination) -> some View {
        SidebarRow(selected: current == d, action: {
            if d == .subscriptions { browser.pages.pickGroup(nil, store: browser.webView.configuration.websiteDataStore) }   // todas, não o grupo
            browser.go(d)
        }) {
            Image(systemName: d.symbol)
                .font(.system(size: 14))
                .frame(width: AvatarSize.row)
            Text(d.title)
        }
    }

    private func channelRow(_ c: SubChannel) -> some View {
        SidebarRow(selected: currentChannel == c.path.lowercased(), action: { browser.openChannel(c.path, name: c.name) }) {
            ChannelAvatar(url: c.avatar, name: c.name, size: AvatarSize.row)
            Text(c.name)
            Spacer(minLength: 4)
            if c.hasNew {
                Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                    .accessibilityLabel("Vídeos novos")
            }
        }
        .help(c.name)
    }

    /// Onde se está (para realçar a linha certa)
    private var current: Destination? {
        if browser.showingHome { return .home }
        switch browser.nativePage {
        case .subscriptions?: return .subscriptions
        case .stats?: return .stats
        case .list(_, let p)?: return Destination.allCases.first { $0.path == p }
        default: return browser.lightVideo != nil && browser.shortsMode ? .shorts : nil
        }
    }

    private var currentChannel: String? {
        if case .channel(let p, _)? = browser.nativePage { return p.lowercased() }
        return nil
    }
}

/// Os teus grupos de canais: abrem as Subscrições já filtradas
private struct SidebarGroups: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: PageModel
    @ObservedObject private var groups = SubGroups.shared

    var body: some View {
        ForEach(groups.groups) { g in
            SidebarRow(selected: browser.nativePage == .subscriptions && model.group?.id == g.id, action: { browser.openGroup(g) }) {
                Image(systemName: "folder").font(.system(size: 14)).frame(width: AvatarSize.row)
                Text(g.name)
            }
            .help(g.name)
        }
    }
}

private struct SidebarRow<Content: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) { content() }
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.primary.opacity(selected ? 0.1 : (hover.on ? 0.05 : 0)), in: .rect(cornerRadius: 8))
                .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
