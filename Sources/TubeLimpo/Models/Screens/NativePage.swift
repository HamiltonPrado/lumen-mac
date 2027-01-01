import Foundation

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
