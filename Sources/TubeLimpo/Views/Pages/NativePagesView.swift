import SwiftUI
import WebKit

struct NativePageView: View {
    @EnvironmentObject var browser: Browser
    let page: NativePage
    @ObservedObject var model: PageModel

    @AppStorage(Pref.cardSize, store: TestMode.defaults) private var cardSize = CardSize.medium
    @AppStorage(Pref.listLayout, store: TestMode.defaults) private var listLayout = false
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: cardSize.minimum, maximum: cardSize.maximum), spacing: CardSize.spacing, alignment: .top)] }
    /// Largura da página: para as filas horizontais terem cartões do tamanho dos da grelha
    @StateObject private var width = PageWidth()
    @StateObject private var groupEditor = GroupEditorState()
    private var pageWidth: CGFloat { width.value }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 24) {
                if case .channel = page {
                    ChannelHeader(info: model.channel, fallbackTitle: page.title, path: channelPath,
                                  showsTabs: !model.tabs.isEmpty || channelLoading, loading: channelLoading, nameKnown: channelNameKnown)
                    if !model.tabs.isEmpty { ChannelTabBar(model: model).padding(.top, 8) }
                    else if channelLoading { ChannelTabBarPlaceholder().padding(.top, 8) }
                } else if page.playlistId != nil {
                    PlaylistHeader(page: page, model: model, compact: pageWidth < 860)
                    if model.videos.count > 1 { PlaylistFilterBar(page: page, model: model) }
                } else {
                    HStack(spacing: 16) {
                        Text(page.title)
                            .font(.system(size: 34, weight: .bold))
                            .tracking(-0.7)
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        if page.hasListLayout, browser.home.loggedIn { SelectButton(); LayoutPicker() }
                    }
                    .padding(.horizontal, 40)
                    if page == .library, browser.home.loggedIn { LibraryShortcuts(model: model) }
                    if case .search = page { SearchFilterBar(filter: model.filter) }
                    if case .list(_, "/feed/history") = page { HistoryBar().padding(.horizontal, 40) }
                    if case .subscriptions = page, browser.home.loggedIn {
                        SubscriptionBar(model: model, editor: groupEditor)
                        SubscriptionChannelsRow(model: model, editor: groupEditor)
                    }
                }

                switch model.phase {
                case _ where page == .stats: StatsView(wide: pageWidth >= 900)
                case .failed(let msg):
                    StateView(symbol: "wifi.exclamationmark", title: L("Não foi possível carregar %@", page.title),
                              message: msg, tint: .orange) {
                        Button("Tentar novamente", systemImage: "arrow.clockwise") { browser.reload() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 40)
                case .loaded where !model.tabs.isEmpty:
                    ChannelTabContent(model: model, columns: columns)
                case .loaded where model.videos.isEmpty && model.shelves.isEmpty && model.channels.isEmpty && model.shorts.isEmpty:
                    StateView(symbol: emptySymbol, title: emptyTitle, message: emptyText) {
                        if signedOut {
                            Button("Iniciar sessão", systemImage: "person.crop.circle") { browser.signIn() }
                                .buttonStyle(.borderedProminent)
                        } else if let id = page.playlistId, id != "WL", id != "LL" {
                            Button("Abrir no YouTube", systemImage: "arrow.up.right.square") { browser.openWebPath("/playlist?list=" + id) }
                                .buttonStyle(.bordered)
                        } else if case .search = page {
                            Button("Voltar ao Início", systemImage: "house") { browser.go(.home) }
                                .buttonStyle(.bordered)
                        }
                    }
                        .padding(.top, 40)
                case .loaded:
                    if !model.shelves.isEmpty {
                        VStack(alignment: .leading, spacing: 40) {
                            ForEach(model.shelves) { ShelfRow(shelf: $0) }
                        }
                    } else if case .search = page, model.filter.kind == .channels {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280, maximum: 420), spacing: 12)], alignment: .leading, spacing: 12) {
                            ForEach(model.channels) { ChannelResultCard(channel: $0) }
                        }
                        .padding(.horizontal, 40)
                    } else if page.playlistId != nil {
                        let trigger = Set(model.listVideos.suffix(4).map(\.id))
                        if model.loadingAll, !model.listFilter.isDefault {
                            PlaylistPlaceholder()   // a ordem só está certa com a lista toda
                        } else if model.listVideos.isEmpty {
                            StateView(symbol: "line.3.horizontal.decrease.circle", title: L("Nenhum vídeo com estes filtros"), message: "") {
                                Button("Limpar filtros") { model.setListFilter(PlaylistFilter(), store: browser.webView.configuration.websiteDataStore) }.buttonStyle(.bordered)
                            }
                            .padding(.top, 24)
                        } else {
                        if model.next != nil, !model.listFilter.isDefault {
                            HStack(spacing: 10) {
                                Label("Só foi possível ler parte da playlist.", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                                Button("Tentar novamente") { model.setListFilter(model.listFilter, store: browser.webView.configuration.websiteDataStore) }.buttonStyle(.bordered)
                            }
                            .font(.system(size: 13)).padding(.horizontal, 40)
                        }
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(model.listVideos.enumerated()), id: \.element.id) { i, v in
                                PlaylistRow(video: v, number: i + 1) { browser.playFromPlaylist(v) }
                                    .id(v.id)
                                    .onAppear { if trigger.contains(v.id) { loadNext() } }
                            }
                        }
                        .padding(.horizontal, 28)   // o realce sai da margem; os números ficam alinhados com a capa
                        }
                        nextPageSpinner
                    } else if case .search(let q) = page {
                        searchResults(browser.searchLayout(q, columns: columnCount))
                    } else {
                        if model.channelFilter != nil, model.channelVideos == nil {
                            // a buscar os vídeos do canal
                            if asList { ListPlaceholder() } else { GridPlaceholder(columns: columns) }
                        } else if page == .subscriptions, model.visibleVideos.isEmpty, !model.loadingNext,
                                  model.channelFilter == nil || model.hideWatched && model.channelVideos?.isEmpty == false {
                            // tudo escondido pelas escolhas desta pessoa
                            StateView(symbol: model.hideWatched ? "checkmark.circle" : "rectangle.stack",
                                      title: model.hideWatched ? L("Já viste tudo o que está aqui") : L("Sem vídeos recentes neste grupo"),
                                      message: model.hideWatched ? L("Os vídeos vistos estão escondidos.") : model.next == nil ? "" : L("Carrega mais para procurar vídeos mais antigos.")) {
                                if model.hideWatched { Button("Mostrar os vistos") { model.hideWatched = false }.buttonStyle(.bordered) }
                            }
                            .padding(.top, 24)
                        } else if let c = model.channelFilter, model.visibleVideos.isEmpty {
                            // nas Subscrições só vêm os vídeos recentes: o resto está na página do canal
                            StateView(symbol: "rectangle.stack", title: L("Sem vídeos recentes de %@", c.name),
                                      message: L("Não foi possível carregar os vídeos deste canal.")) {
                                Button("Abrir o canal", systemImage: "person.crop.square") { browser.openChannel(c.path, name: c.name) }
                                    .buttonStyle(.borderedProminent)
                            }
                            .padding(.top, 24)
                        }
                        LazyVGrid(columns: asList ? [GridItem(.flexible())] : columns, alignment: .leading, spacing: asList ? 0 : 32) {
                            if let sections = model.sections {
                                let trigger = Set(sections.flatMap(\.videos).suffix(4).map(\.id))
                                ForEach(sections) { s in
                                    Section { videoCards(s.videos, trigger: trigger) } header: { sectionHeader(s.title, first: s.id == sections.first?.id) }
                                }
                            } else {
                                videoCards(model.visibleVideos)
                            }
                        }
                        .padding(.horizontal, asList ? 28 : 40)   // na lista o realce sai da margem; as miniaturas ficam alinhadas com o título
                        nextPageSpinner
                        // com poucos vídeos à vista o fim da lista já apareceu e nada pede a página seguinte
                        if page == .subscriptions, model.channelFilter == nil,
                           model.next != nil, !model.loadingNext, model.visibleVideos.count < 12 {
                            Button("Carregar mais") { loadNext() }.buttonStyle(.bordered).buttonBorderShape(.capsule).frame(maxWidth: .infinity)
                        }
                    }
                default:
                    if case .search = page, model.filter.kind == .shorts { ShortsPlaceholder() }
                    else if page.playlistId != nil { PlaylistPlaceholder() }
                    else if asList { ListPlaceholder() }
                    else { GridPlaceholder(columns: columns) }
                }
            }
            .padding(.top, 16)
            .padding(.bottom, browser.selection == nil ? 40 : 100)   // a última linha não fica por baixo da barra
        }
        .remembersScroll(key: page.scrollKey(filter: model.filter), ready: model.phase == .loaded)
        // a posição também: andar entre duas cópias do mesmo vídeo não muda o vídeo escolhido
        .onChange(of: [browser.keySelection ?? "", "\(browser.keyPosition?.row ?? -1)"]) {
            let rows = browser.navigationRows()
            guard browser.nativePage == page, let id = browser.keySelection, let pos = browser.currentKeyPosition(in: rows) else { return }
            // pesquisa: as filas horizontais têm âncora própria (o mesmo vídeo pode estar na grelha)
            if case .search(let q) = page {
                let l = browser.searchLayout(q, columns: browser.gridColumns)
                let anchor = !l.mine.isEmpty && !l.gridIsShorts && pos.row == l.mineRow(columns: browser.gridColumns) ? "search-mine"
                    : !l.shorts.isEmpty && !l.gridIsShorts && pos.row == l.shortsRow(columns: browser.gridColumns) ? "search-shorts" : id
                withAnimation(.smooth) { proxy.scrollTo(anchor, anchor: .center) }
                return
            }
            // Início do canal: o mesmo vídeo pode estar em várias filas; desce até à fila escolhida
            if let p = model.tabPages[model.tab], !p.sections.isEmpty, let row = browser.keyPosition?.row {
                withAnimation(.smooth) { proxy.scrollTo("shelf-\(row)", anchor: .center) }
                return
            }
            withAnimation(.smooth) { proxy.scrollTo(id, anchor: .center) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width.value = $0; browser.gridWidth = $0 }
        // Subscrições e canais: os vídeos já vistos ficam apagados, para os novos saltarem à vista
        .environment(\.dimWatched, page.dimsWatched)
        .environment(\.pageChannel, pageChannel)
        // Histórico: ✕ em cada cartão ao passar o rato
        .environment(\.removesFromHistory, browser.onHistoryPage)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
    }

    private var pageChannel: String? {
        guard case .channel = page else { return nil }
        return model.channel?.title ?? page.title
    }

    private var channelLoading: Bool {
        guard model.channel == nil else { return false }
        switch model.phase { case .idle, .loading: return true; default: return false }
    }
    private var channelNameKnown: Bool { if case .channel(_, let n) = page { !n.isEmpty } else { true } }

    /// Subscrições e Histórico em lista
    private var asList: Bool { listLayout && page.hasListLayout }

    private var columnCount: Int { cardSize.columns(in: pageWidth) }

    /// Cartões da grelha; um dos últimos a aparecer pede a página seguinte
    private func videoCards(_ videos: [Video], trigger: Set<String>? = nil) -> some View {
        let trigger = trigger ?? Set(videos.suffix(4).map(\.id))
        return ForEach(videos) { v in
            Group { if asList { VideoListRow(video: v) } else { VideoCard(video: v, width: nil) } }
                .id(v.id)
                .onAppear { if trigger.contains(v.id) { loadNext() } }
        }
    }

    private func sectionHeader(_ title: String, first: Bool) -> some View {
        Text(title)
            .font(.system(size: 22, weight: .bold))
            .tracking(-0.4)
            .padding(.top, first ? 0 : asList ? 28 : 16)
            .padding(.bottom, asList ? 8 : -12)   // mais perto dos seus vídeos do que dos do dia anterior
            .padding(.leading, asList ? 12 : 0)
            .accessibilityAddTraits(.isHeader)
    }

    private func loadNext() { model.loadNext(store: browser.webView.configuration.websiteDataStore) }

    @ViewBuilder private var nextPageSpinner: some View {
        if model.loadingNext {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 8)
        }
    }

    /// Resultados da pesquisa: canais, duas linhas de vídeos, do teu histórico, Shorts e o resto
    @ViewBuilder private func searchResults(_ l: SearchLayout) -> some View {
        let row = browser.keySelection == nil ? nil : browser.keyPosition?.row
        let col = browser.keyPosition?.col
        if l.gridIsShorts {
            let trigger = Set(l.grid.suffix(4).map(\.id))
            ShortsGrid(videos: l.grid) { v in if trigger.contains(v.id) { loadNext() } }
        } else {
            let mineRow = l.mineRow(columns: columnCount), shortsRow = l.shortsRow(columns: columnCount)
            if model.filter.isDefault, !model.channels.isEmpty {
                ChannelResultsRow(channels: Array(model.channels.prefix(3)))
            }
            Group {
                if !l.top.isEmpty {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 32) { videoCards(l.top) }
                        .padding(.horizontal, 40)
                }
                if !l.mine.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Do teu histórico")
                            .font(.system(size: 17, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                            .padding(.horizontal, 40)
                        // do tamanho dos resultados por baixo: parece uma só grelha
                        ArrowScrollRow(count: l.mine.count, spacing: 24, verticalPadding: 8, arrowBottomPadding: 60, selected: row == mineRow ? col : nil) { i in
                            VideoCard(video: l.mine[i], width: cardSize.columnWidth(in: pageWidth))
                        }
                    }
                    .environment(\.keyRowActive, row == mineRow)
                    .id("search-mine")
                }
                if !l.shorts.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Shorts").font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                            Spacer()
                            Button("Ver tudo") { browser.setSearchFilter(SearchFilter(kind: .shorts)) }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(L("Ver todos os Shorts"))
                        }
                        .padding(.horizontal, 40)
                        ArrowScrollRow(count: l.shorts.count, spacing: 16, verticalPadding: 8, arrowBottomPadding: 60, selected: row == shortsRow ? col : nil) { i in
                            ShortTile(video: l.shorts[i], width: cardSize.short) { browser.openShorts(l.shorts, at: i) }
                        }
                    }
                    .id("search-shorts")
                }
                if !l.top.isEmpty, !l.grid.isEmpty {
                    Text("Mais resultados").font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader).padding(.horizontal, 40).padding(.bottom, -12)
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 32) { videoCards(l.grid) }
                    .padding(.horizontal, 40)
            }
            // o mesmo vídeo pode estar no histórico e nos resultados: só fica marcado o da linha escolhida
            .environment(\.keyRowActive, l.mine.isEmpty || row != mineRow)
        }
        nextPageSpinner
    }

    private var channelPath: String { if case .channel(let p, _) = page { p } else { "/" } }

    /// Páginas pessoais (subscrições, biblioteca, listas) precisam de sessão; pesquisa e canais não.
    private var signedOut: Bool {
        !browser.home.loggedIn && !(page.key.hasPrefix("search:") || page.key.hasPrefix("channel:"))
    }

    private var emptyTitle: String {
        if signedOut { return "Inicia sessão no YouTube" }
        switch page {
        case .search(let q): return L("Sem resultados para “%@”", String(describing: q))
        case .subscriptions: return L("Sem vídeos novos")
        case .library: return L("A tua biblioteca está vazia")
        case .stats: return ""
        case .list(let t, _): return L("Ainda não há nada em “%@”", String(describing: t))
        case .channel: return L("Este canal ainda não tem vídeos")
        }
    }
    private var emptySymbol: String {
        if case .search = page { return "magnifyingglass" }
        return signedOut ? "person.crop.circle" : "tray"
    }
    private var emptyText: String {
        if signedOut {
            return L("Para veres as tuas subscrições, histórico e listas. Usa o botão Biblioteca e depois Iniciar sessão.")
        }
        switch page {
        case .search: return L("Experimenta outras palavras.")
        case .subscriptions: return L("Os vídeos dos canais que segues aparecem aqui.")
        case .library: return L("O que vires, guardares ou marcares com Gosto aparece aqui.")
        case .stats: return ""
        case .list(_, let p) where p.contains("WL"): return L("Os vídeos que guardares para ver depois aparecem aqui.")
        case .list(_, let p) where p.contains("LL"): return L("Os vídeos em que carregares em Gosto aparecem aqui.")
        case .list where page.playlistId != nil: return L("Pode ser privada ou ainda não ter vídeos.")
        case .list: return L("Os vídeos que vires aparecem aqui.")
        case .channel: return L("Abre a página completa para veres o resto do canal.")
        }
    }
}

/// Subscrições: fila com as fotos dos canais. Carregar numa mostra só os vídeos desse canal;
/// o número azul diz quantos vídeos de hoje ainda não viste (sai ao abrir o canal).
struct SubscriptionChannelsRow: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: PageModel
    @ObservedObject var editor: GroupEditorState
    @ObservedObject private var subs = SubscribedChannels.shared
    @ObservedObject private var groups = SubGroups.shared

    /// Primeiro os que têm vídeos por ver, do que publicou há menos tempo para o mais antigo (a ordem não muda
    /// ao abrir um canal, para o escolhido não saltar para outro sítio da fila)
    private var ordered: [SubChannel] {
        let mine = model.group.map { g in subs.channels.filter { g.channels.contains($0.id) } } ?? subs.channels
        return model.recency.sorted(mine, new: subs.newAtLoad)
    }

    var body: some View {
        let list = ordered
        // sempre um contentor (um Group vazio não chega a aparecer e o pedido dos canais nunca arrancava)
        VStack(alignment: .leading, spacing: 0) {
            if list.isEmpty && !subs.loaded && model.group == nil {
                // a carregar: o mesmo espaço da fila, para os vídeos não saltarem quando ela chega
                HStack(spacing: 8) {
                    ForEach(0..<10, id: \.self) { _ in
                        VStack(spacing: 6) {
                            Circle().fill(.primary.opacity(0.08)).frame(width: AvatarSize.tile, height: AvatarSize.tile).padding(4)
                            RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(0.06)).frame(width: 52, height: 10)
                        }
                        .frame(width: 76)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 4)
                .shimmer()
            } else if !list.isEmpty {
                ArrowScrollRow(count: list.count + 1, spacing: 8, verticalPadding: 4, compact: true) { i in
                    if i == 0 {
                        tile(selected: model.channelFilter == nil, title: L("Todos"), new: 0, label: "Todos os canais") {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 20, weight: .medium))
                                .frame(width: AvatarSize.tile, height: AvatarSize.tile)
                                .background(.primary.opacity(0.08), in: Circle())
                        } action: { model.pickChannel(nil, store: store) }
                    } else {
                        let c = list[i - 1]
                        tile(selected: model.channelFilter?.id == c.id, title: c.name, new: c.hasNew ? model.recency.newToday(c) : 0, label: c.name) {
                            ChannelAvatar(url: c.avatar, name: c.name, size: AvatarSize.tile)
                        } action: {
                            model.pickChannel(model.channelFilter?.id == c.id ? nil : c, store: store)
                            subs.markSeen(path: c.path)
                        }
                        .contextMenu {
                            Button("Abrir o canal", systemImage: "person.crop.square") { browser.openChannel(c.path, name: c.name) }
                            Divider()
                            ForEach(groups.groups) { g in
                                Toggle(g.name, isOn: Binding(get: { g.channels.contains(c.id) }, set: { _ in
                                    groups.toggle(c, in: g)
                                    // o grupo aberto mudou: volta a filtrar
                                    if model.group?.id == g.id, let now = groups.groups.first(where: { $0.id == g.id }) { model.pickGroup(now, store: store) }
                                }))
                            }
                            Button("Novo grupo com este canal…", systemImage: "plus") { editor.editing = SubGroup(name: "", channels: [c.id]) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.smooth(duration: 0.2), value: model.channelFilter)
        .animation(.smooth(duration: 0.25), value: subs.loaded)
        .task { subs.refresh(store: browser.webView.configuration.websiteDataStore) }
    }

    private var store: WKWebsiteDataStore { browser.webView.configuration.websiteDataStore }

    private func tile<Img: View>(selected: Bool, title: String, new: Int, label: String,
                                 @ViewBuilder image: () -> Img, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.smooth(duration: 0.2)) { action() } }) {
            VStack(spacing: 6) {
                image()
                    .overlay(Circle().strokeBorder(.primary, lineWidth: selected ? 3 : 0).padding(-4))   // o canal escolhido
                    .overlay(alignment: .topTrailing) {
                        if new > 0 {
                            Text(verbatim: new > 9 ? "9+" : "\(new)")
                                .font(.system(size: 11, weight: .bold)).monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Color.accentColor, in: Capsule())
                                .padding(2)
                                .background(Color.appBackground, in: Capsule())   // recorte à volta, para se separar da foto
                                .offset(x: 5, y: -4)
                        }
                    }
                    .padding(4)
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected || new > 0 ? .primary : .secondary)
                    .lineLimit(1)
                    .frame(width: 76)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .help(label)
        .accessibilityLabel(new > 0 ? L("%@, vídeos novos hoje: %@", label, "\(new)") : label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

@MainActor
private final class PageWidth: ObservableObject { @Published var value: CGFloat = 1200 }

/// Cartões cinzentos enquanto a página carrega
struct GridPlaceholder: View {
    let columns: [GridItem]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 32) {
            ForEach(0..<8, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.06)).aspectRatio(16 / 9, contentMode: .fit)
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: 200, height: 15)
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.04)).frame(width: 120, height: 13)
                }
            }
        }
        .shimmer()
        .padding(.horizontal, 40)
    }
}

/// O mesmo, com a forma dos Shorts
struct ShortsPlaceholder: View {
    @AppStorage(Pref.cardSize, store: TestMode.defaults) private var cardSize = CardSize.medium
    var body: some View {
        LazyVGrid(columns: ShortsGrid.items(cardSize), alignment: .leading, spacing: 24) {
            ForEach(0..<10, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(0.06)).frame(width: cardSize.short, height: cardSize.short * 16 / 9)
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: cardSize.short * 0.8, height: 14)
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.04)).frame(width: 90, height: 12)
                }
            }
        }
        .shimmer()
        .padding(.horizontal, 40)
    }
}
