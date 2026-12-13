import SwiftUI
import WebKit

/// Páginas desenhadas pela app (sem o site do YouTube): muito menos RAM e CPU.
enum NativePage: Hashable {
    case subscriptions
    case library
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
        case .list(let t, _): t
        case .search(let q): "“\(q)”"
        case .channel(_, let name): name.isEmpty ? "Canal" : name
        }
    }

    var key: String {
        switch self {
        case .subscriptions: "subs"
        case .library: "library"
        case .list(_, let p): "list:" + p
        case .search(let q): "search:" + q
        case .channel(let p, _): "channel:" + p
        }
    }

    /// Separador da barra que fica realçado
    var tab: Destination? {
        switch self {
        case .subscriptions: .subscriptions
        case .library, .list: .you
        case .search, .channel: nil
        }
    }

    /// Páginas do YouTube que têm versão nativa
    static func forPath(_ path: String) -> NativePage? {
        switch path {
        case "/feed/subscriptions": return .subscriptions
        case "/feed/you", "/feed/library": return .library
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
        if base == "/gaming" { return .channel(path: "/gaming", name: "Jogos") }
        return nil
    }
}

@MainActor
final class PageModel: ObservableObject {
    @Published var phase: HomeModel.Phase = .idle
    @Published var videos: [Video] = []
    @Published var shelves: [Shelf] = []
    @Published var channel: ChannelInfo?
    /// Canais que correspondem à pesquisa (mostrados antes dos vídeos)
    @Published var channels: [ChannelResult] = []
    private var cache: [String: (date: Date, videos: [Video], shelves: [Shelf], channel: ChannelInfo?, channels: [ChannelResult])] = [:]
    /// Depois de bloquear um canal: tira-o já da pesquisa no ecrã
    func applyBlocklist(page: NativePage?) {
        guard case .search? = page else { return }
        withAnimation(.smooth(duration: 0.25)) { videos = ChannelBlocklist.shared.filter(videos) }
        cache = cache.filter { !$0.key.hasPrefix("search:") }   // (os canais encontrados ficam: bloquear é só para vídeos)
    }

    /// Pesquisa no histórico do YouTube (a mesma caixa do site). Texto vazio volta ao histórico normal.
    @Published var historyQuery = ""
    func searchHistory(_ q: String, store: WKWebsiteDataStore) {
        let text = q.trimmingCharacters(in: .whitespaces)
        historyQuery = text
        let page = NativePage.list(title: L("Histórico"), path: "/feed/history")
        guard !text.isEmpty else { load(page, store: store, force: true); return }
        current = "history-search:" + text
        let key = current
        phase = .loading; videos = []
        Task {
            let data = try? await HomeFeed.signedPOST("browse", body: ["browseId": "FEhistory", "query": text], store: store)
            let found = await Task.detached { (data.flatMap { try? JSONSerialization.jsonObject(with: $0) }).map(HomeFeed.parse) ?? [] }.value
            guard current == key else { return }
            withAnimation(.easeOut(duration: 0.2)) { videos = found; phase = data == nil ? .failed(L("Não foi possível pesquisar o histórico.")) : .loaded }
        }
    }

    /// Mudou de conta: esquece tudo
    func clearAll() {
        cache = [:]; videos = []; shelves = []; channel = nil; channels = []; phase = .idle; current = ""; historyQuery = ""; channelFilter = nil; channelVideos = nil; channelCache = [:]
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

    /// Os vídeos a mostrar, com o canal escolhido nas Subscrições
    var visibleVideos: [Video] {
        guard channelFilter != nil else { return videos }
        return channelVideos ?? []
    }

    func load(_ page: NativePage, store: WKWebsiteDataStore, force: Bool = false) {
        var key = page.key
        if case .search = page { key += "|" + filter.code }
        let filter = self.filter
        if key != current { channelFilter = nil; channelVideos = nil }
        current = key
        if !force, let c = cache[key], Date().timeIntervalSince(c.date) < 300 {
            videos = c.videos; shelves = c.shelves; channel = c.channel; channels = c.channels; phase = .loaded
            return
        }
        phase = .loading; videos = []; shelves = []; channel = nil; channels = []
        Task {
            let (cookie, _) = await HomeFeed.cookieHeader(from: store)
            var v: [Video] = []
            var rows: [Shelf] = []
            var info: ChannelInfo?
            var ok = true
            switch page {
            case .subscriptions:
                if let r = try? await HomeFeed.fetch(path: "/feed/subscriptions", cookie: cookie) { v = r } else { ok = false }
            case .list(_, let path):
                if let r = try? await HomeFeed.fetch(path: path, cookie: cookie) { v = r } else { ok = false }
            case .search(let q):
                // canais: só em "Tudo" (no topo) e em "Canais"
                async let found = filter.kind == .all || filter.kind == .channels ? SearchAPI.channels(q, limit: filter.kind == .channels ? 20 : 6) : []
                if filter.kind != .channels {
                    if let r = try? await HomeFeed.fetch(path: filter.resultsPath(q), cookie: cookie) {
                        v = ChannelBlocklist.shared.filter(r)
                    } else { ok = false }
                }
                let ch = await found
                if filter.kind == .channels, ch.isEmpty { ok = false }
                if current == key { withAnimation(.easeOut(duration: 0.2)) { channels = ch } }
            case .channel(let path, _):
                if let (i, r) = try? await HomeFeed.fetchChannel(path: path, cookie: cookie) { info = i; v = r } else { ok = false }
                TestMode.log("CHANNEL '\(info?.title ?? "-")' id=\(info?.channelId ?? "nil") subscrito=\(info?.subscribed.map { "\($0)" } ?? "nil") sub=\(info?.subscribeParams != nil) unsub=\(info?.unsubscribeParams != nil)")
            case .library:
                async let h = try? HomeFeed.fetch(path: "/feed/history", cookie: cookie)
                async let w = try? HomeFeed.fetch(path: "/playlist?list=WL", cookie: cookie)
                async let l = try? HomeFeed.fetch(path: "/playlist?list=LL", cookie: cookie)
                let (hist, later, liked) = await (h, w, l)
                ok = hist != nil || later != nil || liked != nil
                let resume = (hist ?? []).filter { ($0.progress ?? 0) > 0.03 && ($0.progress ?? 1) < 0.95 }
                if !resume.isEmpty { rows.append(Shelf(kind: .continueWatching, title: L("Continuar a ver"), videos: Array(resume.prefix(20)))) }
                if let hist, !hist.isEmpty { rows.append(Shelf(kind: .history, title: L("Histórico"), videos: Array(hist.prefix(24)))) }
                if let later, !later.isEmpty { rows.append(Shelf(kind: .watchLater, title: L("Ver mais tarde"), videos: Array(later.prefix(24)))) }
                if let liked, !liked.isEmpty { rows.append(Shelf(kind: .liked, title: L("Vídeos de que gostei"), videos: Array(liked.prefix(24)))) }
            }
            guard current == key else { return }
            if !ok { phase = .failed(L("Verifica a ligação à Internet e tenta novamente.")); return }
            withAnimation(.easeOut(duration: 0.25)) {
                videos = v; shelves = rows; channel = info; phase = .loaded
            }
            cache[key] = (Date(), v, rows, info, channels)
            HomeModel.returnFreedMemory()
        }
    }
}
