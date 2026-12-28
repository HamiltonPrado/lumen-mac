import Foundation

/// Links lumen:// — para a app Atalhos ("Abrir URL"), a Siri e o Spotlight.
///   lumen://search?q=lofi            pesquisa
///   lumen://open/subscriptions       Início, Subscrições, Histórico, Ver mais tarde, Gostos, Playlists, Biblioteca…
///   lumen://continue                 continua o último vídeo onde ficou
///   lumen://watch?v=dQw4w9WgXcQ      abre um vídeo (também ?url=https://youtu.be/…)
/// Só navegam: nenhum link mexe na conta (não subscreve, não apaga, não publica), e tudo é validado,
/// porque qualquer página ou app pode pedir para abrir um lumen://.
extension Browser {
    enum LinkAction: Equatable {
        case search(String)
        case go(Destination)
        case resume
        case watch(id: String, list: String?)
    }

    nonisolated static func linkAction(_ url: URL) -> LinkAction? {
        guard url.scheme?.lowercased() == "lumen" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func param(_ n: String) -> String? { items.first { $0.name == n }?.value }
        switch url.host()?.lowercased() ?? "" {
        case "search", "pesquisar":
            let q = (param("q") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return q.isEmpty ? nil : .search(String(q.prefix(200)))
        case "open", "go", "abrir":
            let name = (param("to") ?? url.pathComponents.dropFirst().first ?? "home").lowercased()
            return destination(named: name).map(LinkAction.go)
        case "continue", "continuar":
            return .resume
        case "watch", "ver":
            if let v = param("v"), isVideoId(v) {
                return .watch(id: v, list: param("list").flatMap { isPlaylistId($0) ? $0 : nil })
            }
            if let raw = param("url"), let u = URL(string: raw) { return youtubeVideo(u) }
            return nil
        default:
            return nil
        }
    }

    /// Nomes aceites em lumen://open/… (inglês e português, sem acentos)
    nonisolated static func destination(named n: String) -> Destination? {
        let names: [String: Destination] = [
            "home": .home, "inicio": .home,
            "subscriptions": .subscriptions, "subscricoes": .subscriptions,
            "history": .history, "historico": .history,
            "watch-later": .watchLater, "watchlater": .watchLater, "ver-mais-tarde": .watchLater,
            "liked": .liked, "likes": .liked, "gostos": .liked,
            "playlists": .playlists, "library": .you, "biblioteca": .you, "stats": .stats, "estatisticas": .stats,
            "shorts": .shorts, "music": .music, "musica": .music, "gaming": .gaming, "jogos": .gaming,
            "news": .news, "noticias": .news, "sports": .sports, "desporto": .sports,
        ]
        return names[n]
    }

    /// Um link do YouTube (youtube.com/watch?v=, youtu.be/ID, /shorts/ID) → vídeo
    nonisolated static func youtubeVideo(_ u: URL) -> LinkAction? {
        guard ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let h = u.host()?.lowercased() else { return nil }
        let items = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let list = items.first { $0.name == "list" }?.value.flatMap { isPlaylistId($0) ? $0 : nil }
        var id: String?
        if h == "youtu.be" { id = u.pathComponents.dropFirst().first }
        else if h == "youtube.com" || h.hasSuffix(".youtube.com") {
            let parts = Array(u.pathComponents.dropFirst())
            if parts.first == "watch" { id = items.first { $0.name == "v" }?.value }
            else if parts.count >= 2, ["shorts", "live", "embed"].contains(parts[0]) { id = parts[1] }
        }
        guard let id, isVideoId(id) else { return nil }
        return .watch(id: id, list: list)
    }

    /// Abre a janela (mesmo com o Lumen escondido em segundo plano) e faz o que o link pede
    func handleLink(_ url: URL) {
        guard let action = Self.linkAction(url) else { return }
        BackgroundLaunch.shared?.show()
        TestMode.log("LINK \(url.absoluteString) → \(action)")
        switch action {
        case .search(let q): query = q; search(q)   // a caixa mostra o que se pesquisou pela Siri ou pelos Atalhos
        case .go(let d): d == .home ? showHome() : go(d)
        case .watch(let id, let list): openWatch(id: id, playlistId: list)
        case .resume:
            if continueOffer == nil, let s = LastSession.load() { continueOffer = s }
            if continueOffer != nil { resumeLastSession() } else { showHome() }
        }
    }
}
