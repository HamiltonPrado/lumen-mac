import SwiftUI
import WebKit

@MainActor
final class HomeModel: ObservableObject {
    enum Phase: Equatable { case idle, loading, loaded, failed(String) }

    @Published var phase: Phase = .idle
    @Published var hero: [Video] = []
    @Published var heroIndex = 0
    @Published var shelves: [Shelf] = []
    @Published var loggedIn = true
    /// O que esta pessoa vê no Lumen (para não recomendar de novo o que já viu muitas vezes)
    var library: PersonalLibrary?
    @Published var heroPaused = false      // rato por cima do destaque
    /// Categorias do Início (do próprio YouTube) e a escolhida (0 = Todos)
    @Published var chips: [HomeFeed.Chip] = []
    @Published var chipIndex = 0
    @Published var chipVideos: [Video] = []
    @Published var chipLoading = false
    private var chipCache: [String: [Video]] = [:]

    func selectChip(_ i: Int, store: WKWebsiteDataStore) {
        guard chips.indices.contains(i), i != chipIndex else { return }
        withAnimation(.smooth(duration: 0.2)) { chipIndex = i }
        chipLoading = false   // a categoria anterior podia ainda estar a carregar
        guard let token = chips[i].token else { chipVideos = []; return }   // "Todos"
        if let cached = chipCache[token] { chipVideos = ChannelBlocklist.shared.filter(cached); return }
        chipLoading = true
        chipVideos = []
        Task {
            let found = try? await HomeFeed.browse(token: token, store: store)
            guard chipIndex == i, chips.indices.contains(i), chips[i].token == token else { return }
            if let found { chipCache[token] = found }   // se falhou, escolher a categoria outra vez volta a pedir
            let v = found ?? []
            withAnimation(.easeOut(duration: 0.2)) { chipVideos = ChannelBlocklist.shared.filter(v); chipLoading = false }
        }
    }
    /// Escolhe uma categoria pelo nome; se o Início ainda está a carregar, escolhe-a quando chegar.
    func selectChip(named name: String, store: WKWebsiteDataStore) {
        if let i = chips.firstIndex(where: { $0.title == name }) { pendingChip = nil; selectChip(i, store: store) }
        else { pendingChip = name; pendingStore = store }
    }
    private var pendingChip: String?
    private var pendingStore: WKWebsiteDataStore?

    @Published var userPaused = false      // botão de pausa
    /// O Início está no ecrã (fora dele o destaque não roda: poupa bateria)
    var heroVisible = true
    /// Pausa automática: VoiceOver ligado ou "Reduzir movimento"
    var autoPaused: Bool {
        NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || ProcessInfo.processInfo.isLowPowerModeEnabled   // Baixo consumo: o destaque não roda sozinho
    }

    // Modo sofá: o Início não acaba nas filas, continua enquanto houver páginas
    @Published private(set) var more: [Video] = []
    @Published private(set) var moreLoading = false
    private var moreToken: String?
    private var moreFailed = Date.distantPast
    private var moreRun = 0   // cada lista nova: as páginas pedidas para a anterior já não contam
    private var watchedIds = Set<String>()
    /// Vai buscar uma página (trocada nos testes)
    var nextPage: @MainActor (String, WKWebsiteDataStore) async -> (videos: [Video], next: String?) = { await HomeFeed.homePage(token: $0, store: $1) }

    private var lastLoad: Date?
    private var accountRun = 0
    private var timer: Timer?

    var currentHero: Video? { hero.indices.contains(heroIndex) ? hero[heroIndex] : nil }

    /// O destaque tal como está nas definições (vazio se estiver desligado)
    var shownHero: [Video] { HeroStyle.current == .off ? [] : hero }

    /// Sem destaque, os vídeos dele abrem a fila "Para ti": senão as melhores sugestões desapareciam
    var shownShelves: [Shelf] {
        guard HeroStyle.current == .off, !hero.isEmpty else { return shelves }
        guard allRows.contains(where: { $0.kind == .forYou }) else {
            return [Shelf(kind: .forYou, title: L("Para ti"), videos: hero)] + shelves
        }
        return shelves.map { $0.kind == .forYou ? Shelf(kind: $0.kind, title: $0.title, videos: hero + $0.videos) : $0 }
    }

    func loadIfNeeded(store: WKWebsiteDataStore) {
        if let lastLoad, Date().timeIntervalSince(lastLoad) < 300, phase == .loaded { return }
        load(store: store)
    }

    func load(store: WKWebsiteDataStore) {
        if phase == .loading { return }
        if hero.isEmpty { phase = .loading }
        let run = accountRun
        Task {
            let (cookie, loggedIn) = await HomeFeed.cookieHeader(from: store)
            guard run == accountRun else { return }
            self.loggedIn = loggedIn
            async let homeReq = try? HomeFeed.fetchHome(cookie: cookie)
            async let subs = loggedIn ? (try? HomeFeed.fetch(path: "/feed/subscriptions", cookie: cookie)) : nil
            async let history = loggedIn ? (try? HomeFeed.fetch(path: "/feed/history", cookie: cookie)) : nil
            async let later = loggedIn ? (try? HomeFeed.fetch(path: "/playlist?list=WL", cookie: cookie)) : nil
            let (hm, s, h, w) = await (homeReq, subs, history, later)
            // mais escolha: a 1.ª página traz ~25 vídeos; vão-se buscar mais duas (com a sessão)
            var f = hm?.videos
            var next = hm?.next
            for _ in 0..<2 {
                guard loggedIn, let t = next else { break }
                let page = await HomeFeed.homePage(token: t, store: store)
                f = (f ?? []) + page.videos
                next = page.next
            }
            guard run == accountRun else { return }   // mudou de conta entretanto: isto era da outra
            self.chips = hm?.chips ?? []
            if loggedIn, hm?.loggedOut == true {
                // cookies existem mas o YouTube já não os aceita: pedir para iniciar sessão de novo
                self.loggedIn = false
                TestMode.log("HOME o YouTube deu a sessão como terminada")
            }

            if let s, !s.isEmpty { SubscribedChannels.shared.recency = ChannelRecency(SubscriptionFeed(s, complete: true).days(now: Date())) { !$0.watched } }
            guard f != nil || s != nil else {
                phase = .failed(L("Verifica a ligação à Internet e tenta novamente."))
                pendingChip = nil   // não escolher "Música" mais tarde, de surpresa
                return
            }
            // escolha e ordem: sem repetidos, sem o que já se viu, canais variados (HomeRecommender)
            let watched = Set((h ?? []).filter { ($0.progress ?? 1) > 0.5 }.map(\.id))
            let picked = HomeRecommender.pick(ChannelBlocklist.shared.filter(f ?? []), watched: watched, library: library ?? PersonalLibrary())
            let heroPick = picked.hero
            let recommended = picked.forYou
            HomeRecommender.recordShown(heroPick + recommended.prefix(8))
            HomeRecommender.recordHero(heroPick)
            // o que não coube no destaque nem em "Para ti" (limites de quantidade e por canal) abre a continuação
            let used = Set((heroPick + recommended).map(\.id))
            startMore((f ?? []).filter { !used.contains($0.id) }, token: loggedIn ? next : nil, watched: watched)
            TestMode.log("HOME candidatos=\(f?.count ?? 0) destaque=\(heroPick.count) para-ti=\(recommended.count) vistos=\(watched.count)")

            var rows: [Shelf] = []
            let inProgress = ((h ?? []) + (w ?? [])).filter { ($0.progress ?? 0) > 0.03 && ($0.progress ?? 1) < 0.95 }
            var seen = Set<String>()
            let resume = inProgress.filter { seen.insert($0.id).inserted }
            if !resume.isEmpty { rows.append(Shelf(kind: .continueWatching, title: L("Continuar a ver"), videos: Array(resume.prefix(20)))) }
            if !recommended.isEmpty { rows.append(Shelf(kind: .forYou, title: L("Para ti"), videos: recommended)) }
            if let s, !s.isEmpty { rows.append(Shelf(kind: .subscriptions, title: L("Novidades das subscrições"), videos: Array(s.prefix(24)))) }
            if let w, !w.isEmpty { rows.append(Shelf(kind: .watchLater, title: L("Ver mais tarde"), videos: Array(w.prefix(24)))) }

            self.allRows = rows
            withAnimation(.easeOut(duration: 0.3)) {
                self.hero = heroPick
                self.chipIndex = 0
                self.chipVideos = []
                self.chipLoading = false
                self.chipCache = [:]
                self.heroIndex = 0
                self.shelves = Self.arrange(rows)
                self.phase = .loaded
            }
            self.lastLoad = Date()
            startTimer()
            Self.returnFreedMemory()
            if let name = pendingChip, let store = pendingStore {   // só uma tentativa: se não houver, fica em "Todos"
                pendingChip = nil
                if let i = chips.firstIndex(where: { $0.title == name }) { selectChip(i, store: store) }
            }
        }
    }

    // MARK: - Mais vídeos (modo sofá)

    func startMore(_ videos: [Video], token: String?, watched: Set<String>) {
        watchedIds = watched; moreToken = token; moreFailed = .distantPast
        moreRun += 1; moreLoading = false
        more = []
        more = fresh(videos)
    }

    /// Mais páginas do Início, até haver vídeos novos que cheguem para umas filas
    func loadMore(store: WKWebsiteDataStore) {
        guard !moreLoading, moreToken != nil, Date().timeIntervalSince(moreFailed) > 10 else { return }
        moreLoading = true
        let run = moreRun
        let shown = Set((hero + allRows.flatMap(\.videos)).map(\.id))
        Task {
            var found: [Video] = []
            for _ in 0..<3 where found.count < 15 {
                guard let t = moreToken else { break }
                let page = await nextPage(t, store)
                guard run == moreRun else { return }   // o Início recarregou ou mudou de conta entretanto
                if page.videos.isEmpty && page.next == nil { moreFailed = Date(); break }   // sem rede: o código fica para outra tentativa
                moreToken = page.next
                found = fresh(found + page.videos).filter { !shown.contains($0.id) }   // só contam os que são mesmo novos
            }
            more += found
            moreLoading = false
        }
    }

    /// Sem vistos, bloqueados, recusados nem repetidos
    private func fresh(_ videos: [Video]) -> [Video] {
        var seen = Set(more.map(\.id))
        return ChannelBlocklist.shared.filter(videos).filter {
            !HomeRecommender.isDismissed($0.id) && !watchedIds.contains($0.id) && ($0.progress ?? ResumeStore.fraction($0.id) ?? 0) < 0.85
                && seen.insert($0.id).inserted
        }
    }

    // MARK: - Carrossel do destaque

    func showHero(_ i: Int) {
        guard !hero.isEmpty else { return }
        let n = (i % hero.count + hero.count) % hero.count
        withAnimation(.easeInOut(duration: 0.5)) { heroIndex = n }
        startTimer() // reinicia a contagem depois de uma escolha manual
    }

    func startTimer() {
        timer?.invalidate()
        guard hero.count > 1, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.autoAdvanceHero() }
        }
    }

    /// Um "tique" do carrossel. Os testes chamam-no diretamente (`TL_TEST_ACTIVE` conta como app à frente).
    func autoAdvanceHero() {
        // a lista pode ter ficado vazia entretanto (mudar de conta, recarregar, esconder vídeos)
        guard shownHero.count > 1, heroVisible, NSApp.isActive || TestMode.flag("ACTIVE"),
              !heroPaused, !userPaused, !autoPaused else { return }
        withAnimation(.easeInOut(duration: 0.8)) { heroIndex = (heroIndex + 1) % hero.count }
    }

    /// Depois de ler as páginas do YouTube (vários MB de JSON) a memória fica livre mas presa ao processo;
    /// isto devolve-a já ao sistema em vez de esperar que ele a peça.
    static func returnFreedMemory() {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) { malloc_zone_pressure_relief(nil, 0) }
    }

    // MARK: - Filas do Início (escolhidas nas Definições)

    /// Todas as filas carregadas, antes de aplicar a escolha da pessoa
    var allRows: [Shelf] = []

    /// As filas que se podem escolher, com o nome que aparece nas Definições
    static let shelfChoices: [(kind: Shelf.Kind, title: String)] = [
        (.continueWatching, L("Continuar a ver")), (.forYou, L("Para ti")),
        (.subscriptions, L("Novidades das subscrições")), (.watchLater, L("Ver mais tarde")),
    ]

    /// Ordem e visibilidade guardadas: "forYou,-watchLater,…" ("-" = escondida). As que faltam vão no fim.
    static func shelfLayout() -> [(kind: Shelf.Kind, visible: Bool)] {
        let raw = TestMode.defaults.string(forKey: Pref.homeShelves) ?? ""
        var out: [(Shelf.Kind, Bool)] = raw.split(separator: ",").compactMap { part in
            let hidden = part.hasPrefix("-")
            return Shelf.Kind(rawValue: String(hidden ? part.dropFirst() : part)).map { ($0, !hidden) }
        }
        for c in shelfChoices where !out.contains(where: { $0.0 == c.kind }) { out.append((c.kind, true)) }
        return out.filter { k in shelfChoices.contains { $0.kind == k.0 } }
    }

    static func saveShelfLayout(_ l: [(kind: Shelf.Kind, visible: Bool)]) {
        TestMode.defaults.set(l.map { ($0.visible ? "" : "-") + $0.kind.rawValue }.joined(separator: ","), forKey: Pref.homeShelves)
    }

    static func arrange(_ rows: [Shelf]) -> [Shelf] {
        shelfLayout().compactMap { item in item.visible ? rows.first { $0.kind == item.kind } : nil }
    }

    /// As Definições mudaram: volta a arrumar as filas já carregadas
    func applyShelfLayout() {
        let new = Self.arrange(allRows)
        guard new.map(\.kind) != shelves.map(\.kind) else { return }   // as definições mudam por muitos motivos
        withAnimation(.smooth(duration: 0.25)) { shelves = new }
    }

    /// Mudou de conta: o Início volta a carregar do zero
    func reset() {
        accountRun += 1; chipLoading = false
        more = []; moreToken = nil; moreLoading = false; moreRun += 1; watchedIds = []
        hero = []; shelves = []; allRows = []; chips = []; chipIndex = 0; chipVideos = []; chipCache = [:]
        heroIndex = 0; phase = .idle; lastLoad = nil; loggedIn = true
    }

    /// "Não tenho interesse": tira o vídeo do que está no ecrã
    func remove(_ id: String) {
        withAnimation(.smooth(duration: 0.25)) {
            hero.removeAll { $0.id == id }
            more.removeAll { $0.id == id }
            if heroIndex >= hero.count { heroIndex = 0 }
            allRows = allRows.map { Shelf(kind: $0.kind, title: $0.title, videos: $0.videos.filter { $0.id != id }) }
            shelves = Self.arrange(allRows)
            chipVideos.removeAll { $0.id == id }
        }
    }

    /// Depois de bloquear um canal: tira-o já do que está no ecrã
    func applyBlocklist() {
        let b = ChannelBlocklist.shared
        withAnimation(.smooth(duration: 0.25)) {
            hero = b.filter(hero)
            more = b.filter(more)
            if heroIndex >= hero.count { heroIndex = 0 }
            allRows = allRows.map { s in
                s.kind == .forYou ? Shelf(kind: s.kind, title: s.title, videos: b.filter(s.videos)) : s
            }
            shelves = Self.arrange(allRows)
            chipVideos = b.filter(chipVideos)
        }
    }
}
