import AppKit
import SwiftUI
import WebKit

/// Navegação entre ecrãs: Início e páginas nativas, vídeos, canais, site completo, voltar/avançar e mini-leitor.
extension Browser {
    /// Ao sair de um ecrã nativo, guarda-o para o "Voltar".
    func leaveNative() {
        if let p = nativePage { origin = p } else if showingHome { origin = nil }
        nativePage = nil
        showingHome = false
    }

    // MARK: - Mini-leitor

    /// Ao sair do ecrã de vídeo: se houver vídeo, passa para o mini-leitor (em vez de o parar).
    func enterMiniIfWatching() -> Bool {
        if isCastingYouTube {   // o vídeo está na TV: em vez de um mini-leitor parado, a barra "a ver na TV"
            if let v = lightVideo, v.id == castVideo?.id { castVideo = v }
            miniPlayer = false
            return false
        }
        guard lightVideo != nil, !player.ended, UserDefaults.standard.bool(forKey: Pref.miniPlayer) else { return false }
        if !miniPlayer { withAnimation(.smooth(duration: 0.35)) { miniPlayer = true } }
        return true
    }

    /// Volta ao ecrã de vídeo a partir do mini-leitor.
    func expandMini() {
        guard let v = lightVideo else { return }
        let from = leavingPlace()
        defer { recordMove(from: from) }
        origin = nativePage
        withAnimation(.smooth(duration: 0.35)) { showingHome = false; nativePage = nil; miniPlayer = false }
        title = v.title
    }

    /// Fecha o mini-leitor: pára o vídeo e liberta a memória.
    func closeMini() {
        withAnimation(.smooth(duration: 0.25)) { lightVideo = nil; miniPlayer = false }
        webView.load(URLRequest(url: URL(string: "about:blank")!))
        releaseWebMemory()
    }

    // MARK: - Ecrãs

    func go(_ d: Destination) {
        if couchMode { leaveCouch() }   // senão a página mudava por trás das filas
        if d == .home { showHome(); return }
        if d == .shorts { openShorts(); return }
        if d == .music, home.chips.contains(where: { $0.title == L("Música") }) || home.phase != .loaded {
            // a categoria "Música" do Início é feita à medida (o canal Música do YouTube quase não tem vídeos)
            showHome()
            home.selectChip(named: L("Música"), store: webView.configuration.websiteDataStore)
            return
        }
        if case .channel(let path, _)? = NativePage.forPath(d.path) { show(.channel(path: path, name: d.title)); return }
        if let p = NativePage.forPath(d.path) { show(p); return }
        rememberBeforeWeb()
        leaveNative()
        lightVideo = nil
        webView.load(URLRequest(url: d.url))
    }

    /// Mostra uma página nativa e liberta a página do YouTube da memória.
    /// - Parameter from: de onde se veio, se já tiver mudado antes (a pesquisa muda o filtro primeiro)
    func show(_ p: NativePage, force: Bool = false, from: Place?? = nil) {
        let from = from ?? leavingPlace()
        defer { recordMove(from: from) }
        keySelection = nil
        let keepVideo = enterMiniIfWatching()
        withAnimation(.easeInOut(duration: 0.2)) {
            showingHome = false; nativePage = p
            if !keepVideo { lightVideo = nil }
        }
        title = p.title
        pages.load(p, store: webView.configuration.websiteDataStore, force: force)
        if !keepVideo {
            if webView.url?.absoluteString != "about:blank" {
                webView.load(URLRequest(url: URL(string: "about:blank")!))
            }
            releaseWebMemory()
        }
    }

    /// - Parameter keepPlace: com o mini-leitor ativo, troca o vídeo sem sair da página onde se está
    /// - Parameter resume: continua onde o vídeo ficou, mesmo numa lista
    /// - Parameter startAt: começa neste segundo (link com tempo, última sessão)
    func open(_ v: Video, keepPlace: Bool = false, resume: Bool = false, startAt: Double? = nil) {
        if openPlaylistPage(v) { return }
        let from = leavingPlace()
        defer { recordMove(from: from) }
        if shortsMode, !shorts.contains(v.id) { shortsMode = false }   // abriu um vídeo normal: sai dos Shorts
        if let cur = lightVideo, cur.id != v.id, !goingBack {
            playedStack.append(cur)
            if playedStack.count > 50 { playedStack.removeFirst() }
        }
        goingBack = false
        if continueOffer != nil { continueOffer = nil }
        HomeRecommender.opened(v.id)   // abriu: deixa de contar como "apareceu e não foi aberto"   // abriu outro vídeo: já não faz sentido oferecer
        if let cur = lightVideo, cur.id != v.id {
            let s = upNextAfterQueue(excluding: cur.id)
            if !s.isEmpty { previousSuggestions = s }
        }
        countdownTask?.cancel(); upcoming = nil; countdown = nil
        let stayMini = keepPlace && miniPlayer
        if !stayMini {
            leaveNative()
            miniPlayer = false
            miniDrag = .zero
        }
        guard lightEnabled else { lightVideo = nil; webView.load(URLRequest(url: v.watchURL)); return }
        // Mix: guarda a lista (as músicas chegam com a página do vídeo) e toca uma de cada vez.
        // Clicar numa música do Mix mantém o Mix; abrir outro vídeo sai dele.
        // Vídeo da fila: sai dela e não interrompe o Mix (que continua depois).
        let fromUserQueue = userQueue.contains { $0.id == v.id }
        if fromUserQueue { userQueue.removeAll { $0.id == v.id } }
        if let list = v.playlistId {
            queueListId = list; queue = []; queueTitle = ""; mixCursor = v.id; queueIsMix = list.hasPrefix("RD")
            if !queueIsMix { musicMode = false }   // uma playlist pode ser de vídeos para ver; num Mix fica como estava
        } else if queue.contains(where: { $0.id == v.id }) {
            mixCursor = v.id
        } else if !fromUserQueue || (lightVideo == nil && castVideo == nil) {
            // sem nada a tocar, a lista que cá ficou é de um vídeo já fechado: depois da fila voltava-se a ela
            queueListId = nil; queue = []; queueTitle = ""; mixCursor = nil; queueIsMix = false
        }
        let flies = !stayMini && !shortsMode && !couchMode && !(musicMode && queueListId != nil)
            && CardFlight.shared.open(v, from: from, window: webView.window?.frame.size)
        withAnimation(flies ? nil : .easeInOut(duration: 0.2)) { lightVideo = v }
        title = v.title
        player.reset()
        if v.playlistId == nil { library.recordPlay(v) }   // num Mix, conta depois de saber a música real
        // Continuar onde se ficou: primeiro o que se viu neste Mac; senão o progresso do YouTube
        // (a barra vermelha do cartão: vídeos vistos no telemóvel ou no site)
        let resumable = !shortsMode && v.playlistId == nil && (resume || !queue.contains { $0.id == v.id })
        pendingResume = resumable ? ResumeStore.position(v.id, channel: v.channel) : nil
        pendingResumeFraction = resumable && pendingResume == nil ? v.progress.flatMap { $0 > 0.02 && $0 < 0.95 ? $0 : nil } : nil
        // com a duração do cartão já se sabe o segundo, e o vídeo abre logo lá
        if let f = pendingResumeFraction, let d = v.badge.flatMap(PlayerState.seconds(clock:)) {
            pendingResumeFraction = nil
            if ResumeStore.worthResuming(at: f * d, duration: d, channel: v.channel) { pendingResume = f * d }
        }
        if let startAt { pendingResume = startAt; pendingResumeFraction = nil }
        lastSavedTime = 0
        resumedFrom = nil
        if trayChoice != nil { trayChoice = nil }
        unplayable = nil; startsAt = nil; chatReplay = nil
        comments.load(videoId: v.id, playlistId: queueListId)
        actions.load(videoId: v.id, store: webView.configuration.websiteDataStore)
        loadSegments(for: v.id)
        player.loop = false
        endedHandled = false
        endedWaitingForNext = false
        channelRateApplied = false
        captionsApplied = false
        loadLightPlayer(v.id)   // sem list=: a app controla a ordem (o leitor do YouTube saltava para fora do Mix)
        DispatchQueue.main.async { [weak self] in self?.releaseTextFocus() }   // atalhos ativos logo no vídeo
        if isCastingYouTube { castCurrentVideo() }
    }

    /// O YouTube recusa este vídeo (o leitor ficava preto, sem explicação).
    /// Num Mix, na fila ou nos Shorts passa ao seguinte sozinho; senão mostra o motivo.
    func markUnplayable(_ reason: String, id: String) {
        withAnimation(.smooth(duration: 0.2)) { unplayable = reason }
        TestMode.log("UNPLAYABLE \(id): \(reason.prefix(60))")
        // (uma estreia fica à vista mesmo com fila: é ali que se marca o lembrete)
        guard shortsMode || inMix || !userQueue.isEmpty && startsAt == nil else { return }
        showToast(L("Vídeo indisponível: a passar ao seguinte"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.lightVideo?.id == id, self.unplayable != nil, self.player.duration == 0 else { return }
            if self.shortsMode { self.nextShort() } else { self.playNext() }
        }
    }

    /// Quando a página do vídeo chega: título e dono reais (com link para o canal) e, num Mix, as músicas.
    func enrich(with info: WatchInfo) {
        guard let cur = lightVideo, cur.id == info.videoId else { return }
        startsAt = info.startsAt
        if chatReplay != info.chatReplay { withAnimation(.smooth(duration: 0.25)) { chatReplay = info.chatReplay } }
        if let reason = info.unplayableReason, player.duration == 0 { markUnplayable(reason, id: cur.id) }
        if queueListId != nil, queue.isEmpty, !info.playlist.isEmpty {
            withAnimation(.smooth(duration: 0.25)) { queue = info.playlist; queueTitle = info.playlistTitle }
        } else if queueIsMix, inMix {
            extendMix(with: info.playlist)
        }
        // acabou antes de haver sugestões: agora já há (relacionados ou músicas do Mix)
        if endedWaitingForNext, player.ended { DispatchQueue.main.async { self.handleEndedWithNext() } }
        guard !info.title.isEmpty || !info.ownerName.isEmpty else { return }
        let meta = [info.views, info.relative.isEmpty ? info.date : info.relative].filter { !$0.isEmpty }.joined(separator: " · ")
        let better = Video(id: cur.id, playlistId: nil,
                           title: info.title.isEmpty ? cur.title : info.title,
                           channel: info.ownerName.isEmpty ? cur.channel : info.ownerName,
                           meta: meta.isEmpty ? cur.meta : meta, badge: cur.badge,
                           thumbnail: cur.thumbnail ?? Video.fallbackThumb(cur.id),
                           avatar: info.ownerAvatar ?? cur.avatar, progress: cur.progress,
                           channelPath: info.ownerPath ?? cur.channelPath)
        lightVideo = better
        title = better.title
        if shortsMode { shorts.update(better) }
        if cur.playlistId != nil || cur.title.isEmpty { library.recordPlay(better) }
    }

    /// Abre um vídeo de que só sabemos o id (links dentro das páginas do YouTube);
    /// o título e o canal chegam depois via oEmbed (pedido pequeno).
    func openWatch(id: String, playlistId: String?, startAt: Double? = nil) {
        guard Browser.isVideoId(id) else { return }
        let playlistId = playlistId.flatMap { Browser.isPlaylistId($0) ? $0 : nil }
        let stub = Video(id: id, playlistId: playlistId, title: "", channel: "", meta: "",
                         badge: nil, thumbnail: nil, avatar: nil, progress: nil)
        open(stub, startAt: startAt)
        Task {
            guard let v = await Self.basicInfo(id: id, playlistId: playlistId),
                  lightVideo?.id == id, lightVideo?.title.isEmpty == true else { return }
            lightVideo = v
            title = v.title
            library.recordPlay(v)
        }
    }

    /// Título e canal de um vídeo de que só se sabe o id
    static func basicInfo(id: String, playlistId: String?) async -> Video? {
        guard let u = URL(string: "https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v=\(id)"),
              let (data, _) = try? await URLSession.shared.data(from: u),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return Video(id: id, playlistId: playlistId, title: j["title"] as? String ?? "",
                     channel: j["author_name"] as? String ?? "", meta: "", badge: nil,
                     thumbnail: nil, avatar: nil, progress: nil,
                     channelPath: (j["author_url"] as? String).flatMap { URL(string: $0)?.path() })
    }

    /// Canal nativo
    func openChannel(_ path: String, name: String = "") {
        guard case .channel(let cp, _)? = NativePage.forPath(path) else { return }
        SubscribedChannels.shared.markSeen(path: cp)
        show(.channel(path: cp, name: name))
    }

    /// Abre uma página no site completo do YouTube, de propósito (sem a trocar pela nativa).
    func openWebPath(_ path: String) {
        guard let url = HomeFeed.youtubeURL(path) else { return }
        rememberBeforeWeb()
        leaveNative()
        lightVideo = nil
        allowFullWatchOnce = true
        webView.load(URLRequest(url: url))
    }

    /// Página completa do vídeo atual (comentários, descrição) — mais pesada.
    func openFullPage() {
        guard let v = lightVideo else { return }
        rememberBeforeWeb()
        allowFullWatchOnce = true
        withAnimation(.easeInOut(duration: 0.2)) { lightVideo = nil }
        webView.load(URLRequest(url: v.watchURL))
    }

    func openPath(_ path: String) {
        if path == "/" { showHome(); return }
        if let p = NativePage.forPath(path) { show(p); return }
        guard let url = HomeFeed.youtubeURL(path) else { return }
        rememberBeforeWeb()
        leaveNative()
        lightVideo = nil
        webView.load(URLRequest(url: url))
    }

    /// Mostra o Início nativo e descarrega a página do YouTube (liberta a maior parte da RAM).
    func showHome(forceRefresh: Bool = false) {
        let from = leavingPlace()
        defer { recordMove(from: from) }
        keySelection = nil
        let keepVideo = enterMiniIfWatching()
        withAnimation(.easeInOut(duration: 0.2)) {
            showingHome = true; nativePage = nil
            if !keepVideo { lightVideo = nil }
        }
        origin = nil
        title = L("Início")
        let store = webView.configuration.websiteDataStore
        forceRefresh ? home.load(store: store) : home.loadIfNeeded(store: store)
        library.refresh(store: store)
        if !keepVideo {
            if webView.url?.absoluteString != "about:blank" {
                webView.load(URLRequest(url: URL(string: "about:blank")!))
            }
            releaseWebMemory()
        }
    }

    // MARK: - Voltar / avançar / pesquisar

    var backEnabled: Bool { !backPlaces.isEmpty || !showingHome }
    var forwardEnabled: Bool { currentPlace == nil ? (canGoForward || !forwardPlaces.isEmpty) : !forwardPlaces.isEmpty }

    /// Voltar: nos ecrãs nativos segue o histórico da app; no site do YouTube segue o do site
    /// e, no início dele, regressa ao ecrã nativo de onde se veio.
    func goBack() {
        if couchMode { couchBack(); return }
        if shortsMode { exitShorts(); return }
        if currentPlace != nil { _ = goBackPlace(); return }
        if let b = webView.backForwardList.backItem, b.url.absoluteString != "about:blank" {
            let backIsLight = b.url.host() == "player.tubelimpo.local"
            if !backIsLight { withAnimation(.easeInOut(duration: 0.2)) { lightVideo = nil } }
            webView.goBack()
        } else {
            // no início do histórico do site: volta ao ecrã nativo e deixa o site no Avançar
            if let u = webView.url, u.absoluteString != "about:blank" { forwardPlaces.append(.web(u)) }
            let prev = backPlaces.popLast() ?? .home
            visit(prev)
        }
    }

    func goForward() {
        if couchMode { return }
        if currentPlace == nil, webView.canGoForward {
            leaveNative()
            if webView.backForwardList.forwardItem?.url.host() != "player.tubelimpo.local" { lightVideo = nil }
            webView.goForward()
            return
        }
        _ = goForwardPlace()
    }

    /// Ao sair para o site completo: guarda o ecrã nativo para o Voltar
    func rememberBeforeWeb() {
        guard !navigatingHistory, let cur = leavingPlace() else { return }
        backPlaces.append(cur)
        forwardPlaces.removeAll()
    }

    func reload() {
        let store = webView.configuration.websiteDataStore
        if showingHome { home.load(store: store) }
        else if nativePage?.key == "list:/feed/history", !pages.historyQuery.isEmpty { pages.searchHistory(pages.historyQuery, store: store) }
        else if let p = nativePage { pages.load(p, store: store, force: true) }
        // o leitor é uma página feita pela app: recarregá-la pela WebView dava uma página que não existe
        else if lightVideo != nil, lightEnabled { reloadPlayer(at: player.time) }
        else { webView.reload() }
    }

    /// Muda um filtro da pesquisa no ecrã e volta a pesquisar
    func setSearchFilter(_ f: SearchFilter) {
        guard let p = nativePage, case .search = p, f != pages.filter else { return }
        pages.filter = f
        pages.load(p, store: webView.configuration.websiteDataStore)
    }

    func search(_ text: String) {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        library.remember(search: q)
        let from = leavingPlace()
        pages.filter = SearchFilter()   // cada pesquisa nova começa sem filtros
        show(.search(q), from: from)
    }
}

// MARK: - Continuar onde ficou

extension Browser {
    func resumeLastSession() {
        guard let s = continueOffer else { return }
        withAnimation(.smooth(duration: 0.25)) { continueOffer = nil }
        open(s.video, startAt: s.time)   // também em vídeos curtos: foi onde a app fechou
        // a lista e a fila também voltam (antes só o vídeo: o resto do Mix perdia-se)
        if let l = s.list, l.items.contains(where: { $0.id == s.id }) {
            queue = l.items.map(\.video); queueTitle = l.title; queueListId = l.listId
            queueIsMix = l.isMix; mixCursor = s.id
        }
    }

    func dismissContinueOffer() {
        withAnimation(.smooth(duration: 0.25)) { continueOffer = nil }
        LastSession.clear()
    }

    /// Um Mix do YouTube não acaba: a página de cada música traz as 25 seguintes a partir dela.
    /// As que ainda não estão na lista entram no fim (antes, depois da 25.ª passava aos relacionados).
    func extendMix(with window: [Video]) {
        var known = Set(queue.map(\.id))
        let fresh = ChannelBlocklist.shared.filter(window).filter { $0.playlistId == nil && known.insert($0.id).inserted }
        guard !fresh.isEmpty else { return }
        withAnimation(.smooth(duration: 0.25)) { queue += fresh }
        TestMode.log("MIX +\(fresh.count) músicas (total \(queue.count))")
    }

    /// Baralha as músicas que faltam no Mix / playlist (a que toca e as já ouvidas ficam no sítio)
    func shuffleQueueRest() {
        guard let i = queue.firstIndex(where: { $0.id == lightVideo?.id }), i + 2 < queue.count else { return }
        withAnimation(.smooth(duration: 0.3)) { queue = Array(queue[...i]) + queue[(i + 1)...].shuffled() }
        showToast(L("A seguir baralhado"))
    }

    /// "Música 3 de 25" e, num Mix, que continua sem fim
    var mixSubtitle: String {
        let n = queue.count
        guard let i = queue.firstIndex(where: { $0.id == lightVideo?.id }) else {
            return L("%lld músicas · tocam por ordem", n)
        }
        return queueIsMix ? L("Música %lld de %lld · o Mix continua sem fim", i + 1, n)
                          : L("Música %lld de %lld", i + 1, n)
    }
}

extension Browser {
    /// A lista a guardar para a próxima sessão: até 200 vídeos à volta do atual (um Mix pode não ter fim)
    func savedList(around id: String) -> LastSession.SavedList? {
        guard !queue.isEmpty, let i = queue.firstIndex(where: { $0.id == id }) else { return nil }
        let from = max(0, i - 50), to = min(queue.count, from + 200)
        return LastSession.SavedList(listId: queueListId, title: queueTitle, isMix: queueIsMix,
                                     items: queue[from..<to].map(LastSession.Item.init))
    }
}
