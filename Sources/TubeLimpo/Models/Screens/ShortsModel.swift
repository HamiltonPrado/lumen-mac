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
    private var fetching: Task<Void, Never>?
    private(set) var listRun = 0   // muda com cada lista nova

    var current: Video? { items.indices.contains(index) ? items[index] : nil }
    var hasPrevious: Bool { index > 0 }
    var hasNext: Bool { index + 1 < items.count || nextToken != nil }

    /// Vai abrir: o ecrã de carregamento aparece já, antes de o pedido começar
    func prepare() { newList(); loading = true; failed = false }

    /// Começa uma lista nova (do Início, Subscrições e sequência do YouTube)
    func load(store: WKWebsiteDataStore) async -> Video? {
        loading = true; failed = false
        let run = listRun
        defer { if run == listRun { loading = false } }
        let (videos, seq) = await ShortsFeed.seed(store: store)
        guard run == listRun else { return nil }   // abriu-se outra lista entretanto
        items = ChannelBlocklist.shared.filter(videos)
        index = 0
        nextToken = seq
        if items.count < 6 { await fetchMore(store: store) }
        failed = items.isEmpty
        return current
    }

    /// Começa numa lista já conhecida (ex.: o Short em que se clicou)
    func start(with list: [Video], at i: Int, sequence: String? = nil) {
        newList(); loading = false
        items = list; index = max(0, min(i, list.count - 1)); nextToken = sequence; failed = false
    }

    private func newList() { listRun += 1; fetching?.cancel(); fetching = nil }

    func contains(_ id: String) -> Bool { items.contains { $0.id == id } }

    func move(by d: Int, store: WKWebsiteDataStore) async -> Video? {
        let target = index + d
        let run = listRun
        if target >= items.count { await fetchMore(store: store) }
        guard run == listRun else { return nil }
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
        // já vêm a caminho: espera por eles (antes dizia-se que não havia mais)
        if let fetching { await fetching.value; return }
        // sem token da sequência, a do Short atual também serve
        guard let token = nextToken ?? current.map({ HomeFeed.shortSequenceParams(for: $0.id) }) else { return }
        let run = listRun
        let t = Task {
            let (more, next) = await ShortsFeed.more(token, store: store)
            guard run == listRun else { return }
            let known = Set(items.map(\.id))
            items += ChannelBlocklist.shared.filter(more.filter { !known.contains($0.id) })
            nextToken = next
            fetching = nil
        }
        fetching = t
        await t.value
    }
}
