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

    var title: String {
        switch self {
        case .subscriptions: "Subscrições"
        case .library: "Biblioteca"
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
        case "/feed/history": return .list(title: "Histórico", path: path)
        case "/playlist?list=WL": return .list(title: "Ver mais tarde", path: path)
        case "/playlist?list=LL": return .list(title: "Vídeos de que gostei", path: path)
        case "/feed/playlists": return .list(title: "Playlists", path: path)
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

    /// Esquece a cópia guardada (ex.: depois de subscrever, as Subscrições mudam)
    func invalidate(_ page: NativePage) { cache[page.key] = nil }
    private var current = ""
    /// Filtros da pesquisa (data, duração, tipo); voltam ao normal em cada pesquisa nova
    @Published var filter = SearchFilter()

    func load(_ page: NativePage, store: WKWebsiteDataStore, force: Bool = false) {
        var key = page.key
        if case .search = page { key += "|" + filter.code }
        let filter = self.filter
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
                async let found = filter.kind == .videos ? [] : SearchAPI.channels(q, limit: filter.kind == .channels ? 20 : 6)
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
            case .library:
                async let h = try? HomeFeed.fetch(path: "/feed/history", cookie: cookie)
                async let w = try? HomeFeed.fetch(path: "/playlist?list=WL", cookie: cookie)
                async let l = try? HomeFeed.fetch(path: "/playlist?list=LL", cookie: cookie)
                let (hist, later, liked) = await (h, w, l)
                ok = hist != nil || later != nil || liked != nil
                let resume = (hist ?? []).filter { ($0.progress ?? 0) > 0.03 && ($0.progress ?? 1) < 0.95 }
                if !resume.isEmpty { rows.append(Shelf(kind: .continueWatching, title: "Continuar a ver", videos: Array(resume.prefix(20)))) }
                if let hist, !hist.isEmpty { rows.append(Shelf(kind: .history, title: "Histórico", videos: Array(hist.prefix(24)))) }
                if let later, !later.isEmpty { rows.append(Shelf(kind: .watchLater, title: "Ver mais tarde", videos: Array(later.prefix(24)))) }
                if let liked, !liked.isEmpty { rows.append(Shelf(kind: .liked, title: "Vídeos de que gostei", videos: Array(liked.prefix(24)))) }
            }
            guard current == key else { return }
            if !ok { phase = .failed("Verifica a ligação à Internet e tenta novamente."); return }
            withAnimation(.easeOut(duration: 0.25)) {
                videos = v; shelves = rows; channel = info; phase = .loaded
            }
            cache[key] = (Date(), v, rows, info, channels)
            HomeModel.returnFreedMemory()
        }
    }
}
