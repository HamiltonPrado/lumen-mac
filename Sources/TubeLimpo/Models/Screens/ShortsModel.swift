import SwiftUI
import WebKit

/// A lista de Shorts que se está a ver (ecrã vertical, ↑ ↓ para mudar) e onde se vai nela.
@MainActor
final class ShortsModel: ObservableObject {
    @Published private(set) var items: [Video] = []
    @Published private(set) var index = 0
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    private var nextToken: String?
    /// Sentido da última mudança (a capa nova entra por baixo ou por cima)
    private(set) var forward = true
    private var fetchingMore = false

    var current: Video? { items.indices.contains(index) ? items[index] : nil }
    var hasPrevious: Bool { index > 0 }
    var hasNext: Bool { index + 1 < items.count || nextToken != nil }

    /// Vai abrir: o ecrã de carregamento aparece já, antes de o pedido começar
    func prepare() { loading = true; failed = false }

    /// Começa uma lista nova (do Início, Subscrições e sequência do YouTube)
    func load(store: WKWebsiteDataStore) async -> Video? {
        loading = true; failed = false
        defer { loading = false }
        let (videos, seq) = await ShortsFeed.seed(store: store)
        items = ChannelBlocklist.shared.filter(videos)
        index = 0
        nextToken = seq
        if items.count < 6 { await fetchMore(store: store) }
        failed = items.isEmpty
        return current
    }

    /// Começa numa lista já conhecida (ex.: o Short em que se clicou)
    func start(with list: [Video], at i: Int, sequence: String? = nil) {
        items = list; index = max(0, min(i, list.count - 1)); nextToken = sequence; failed = false
    }

    func contains(_ id: String) -> Bool { items.contains { $0.id == id } }

    func move(by d: Int, store: WKWebsiteDataStore) async -> Video? {
        let target = index + d
        if target >= items.count { await fetchMore(store: store) }
        guard items.indices.contains(target) else { return nil }
        forward = d > 0
        index = target
        if items.count - index <= 3 { Task { await fetchMore(store: store) } }   // vai buscando antes de chegar ao fim
        return current
    }

    /// O título e o canal chegam quando o Short abre: guarda-os na lista
    func update(_ v: Video) {
        if let i = items.firstIndex(where: { $0.id == v.id }) { items[i] = v }
    }

    private func fetchMore(store: WKWebsiteDataStore) async {
        guard !fetchingMore else { return }
        // sem token da sequência, a do Short atual também serve
        guard let token = nextToken ?? current.map({ HomeFeed.shortSequenceParams(for: $0.id) }) else { return }
        fetchingMore = true
        defer { fetchingMore = false }
        let (more, next) = await ShortsFeed.more(token, store: store)
        let known = Set(items.map(\.id))
        items += ChannelBlocklist.shared.filter(more.filter { !known.contains($0.id) })
        nextToken = next
    }
}
