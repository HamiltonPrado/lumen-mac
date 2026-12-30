import SwiftUI

/// Um sítio da app para onde o Voltar / Avançar pode regressar
enum Place: Equatable {
    case home
    case page(NativePage, SearchFilter)
    case video(Video)
    case web(URL)   // só no Avançar: a página do site completo de onde se voltou

    static func == (a: Place, b: Place) -> Bool {
        switch (a, b) {
        case (.home, .home): return true
        case let (.page(p, f), .page(q, g)): return p == q && f == g
        case let (.video(v), .video(w)): return v.id == w.id
        case let (.web(u), .web(w)): return u == w
        default: return false
        }
    }

    var isVideo: Bool { if case .video = self { return true }; return false }

    /// Chave para lembrar a posição na página (só Início e páginas; o vídeo abre sempre no topo)
    var scrollKey: String? {
        switch self {
        case .home: return "home"
        case let .page(p, f): return p.scrollKey(filter: f)
        default: return nil
        }
    }
}

/// Histórico de Voltar / Avançar dos ecrãs nativos (Início, pesquisas, canais, vídeos).
/// Antes só se guardava um sítio: de uma pesquisa para outra, o Voltar ia para o Início.
extension Browser {
    /// Onde se está agora (nil: site completo do YouTube ou Shorts, que têm o seu próprio voltar)
    var currentPlace: Place? {
        if shortsMode { return nil }
        if showingHome { return .home }
        if let p = nativePage { return .page(p, pages.filter) }
        if let v = lightVideo, !miniPlayer { return .video(v) }
        return nil
    }

    /// O sítio de onde se está a sair, guardando a posição na página para o Voltar a repor
    func leavingPlace() -> Place? {
        let p = currentPlace
        if let k = p?.scrollKey {
            scrollMemory[k] = scrollY
            if scrollMemory.count > 60 { scrollMemory.removeAll(); scrollMemory[k] = scrollY }
        }
        return p
    }

    /// Chamado depois de cada mudança de ecrã: guarda de onde se veio.
    /// De vídeo para vídeo (Mix, seguinte) não conta: para isso há o botão Anterior do leitor.
    func recordMove(from: Place?) {
        guard !navigatingHistory, let from, let to = currentPlace, from != to,
              !(from.isVideo && to.isVideo) else { return }
        backPlaces.append(from)
        if backPlaces.count > 50 { backPlaces.removeFirst() }
        forwardPlaces.removeAll()
    }

    /// Vai para um sítio do histórico sem o voltar a registar
    func visit(_ place: Place) {
        // a página a que se volta abre onde se estava
        restoreScroll = place.scrollKey.flatMap { k in scrollMemory[k].map { (k, $0) } }
        navigatingHistory = true
        defer { navigatingHistory = false }
        switch place {
        case .home:
            showHome()
        case let .page(p, f):
            pages.filter = f
            if case .search(let q) = p, query != q { query = q }   // a caixa mostra a pesquisa a que se voltou
            show(p)
        case .video(let v):
            if lightVideo?.id == v.id, miniPlayer { expandMini() } else { open(v) }
        case .web(let u):
            leaveNative()
            lightVideo = nil
            allowFullWatchOnce = true
            webView.load(URLRequest(url: u))
        }
    }

    /// Voltar dentro das páginas nativas; devolve false se não havia para onde
    func goBackPlace() -> Bool {
        guard let cur = leavingPlace() else { return false }
        guard let prev = backPlaces.popLast() ?? (cur == .home ? nil : .home) else { return false }
        forwardPlaces.append(cur)
        visit(prev)
        if case .video(let v) = cur, lightVideo == nil { CardFlight.shared.close(v, to: prev, window: webView.window?.frame.size) }
        return true
    }

    func goForwardPlace() -> Bool {
        guard let next = forwardPlaces.popLast() else { return false }
        if let cur = leavingPlace() { backPlaces.append(cur) }
        visit(next)
        return true
    }
}
