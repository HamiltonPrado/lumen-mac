import Foundation
import WebKit

/// O que esta pessoa vê: histórico, gostos e "Ver mais tarde" do YouTube, mais o que abriu no Lumen
/// (com quantas vezes viu). Serve para a pesquisa sugerir primeiro as músicas e vídeos dela.
@MainActor
final class PersonalLibrary {
    /// Versão guardável de um vídeo (o `Video` tem campos que não precisam de ir para disco)
    struct Entry: Codable {
        var id: String
        var title: String
        var channel: String
        var thumb: String?
        var plays: Int          // vezes aberto no Lumen
        var last: Double        // última vez (segundos desde 1970)
        var sources: Set<String> // "history", "liked", "later", "app"

        /// Os Shorts têm sempre esta miniatura (vertical): não entram nas listas de vídeos deitados
        var isShort: Bool { thumb?.contains("/frame0.jpg") == true }

        var video: Video {
            Video(id: id, playlistId: nil, title: title, channel: channel, meta: "", badge: nil,
                  thumbnail: thumb.flatMap(URL.init(string:)) ?? Video.fallbackThumb(id), avatar: nil, progress: nil)
        }
    }

    private(set) var entries: [String: Entry] = [:]
    private var lastRemote: Date?
    private var account = Accounts.activeId
    private var key: String { Accounts.key("personalLibrary", account) }
    private var recentKey: String { Accounts.key("recentSearches", account) }
    private let defaults: UserDefaults

    init() {
        // em modo de teste usa um domínio à parte (não mexe no histórico real)
        defaults = TestMode.defaults
        read()
    }

    private func read() {
        entries = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    /// Apaga o que se guardou desta conta neste Mac (o YouTube não muda)
    func erase() {
        entries = [:]; defaults.removeObject(forKey: key); defaults.removeObject(forKey: recentKey)
        accountRun += 1   // uma leitura a meio não volta a enchê-la
        onChange?()
    }

    // MARK: Fontes

    /// Lê histórico, gostos e "Ver mais tarde" do YouTube (no máximo a cada 30 min).
    func refresh(store: WKWebsiteDataStore) {
        if let lastRemote, Date().timeIntervalSince(lastRemote) < 1800 { return }
        lastRemote = Date()
        let run = accountRun
        Task {
            let (cookie, loggedIn) = await HomeFeed.cookieHeader(from: store)
            guard loggedIn else { lastRemote = nil; return }   // logo a seguir a iniciar sessão volta a tentar
            async let h = try? HomeFeed.fetch(path: "/feed/history", cookie: cookie)
            async let l = try? HomeFeed.fetch(path: "/playlist?list=LL", cookie: cookie)
            async let w = try? HomeFeed.fetchList(path: "/playlist?list=WL", cookie: cookie)
            let (hist, liked, laterPage) = await (h, l, w)
            guard run == accountRun else { return }   // mudou de conta entretanto
            if hist == nil, liked == nil, laterPage == nil { lastRemote = nil; return }   // sem rede: tenta no próximo Início
            let later = laterPage?.videos
            // lista inteira: os que já lá não estão foram tirados noutro aparelho (o botão dizia que ainda estavam)
            if let later, !later.isEmpty, laterPage?.next == nil { keepOnlyWatchLater(Set(later.map(\.id))) }
            let now = Date().timeIntervalSince1970
            // o histórico vem do mais recente para o mais antigo: dá-lhe uma "idade" crescente
            for (i, v) in (hist ?? []).enumerated() { merge(v, source: "history", when: now - Double(i) * 3600) }
            for v in liked ?? [] { merge(v, source: "liked", when: nil) }
            for v in later ?? [] { merge(v, source: "later", when: nil) }
            save()
        }
    }

    private(set) var accountRun = 0

    /// Mudou de conta: passa para os vídeos dela e volta a ler as listas já no próximo Início
    func accountChanged() {
        accountRun += 1; lastRemote = nil
        account = Accounts.activeId
        read()
        onChange?()   // o Spotlight também só mostra os desta conta
    }

    func keepOnlyWatchLater(_ ids: Set<String>) {
        for id in entries.keys where !ids.contains(id) { entries[id]?.sources.remove("later") }
    }

    /// Chamado ao abrir um vídeo no Lumen: conta uma visualização.
    func recordPlay(_ v: Video) {
        guard !v.title.isEmpty, !v.isShort, v.thumbnail?.lastPathComponent != "frame0.jpg" else { return }
        merge(v, source: "app", when: Date().timeIntervalSince1970)
        entries[v.id]?.plays += 1
        save()
    }

    /// Está na lista "Ver mais tarde" (do que se leu do YouTube e do que se guardou no Lumen)
    func isInWatchLater(_ id: String) -> Bool { entries[id]?.sources.contains("later") == true }

    /// Atualiza a lista local depois de guardar/tirar de "Ver mais tarde"
    /// - Parameter run: o `accountRun` de quando se fez o pedido (se entretanto se mudou de conta, não conta)
    func setWatchLater(_ v: Video, _ on: Bool, run: Int? = nil) {
        guard run == nil || run == accountRun else { return }
        if on { merge(v, source: "later", when: nil) } else { entries[v.id]?.sources.remove("later") }
        save()
    }

    private func merge(_ v: Video, source: String, when: Double?) {
        guard v.playlistId == nil, !v.title.isEmpty else { return }
        var e = entries[v.id] ?? Entry(id: v.id, title: v.title, channel: v.channel,
                                       thumb: v.thumbnail?.absoluteString, plays: 0, last: 0, sources: [])
        if !v.title.isEmpty { e.title = v.title }
        if !v.channel.isEmpty { e.channel = v.channel }
        if let t = v.thumbnail { e.thumb = t.absoluteString }
        e.sources.insert(source)
        if let when { e.last = max(e.last, when) }
        entries[v.id] = e
    }

    /// Chamado depois de cada mudança guardada (o Spotlight atualiza-se)
    var onChange: (() -> Void)?

    private func save() {
        onChange?()
        if entries.count > 1500 {   // guarda só os mais relevantes
            let keep = entries.values.sorted { score($0, bonus: 0) > score($1, bonus: 0) }.prefix(1200)
            entries = Dictionary(uniqueKeysWithValues: keep.map { ($0.id, $0) })
        }
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: key) }
    }

    // MARK: Pesquisa

    nonisolated static func normalize(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "pt_PT"))
    }

    private static func words(_ s: String) -> [Substring] {
        normalize(s).split(whereSeparator: { !$0.isLetter && !$0.isNumber })
    }

    /// Relevância pessoal: vezes visto, quão recente, se tem gosto
    private func score(_ e: Entry, bonus: Double) -> Double {
        let ageDays = max(0, (Date().timeIntervalSince1970 - e.last) / 86_400)
        let recency = e.last > 0 ? max(0, 30 - ageDays) / 3 : 0      // até +10 nos últimos dias
        return Double(e.plays) * 8 + recency + (e.sources.contains("liked") ? 6 : 0)
            + (e.sources.contains("history") ? 3 : 0) + (e.sources.contains("later") ? 1 : 0) + bonus
    }

    /// Vídeos desta pessoa que correspondem ao texto: todas as palavras escritas têm de começar
    /// uma palavra do título ou do canal ("ex" encontra "To My Favorite Ex").
    func match(_ query: String, limit: Int) -> [Video] {
        let qWords = Self.words(query)
        guard !qWords.isEmpty else { return [] }
        let qFull = Self.normalize(query.trimmingCharacters(in: .whitespaces))
        var hits: [(Entry, Double)] = []
        for e in entries.values where !e.isShort {
            let w = Self.words(e.title + " " + e.channel)
            guard qWords.allSatisfy({ q in w.contains { $0.hasPrefix(q) } }) else { continue }
            let title = Self.normalize(e.title)
            // palavra inteira vale mais do que início de palavra ("ex" → "Ex" antes de "Ext.")
            let whole = qWords.filter { q in w.contains { $0 == q } }.count
            let bonus = (title.hasPrefix(qFull) ? 6 : 0) + (title.contains(qFull) ? 3 : 0) + whole * 5
            hits.append((e, score(e, bonus: Double(bonus))))
        }
        return hits.sorted { $0.1 > $1.1 }.prefix(limit).map { $0.0.video }
    }

    // MARK: Pesquisas recentes

    var recentSearches: [String] { defaults.stringArray(forKey: recentKey) ?? [] }

    func remember(search q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard t.count >= 2 else { return }
        var list = recentSearches.filter { Self.normalize($0) != Self.normalize(t) }
        list.insert(t, at: 0)
        defaults.set(Array(list.prefix(12)), forKey: recentKey)
    }

    func recent(matching q: String, limit: Int) -> [String] {
        let n = Self.normalize(q.trimmingCharacters(in: .whitespaces))
        return recentSearches.filter { n.isEmpty || Self.normalize($0).hasPrefix(n) }.prefix(limit).map { $0 }
    }
}
