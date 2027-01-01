import SwiftUI
import WebKit

/// Páginas desenhadas pela app (sem o site do YouTube): muito menos RAM e CPU.
enum NativePage: Hashable {
    case subscriptions
    case library
    case stats
    case list(title: String, path: String)
    case search(String)
    case channel(path: String, name: String)

    static func isChannelPath(_ path: String) -> Bool {
        path.hasPrefix("/@") || path.hasPrefix("/channel/") || path.hasPrefix("/c/") || path.hasPrefix("/user/") || path == "/gaming"
    }

    /// Id da playlist, se esta página for uma playlist ("/playlist?list=…")
    var playlistId: String? {
        guard case .list(_, let p) = self, let c = URLComponents(string: p), c.path == "/playlist" else { return nil }
        return c.queryItems?.first { $0.name == "list" }?.value
    }

    var title: String {
        switch self {
        case .subscriptions: L("Subscrições")
        case .library: L("Biblioteca")
        case .stats: L("Estatísticas")
        case .list(let t, _): t
        case .search(let q): "“\(q)”"
        case .channel(_, let name): name.isEmpty ? L("Canal") : name
        }
    }

    /// Chave da posição na página: a pesquisa conta com os filtros
    func scrollKey(filter: SearchFilter) -> String {
        if case .search = self { return key + "|" + filter.code }
        return key
    }

    var key: String {
        switch self {
        case .subscriptions: "subs"
        case .library: "library"
        case .stats: "stats"
        case .list(_, let p): "list:" + p
        case .search(let q): "search:" + q
        case .channel(let p, _): "channel:" + p
        }
    }

    /// Separador da barra que fica realçado
    var tab: Destination? {
        switch self {
        case .subscriptions: .subscriptions
        case .library, .stats, .list: .you
        case .search, .channel: nil
        }
    }

    /// Páginas do YouTube que têm versão nativa
    static func forPath(_ path: String) -> NativePage? {
        switch path {
        case "/feed/subscriptions": return .subscriptions
        case "/feed/you", "/feed/library": return .library
        case Destination.stats.path: return .stats
        case "/feed/history": return .list(title: L("Histórico"), path: path)
        case "/playlist?list=WL": return .list(title: L("Ver mais tarde"), path: path)
        case "/playlist?list=LL": return .list(title: L("Vídeos de que gostei"), path: path)
        case "/feed/playlists": return .list(title: L("Playlists"), path: path)
        default: break
        }
        let base = path.split(separator: "?").first.map(String.init) ?? path
        let parts = base.split(separator: "/")
        // "/@canal/videos" → "/@canal"
        if base.hasPrefix("/@"), let h = parts.first { return .channel(path: "/" + h, name: "") }
        if base.hasPrefix("/channel/") || base.hasPrefix("/c/") || base.hasPrefix("/user/"), parts.count >= 2 {
            return .channel(path: "/" + parts[0] + "/" + parts[1], name: "")
        }
        if base == "/gaming" { return .channel(path: "/gaming", name: L("Jogos")) }
        // qualquer playlist; os Mixes ("RD…") não têm página: tocam
        if base == "/playlist", let id = URLComponents(string: path)?.queryItems?.first(where: { $0.name == "list" })?.value,
           Browser.isPlaylistId(id), !id.hasPrefix("RD") {
            return id == "WL" || id == "LL" ? forPath("/playlist?list=" + id) : .list(title: L("Playlist"), path: "/playlist?list=" + id)
        }
        return nil
    }
}

@MainActor
final class PageModel: ObservableObject {
    @Published var phase: HomeModel.Phase = .idle
    @Published var videos: [Video] = [] { didSet { updateFeed(); updateList() } }
    @Published var shelves: [Shelf] = []
    @Published var channel: ChannelInfo?
    /// Canais que correspondem à pesquisa (mostrados antes dos vídeos)
    @Published var channels: [ChannelResult] = []
    /// Capa, autor e descrição da playlist aberta
    @Published private(set) var playlist: PlaylistInfo?
    /// Playlist aberta: ordem, filtros e os vídeos que ficam à vista
    @Published private(set) var listFilter = PlaylistFilter()
    @Published private(set) var listVideos: [Video] = []
    /// A ler a playlist inteira (para ordenar ou filtrar não chegam os primeiros 100)
    @Published private(set) var loadingAll = false
    private var loadAllRun = 0
    private var loadRun = 0
    /// Biblioteca: "606 vídeos" em cada atalho
    @Published private(set) var libraryCounts: [Destination: String] = [:]
    /// Shorts da pesquisa: uma fila em "Tudo", a grelha inteira no filtro "Shorts"
    @Published private(set) var shorts: [Video] = []
    /// Token da página seguinte (pesquisa, Subscrições, Histórico, playlists); nil = já está tudo
    @Published private(set) var next: String? { didSet { updateFeed() } }

    // Subscrições por dia. As datas leem-se uma vez por página recebida, não a cada desenho do ecrã
    private var feed = SubscriptionFeed([], complete: true)
    private var feedDate = Date()   // "há 16 h" conta a partir de quando a lista chegou
    /// A ordem dos canais fica a da chegada: não muda ao carregar mais nem ao abrir um canal
    @Published private(set) var recency = ChannelRecency()

    private func updateFeed() {
        if current == "subs" { feed = SubscriptionFeed(videos, complete: next == nil) }
    }

    /// Guardado e não calculado a cada desenho: ordenar centenas de vídeos por data demora
    private func updateList() {
        guard listKind == .playlist else { if !listVideos.isEmpty { listVideos = [] }; return }
        listVideos = listFilter.apply(videos) { $0.watched }
    }

    func setListFilter(_ f: PlaylistFilter, store: WKWebsiteDataStore) {
        listFilter = f
        updateList()
        if !f.isDefault { Task { await loadAll(store: store) } }
    }

    /// Lê as páginas que faltam da playlist. false se não deu para as ler todas ou se entretanto se mudou de página
    @discardableResult
    func loadAll(store: WKWebsiteDataStore) async -> Bool {
        guard listKind == .playlist, phase == .loaded else { return false }
        if next == nil { return true }
        loadAllRun += 1
        let run = loadAllRun, key = current
        loadingAll = true
        defer { if run == loadAllRun { loadingAll = false } }
        while loadingNext { try? await Task.sleep(for: .milliseconds(100)) }
        var all = videos, known = Set(videos.map(\.id)), failed = false
        for _ in 0..<60 {   // o YouTube não deixa passar dos 5000 vídeos
            guard run == loadAllRun, current == key else { return false }
            guard let token = next else { break }
            guard let page = await HomeFeed.listMore(token: token, search: false, kind: .playlist, store: store) else {
                if failed { return false }
                failed = true; try? await Task.sleep(for: .seconds(1)); continue
            }
            guard run == loadAllRun, current == key, next == token else { return false }
            all = videos + page.videos.filter { known.insert($0.id).inserted }   // (`videos` pode ter mudado: tiraste um)
            next = page.next
            videos = all
            if var c = cache[key] { c.videos = videos; c.next = next; cache[key] = c }
        }
        return next == nil
    }

    private func feedArrived(_ date: Date) {
        guard current == "subs" else { return }
        feedDate = date
        recency = ChannelRecency(SubscriptionFeed(videos, complete: true).days(now: date)) { !$0.watched }
        SubscribedChannels.shared.recency = recency
    }

    /// Títulos por cima dos vídeos: os dias das Subscrições e os do Histórico (nil: uma grelha só)
    var sections: [VideoSection]? {
        if let days = visibleDays { return days.map { VideoSection(id: "\($0.id)", title: $0.title, videos: $0.videos) } }
        return listKind == .history ? VideoSection.byDay(videos) : nil
    }

    /// Que lista está aberta
    private var listKind: HomeFeed.ListKind {
        current.hasPrefix("history-search:") ? .history : current.hasPrefix("list:") ? .init(path: String(current.dropFirst(5))) : .plain
    }

    /// Os dias à vista (nil fora das Subscrições ou com um canal escolhido: aí é uma grelha só)
    var visibleDays: [FeedDay]? {
        guard current == "subs", channelFilter == nil else { return nil }
        return feed.days(now: feedDate) { v in (groupMatcher?.matches(v) ?? true) && !(hideWatched && v.watched) }
    }
    @Published private(set) var loadingNext = false
    private struct Cached {
        var date: Date, videos: [Video], shelves: [Shelf], channel: ChannelInfo?, channels: [ChannelResult], shorts: [Video], next: String?, playlist: PlaylistInfo?
    }
    private var cache: [String: Cached] = [:]
    /// Depois de bloquear um canal: tira-o já da pesquisa no ecrã
    func applyBlocklist(page: NativePage?) {
        cache = cache.filter { !$0.key.hasPrefix("search:") }
        guard case .search(let q)? = page else { return }
        withAnimation(.smooth(duration: 0.25)) {
            videos = ChannelBlocklist.shared.filter(videos, search: q)
            shorts = ChannelBlocklist.shared.filter(shorts, search: q)
        }
        // (os canais encontrados ficam: bloquear é só para vídeos)
    }

    private var searchText = ""
    /// Pesquisa no histórico do YouTube (a mesma caixa do site). Texto vazio volta ao histórico normal.
    @Published var historyQuery = ""
    func searchHistory(_ q: String, store: WKWebsiteDataStore) {
        let text = q.trimmingCharacters(in: .whitespaces)
        historyQuery = text
        let page = NativePage.list(title: L("Histórico"), path: "/feed/history")
        guard !text.isEmpty else { load(page, store: store, force: true); return }
        current = "history-search:" + text
        let key = current
        phase = .loading; videos = []; shorts = []; next = nil; playlist = nil
        Task {
            let data = try? await HomeFeed.signedPOST("browse", body: ["browseId": "FEhistory", "query": text], store: store)
            let found = await Task.detached { HomeFeed.ListPage(data.flatMap { try? JSONSerialization.jsonObject(with: $0) }, kind: .history) }.value
            guard current == key else { return }
            withAnimation(.easeOut(duration: 0.2)) { videos = found.videos; next = found.next; phase = data == nil ? .failed(L("Não foi possível pesquisar o histórico.")) : .loaded }
        }
    }

    /// Mudou de conta: esquece tudo
    func clearAll() {
        loadRun += 1; loadAllRun += 1
        cache = [:]; videos = []; shorts = []; next = nil; playlist = nil; libraryCounts = [:]; shelves = []; channel = nil; channels = []; phase = .idle; current = ""; historyQuery = ""; channelFilter = nil; channelVideos = nil; channelCache = [:]; tabCache = [:]; clearTabs()
    }

    /// Esquece a cópia guardada (ex.: depois de subscrever, as Subscrições mudam)
    func invalidate(_ page: NativePage) { cache[page.key] = nil }
    private var current = ""
    /// Filtros da pesquisa (data, duração, tipo); voltam ao normal em cada pesquisa nova
    @Published var filter = SearchFilter()
    /// Subscrições: só os vídeos deste canal (nil = todos)
    @Published private(set) var channelFilter: SubChannel?
    /// Os vídeos recentes do canal escolhido (separador "Vídeos" do canal); nil enquanto chegam
    @Published private(set) var channelVideos: [Video]?
    private var channelCache: [String: (date: Date, videos: [Video])] = [:]
    /// Subscrições: só os canais deste grupo (nil = todos)
    @Published private(set) var group: SubGroup?
    private var groupMatcher: ChannelMatcher?
    /// Esconde os vídeos já vistos nas Subscrições e nos vídeos dos canais
    @Published var hideWatched = TestMode.defaults.bool(forKey: Pref.hideWatched) {
        didSet { TestMode.defaults.set(hideWatched, forKey: Pref.hideWatched) }
    }

    func pickGroup(_ g: SubGroup?, store: WKWebsiteDataStore) {
        channelFilter = nil; channelVideos = nil
        group = g
        groupMatcher = g.map { g in ChannelMatcher(SubscribedChannels.shared.channels.filter { g.channels.contains($0.id) }) }
        if g != nil, visibleVideos.count < 12 { loadNext(store: store) }   // o feed traz poucos de cada canal: vai buscar mais
    }

    /// Os que se mostram: sem os já vistos, se foi essa a escolha
    func unwatched(_ list: [Video]) -> [Video] { hideWatched ? list.filter { !$0.watched } : list }


    /// Escolhe um canal na fila das Subscrições (nil = todos) e vai buscar os vídeos recentes dele:
    /// o feed das Subscrições só traz alguns de cada canal
    func pickChannel(_ c: SubChannel?, store: WKWebsiteDataStore) {
        channelFilter = c
        channelVideos = nil
        guard let c else { return }
        if let hit = channelCache[c.id], Date().timeIntervalSince(hit.date) < 300 { channelVideos = hit.videos; return }
        Task {
            let (cookie, _) = await HomeFeed.cookieHeader(from: store)
            let root = try? await HomeFeed.fetchRoot(path: c.path + "/videos", cookie: cookie)
            var found = await Task.detached(priority: .userInitiated) { root.map(HomeFeed.parse) ?? [] }.value
            // a página do canal não repete o canal em cada vídeo: completa-o para os cartões
            for i in found.indices {
                if found[i].channel.isEmpty { found[i].channel = c.name }
                if found[i].channelPath == nil { found[i].channelPath = c.path }
                if found[i].avatar == nil { found[i].avatar = c.avatar }
            }
            if found.isEmpty { found = feedVideos(of: c) }   // não deu para ler: ficam os do feed
            else { channelCache[c.id] = (Date(), found) }
            guard channelFilter?.id == c.id else { return }
            withAnimation(.easeOut(duration: 0.2)) { channelVideos = found }
        }
    }

    /// Os vídeos do feed das Subscrições que são deste canal
    private func feedVideos(of c: SubChannel) -> [Video] {
        let path = c.path.lowercased(), id = "/channel/" + c.id.lowercased()
        return videos.filter { v in
            if let p = v.channelPath?.lowercased() { return p == path || p == id }
            return v.channel == c.name
        }
    }

    // MARK: Separadores do canal

    /// Separadores do canal aberto (vazio: página sem separadores, mostra só os vídeos)
    @Published private(set) var tabs: [ChannelTab] = []
    @Published private(set) var tab = ""
    @Published private(set) var tabPages: [String: ChannelTabPage] = [:]
    @Published private(set) var loadingMore = false
    @Published private(set) var sorting = false
    /// A pesquisa no canal está à espera da resposta
    @Published private(set) var searchingChannel = false
    /// Separadores que não deu para carregar (mostram "Tentar novamente"; não ficam guardados como vazios)
    @Published private(set) var failedTabs: Set<String> = []
    /// Muda a cada ordenação: respostas de "carregar mais" pedidas antes já não contam
    private var tabGeneration: [String: Int] = [:]
    /// Pesquisa no canal: nil = sem pesquisa; [] enquanto não chega
    @Published private(set) var channelResults: [Video]?
    @Published var channelQuery = ""
    private var browseId: String?
    private var searchParams: String?
    var canSearchChannel: Bool { browseId != nil && searchParams != nil }
    private var tabCache: [String: (tabs: [ChannelTab], tab: String, pages: [String: ChannelTabPage], browseId: String?, search: String?)] = [:]

    private func applyChannel(_ load: HomeFeed.ChannelLoad, key: String) {
        tabs = load.tabs; browseId = load.browseId; searchParams = load.searchParams
        tabPages = [:]; channelResults = nil; channelQuery = ""
        if let h = load.home, !h.sections.isEmpty { tabPages["featured"] = h }
        if var vp = load.videosPage {
            if vp.videos.isEmpty { vp.videos = load.videos }
            tabPages["videos"] = vp
        }
        // como no site abre no Início; sem filas no Início, nos Vídeos
        tab = tabPages["featured"] != nil ? "featured" : (tabs.first { $0.name == "videos" }?.name ?? tabs.first?.name ?? "")
        if tabs.contains(where: { $0.name == "featured" }), tabPages["featured"] == nil {
            tabs.removeAll { $0.name == "featured" }   // Início vazio: não vale um separador
        }
        tabCache[key] = (tabs, tab, tabPages, browseId, searchParams)
    }

    private func clearTabs() {
        tabs = []; tab = ""; tabPages = [:]; channelResults = nil; channelQuery = ""; browseId = nil; searchParams = nil
        failedTabs = []; searchingChannel = false; tabGeneration = [:]; sorting = false
    }

    private func saveTabs() {
        guard !current.isEmpty, !tabs.isEmpty else { return }
        tabCache[current] = (tabs, tab, tabPages, browseId, searchParams)
    }

    func selectTab(_ name: String, store: WKWebsiteDataStore) {
        channelResults = nil; channelQuery = ""; searchingChannel = false
        failedTabs.remove(name)
        withAnimation(.smooth(duration: 0.2)) { tab = name }
        guard tabPages[name] == nil, let id = browseId, let t = tabs.first(where: { $0.name == name }) else { saveTabs(); return }
        let key = current
        Task {
            let page = await HomeFeed.channelTab(browseId: id, tab: t, store: store)
            guard current == key else { return }
            guard let page else { failedTabs.insert(name); return }   // falhou: pode tentar outra vez
            withAnimation(.easeOut(duration: 0.2)) { tabPages[name] = page }
            saveTabs()
        }
    }

    /// Chegou ao fim da lista: a página seguinte do separador
    func loadMore(store: WKWebsiteDataStore) {
        guard !loadingMore, channelResults == nil, let page = tabPages[tab], let token = page.next else { return }
        loadingMore = true
        let name = tab, key = current, shorts = tabs.first { $0.name == name }?.isShorts ?? false
        let gen = tabGeneration[name, default: 0]
        Task {
            let more = await HomeFeed.channelMore(token: token, shorts: shorts, store: store)
            loadingMore = false
            // entretanto mudou a ordenação: esta página era da lista antiga
            guard current == key, tabGeneration[name, default: 0] == gen, var p = tabPages[name] else { return }
            guard let more else { return }   // falhou a rede: fica o token, para voltar a tentar
            let known = Set(p.videos.map(\.id))
            p.videos += more.videos.filter { !known.contains($0.id) }
            p.next = more.next
            tabPages[name] = p
            saveTabs()
        }
    }

    /// Outra ordenação ("Populares", "Mais antigos")
    func sort(_ s: ChannelSort, store: WKWebsiteDataStore) {
        guard var p = tabPages[tab], !s.selected else { return }
        let name = tab, key = current, shorts = tabs.first { $0.name == name }?.isShorts ?? false
        p.sorts = p.sorts.map { ChannelSort(title: $0.title, token: $0.token, selected: $0.token == s.token) }
        p.videos = []; p.next = nil
        tabPages[name] = p
        sorting = true
        let gen = tabGeneration[name, default: 0] + 1
        tabGeneration[name] = gen
        Task {
            let fresh = await HomeFeed.channelMore(token: s.token, shorts: shorts, store: store)
            // carregou noutra ordenação entretanto: fica a mais recente
            guard current == key, tabGeneration[name, default: 0] == gen, var q = tabPages[name] else { return }
            sorting = false
            // falhou: mostra "Tentar novamente" (antes dizia que o separador estava vazio)
            guard let fresh else { tabPages[name] = nil; failedTabs.insert(name); return }
            q.videos = fresh.videos; q.next = fresh.next
            withAnimation(.easeOut(duration: 0.2)) { tabPages[name] = q }
            saveTabs()
        }
    }

    /// A lupa dos separadores: só os vídeos deste canal
    func searchChannel(store: WKWebsiteDataStore) {
        let q = channelQuery.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, let id = browseId, let params = searchParams else { channelResults = nil; return }
        channelResults = []
        searchingChannel = true
        let key = current
        Task {
            let found = await HomeFeed.channelSearch(browseId: id, params: params, query: q, store: store) ?? []
            guard current == key, channelQuery.trimmingCharacters(in: .whitespaces) == q else { return }
            searchingChannel = false
            withAnimation(.easeOut(duration: 0.2)) { channelResults = found }
        }
    }

    func clearChannelSearch() { channelQuery = ""; channelResults = nil; searchingChannel = false }

    /// Linhas de vídeos para andar com as setas (o que está no ecrã: separador do canal ou canal escolhido)
    func navigationRows(columns: Int, shortColumns: Int) -> [[Video]]? {
        if let r = channelResults { return r.chunked(columns) }
        if !tabs.isEmpty, let p = tabPages[tab] {
            // os Shorts são mais estreitos: cabem mais por linha
            let isShorts = tabs.first { $0.name == tab }?.isShorts ?? false
            return p.sections.isEmpty ? (["videos", "streams"].contains(tab) ? unwatched(p.videos) : p.videos).chunked(isShorts ? shortColumns : columns) : p.sections.map(\.videos)
        }
        if current == "subs" { return visibleDays?.flatMap { $0.videos.chunked(columns) } ?? visibleVideos.chunked(columns) }
        if listKind == .playlist { return listVideos.chunked(1) }   // uma lista: um vídeo por linha
        if let s = sections { return s.flatMap { $0.videos.chunked(columns) } }
        return nil
    }

    /// Os vídeos a mostrar, com o canal escolhido nas Subscrições
    var visibleVideos: [Video] {
        guard current == "subs" else { return videos }
        return visibleDays?.flatMap(\.videos) ?? unwatched(channelVideos ?? [])
    }

    /// Perto do fim da lista: junta a página seguinte
    func loadNext(store: WKWebsiteDataStore) {
        guard phase == .loaded, !loadingNext, !loadingAll, channelFilter == nil, next != nil else { return }
        loadingNext = true
        let key = current, kind = listKind, isSearch = current.hasPrefix("search:"), onlyShorts = isSearch && filter.kind == .shorts
        Task {
            defer { loadingNext = false }
            // o YouTube às vezes manda uma página só com repetidos: tenta mais duas antes de parar.
            // Com um grupo ou sem os vistos, junta páginas até haver o que mostrar
            let filtered = current == "subs" && (group != nil || hideWatched)
            let picked = group?.id
            // nas Subscrições conta o que aparece mesmo: os mais antigos do que o ponto do feed ficam à espera
            let isSubs = current == "subs", before = isSubs ? visibleVideos.count : 0
            var shown = 0
            for _ in 0..<(filtered ? 4 : 3) {
                guard current == key, let token = next else { return }
                guard let page = await HomeFeed.listMore(token: token, search: isSearch, kind: kind, store: store), current == key, next == token else { return }
                next = page.next
                let known = Set((onlyShorts ? shorts : videos).map(\.id))
                var fresh = (onlyShorts ? page.shorts : page.videos).filter { !known.contains($0.id) }
                if isSearch { fresh = ChannelBlocklist.shared.filter(fresh, search: searchText) }
                if onlyShorts { shorts += fresh } else { videos += fresh }
                if var c = cache[key] { c.videos = videos; c.shorts = shorts; c.next = next; cache[key] = c }
                shown = isSubs ? visibleVideos.count - before : shown + fresh.count
                if shown >= (filtered ? 8 : 1) || group?.id != picked { return }
            }
        }
    }

    func load(_ page: NativePage, store: WKWebsiteDataStore, force: Bool = false) {
        var key = page.key
        if case .search(let q) = page { key += "|" + filter.code; searchText = q }
        let filter = self.filter
        loadAllRun += 1; loadingAll = false
        historyQuery = ""   // a página abre sem pesquisa: a caixa também
        loadRun += 1
        let run = loadRun
        if key != current { listFilter = PlaylistFilter(); channelFilter = nil; channelVideos = nil; group = nil; groupMatcher = nil; clearTabs() }
        current = key
        if !force, let c = cache[key], Date().timeIntervalSince(c.date) < 300 {
            videos = c.videos; shelves = c.shelves; channel = c.channel; channels = c.channels; shorts = c.shorts; next = c.next; playlist = c.playlist; phase = .loaded
            if !listFilter.isDefault { Task { await loadAll(store: store) } }
            feedArrived(c.date)
            if let t = tabCache[key] { tabs = t.tabs; tab = t.tab; tabPages = t.pages; browseId = t.browseId; searchParams = t.search }
            return
        }
        phase = .loading; videos = []; shelves = []; channel = nil; channels = []; shorts = []; next = nil; playlist = nil
        if page == .stats { phase = .loaded; return }   // está tudo neste Mac
        Task {
            let (cookie, _) = await HomeFeed.cookieHeader(from: store)
            var v: [Video] = [], short: [Video] = [], more: String?
            var rows: [Shelf] = []
            var info: ChannelInfo?, list: PlaylistInfo?
            var chLoad: HomeFeed.ChannelLoad?
            var ok = true
            switch page {
            case .subscriptions:
                if let r = try? await HomeFeed.fetchList(path: "/feed/subscriptions", cookie: cookie) { v = r.videos; more = r.next } else { ok = false }
            case .list(_, let path):
                if let r = try? await HomeFeed.fetchList(path: path, cookie: cookie) { v = r.videos; more = r.next; list = r.playlist } else { ok = false }
            case .search(let q):
                // canais: só em "Tudo" (no topo) e em "Canais"
                async let found = filter.kind == .all || filter.kind == .channels ? SearchAPI.channels(q, limit: filter.kind == .channels ? 20 : 6) : []
                if filter.kind != .channels {
                    if let r = try? await HomeFeed.fetchList(path: filter.resultsPath(q), cookie: cookie) {
                        v = filter.kind == .shorts ? [] : ChannelBlocklist.shared.filter(r.videos, search: q)
                        short = filter.kind == .shorts || filter.isDefault ? ChannelBlocklist.shared.filter(r.shorts, search: q) : []
                        more = r.next
                    } else { ok = false }
                }
                let ch = await found
                if filter.kind == .channels, ch.isEmpty { ok = false }
                if current == key { withAnimation(.easeOut(duration: 0.2)) { channels = ch } }
            case .channel(let path, _):
                if TestMode.flag("SLOWCHANNEL") { try? await Task.sleep(for: .seconds(8)) }   // para a captura do carregamento
                if let l = try? await HomeFeed.fetchChannel(path: path, cookie: cookie) { info = l.info; v = l.videos; chLoad = l } else { ok = false }
                TestMode.log("CHANNEL '\(info?.title ?? "-")' id=\(info?.channelId ?? "nil") subscrito=\(info?.subscribed.map { "\($0)" } ?? "nil") sub=\(info?.subscribeParams != nil) unsub=\(info?.unsubscribeParams != nil) meta='\(info?.subtitle ?? "")'")
            case .stats: return
            case .library:
                async let h = try? HomeFeed.fetch(path: "/feed/history", cookie: cookie)
                async let w = try? HomeFeed.fetch(path: "/playlist?list=WL", cookie: cookie)
                async let l = try? HomeFeed.fetch(path: "/playlist?list=LL", cookie: cookie)
                async let p = try? HomeFeed.fetch(path: "/feed/playlists", cookie: cookie)
                let (hist, later, liked, lists) = await (h, w, l, p)
                ok = hist != nil || later != nil || liked != nil
                let resume = (hist ?? []).filter { ($0.progress ?? 0) > 0.03 && ($0.progress ?? 1) < 0.95 }
                if !resume.isEmpty { rows.append(Shelf(kind: .continueWatching, title: L("Continuar a ver"), videos: Array(resume.prefix(20)))) }
                // as tuas playlists; "Ver mais tarde" e os gostos já têm fila e atalho
                let mine = (lists ?? []).filter { !["WL", "LL"].contains($0.playlistId ?? "WL") }
                if !mine.isEmpty { rows.append(Shelf(kind: .playlists, title: L("Playlists"), videos: Array(mine.prefix(24)))) }
                if current == key, let lists {
                    libraryCounts = [.watchLater: lists.first { $0.playlistId == "WL" }?.badge ?? "",
                                     .liked: lists.first { $0.playlistId == "LL" }?.badge ?? "",
                                     .playlists: mine.count == 1 ? L("1 playlist") : L("%@ playlists", "\(mine.count)")]
                }
                if let hist, !hist.isEmpty { rows.append(Shelf(kind: .history, title: L("Histórico"), videos: Array(hist.prefix(24)))) }
                if let later, !later.isEmpty { rows.append(Shelf(kind: .watchLater, title: L("Ver mais tarde"), videos: Array(later.prefix(24)))) }
                if let liked, !liked.isEmpty { rows.append(Shelf(kind: .liked, title: L("Vídeos de que gostei"), videos: Array(liked.prefix(24)))) }
            }
            guard current == key, run == loadRun else { return }   // outra página, ou um pedido mais recente da mesma
            if !ok { phase = .failed(L("Verifica a ligação à Internet e tenta novamente.")); return }
            withAnimation(.easeOut(duration: 0.25)) {
                videos = v; shelves = rows; channel = info; shorts = short; next = more; playlist = list; phase = .loaded
                feedArrived(Date())
                if let chLoad { applyChannel(chLoad, key: key) }
                updateList()
            }
            cache[key] = Cached(date: Date(), videos: v, shelves: rows, channel: info, channels: channels, shorts: short, next: more, playlist: list)
            // o grupo foi escolhido na barra lateral antes de os vídeos chegarem
            if group != nil, visibleVideos.count < 12 { loadNext(store: store) }
            if !listFilter.isDefault { await loadAll(store: store) }
            HomeModel.returnFreedMemory()
        }
    }
}

extension NativePage {
    /// Páginas que se podem ver em lista em vez de grelha
    var hasListLayout: Bool {
        switch self {
        case .subscriptions, .list(_, "/feed/history"): true
        default: false
        }
    }

    /// Páginas onde se procuram vídeos novos: os já vistos aparecem apagados
    var dimsWatched: Bool {
        switch self {
        case .subscriptions, .channel: true
        default: false
        }
    }
}
