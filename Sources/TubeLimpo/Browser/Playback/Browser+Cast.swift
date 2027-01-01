import AppKit
import SwiftUI

/// Ver na TV: AirPlay (o vídeo vai do Mac para a TV) e o YouTube da própria TV.
extension Browser {
    /// Abre a lista do macOS com as TVs e colunas AirPlay (tem de correr no frame do vídeo:
    /// o evaluateJavaScript conta como gesto do utilizador, um postMessage não).
    func showAirPlayPicker() {
        let js = "document.querySelector('video')?.webkitShowPlaybackTargetPicker()"
        if let frame = playerFrame { webView.evaluateJavaScript(js, in: frame, in: .page) }
        else { showToast(L("Abre um vídeo para o ver na TV")) }
    }
}

// MARK: - YouTube na TV

extension Browser {
    private static let savedTVsKey = "castScreens"
    /// Nos testes a lista verdadeira não se toca; só o SAVEDTV a lê, para ver se o YouTube ainda dá acesso
    private static var tvDefaults: UserDefaults { TestMode.flag("SAVEDTV") ? .standard : TestMode.defaults }

    /// TVs já usadas (associadas por código ou encontradas com a app aberta)
    var savedTVs: [CastScreen] {
        guard let d = Self.tvDefaults.data(forKey: Self.savedTVsKey),
              let l = try? JSONDecoder().decode([CastScreen].self, from: d) else { return [] }
        return l
    }

    /// Guarda a TV e devolve-a com o que já se sabia dela (o nome que a pessoa deu, como se abre lá o YouTube)
    @discardableResult
    private func remember(_ new: CastScreen) -> CastScreen {
        guard new.screenId != nil else { return new }
        var s = new
        if let old = savedTVs.first(where: { $0.isSame(as: new) }) {
            s.name = old.name
            s.appURL = s.appURL ?? old.appURL
            s.castService = s.castService ?? old.castService
        }
        let l = [s] + savedTVs.filter { !$0.isSame(as: s) }
        if let d = try? JSONEncoder().encode(Array(l.prefix(8))) { Self.tvDefaults.set(d, forKey: Self.savedTVsKey) }
        return s
    }

    /// Mudar o nome de uma TV guardada (o código dá nomes genéricos, como "YouTube on TV")
    func renameTV(_ s: CastScreen) {
        let alert = NSAlert()
        alert.messageText = L("Nome da TV")
        let field = NSTextField(string: s.name)
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: L("Guardar"))
        alert.addButton(withTitle: L("Cancelar"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var r = s; r.name = name
        var l = savedTVs.map { $0.id == s.id ? r : $0 }
        if !l.contains(where: { $0.id == s.id }) { l.insert(r, at: 0) }
        if let d = try? JSONEncoder().encode(l) { Self.tvDefaults.set(d, forKey: Self.savedTVsKey) }
        tv.targets = tv.targets.map { $0.id == s.id ? r : $0 }
        if castingTo?.id == s.id { castingTo = r }
    }

    func forgetTV(_ s: CastScreen) {
        let l = savedTVs.filter { $0.id != s.id }
        if let d = try? JSONEncoder().encode(l) { Self.tvDefaults.set(d, forKey: Self.savedTVsKey) }
        tv.targets.removeAll { $0.id == s.id }
    }

    var isCastingYouTube: Bool { castingTo != nil }

    /// A última TV usada, para a oferecer nos menus
    var lastTV: CastScreen? { savedTVs.first }

    /// Procura TVs na rede (a primeira vez o macOS pede autorização para a rede local)
    func scanTVs(force: Bool = false) {
        if tv.targets.isEmpty { tv.targets = savedTVs }
        guard !tv.scanning, force || tv.lastScan.map({ Date().timeIntervalSince($0) > 30 }) ?? true else { return }
        tv.scanning = true
        Task {
            async let online: Void = checkTVsOnline()
            async let android = GoogleCast.scan()
            let found = await DIALDiscovery.scan() + android
            await online
            tv.lastScan = Date()
            withAnimation(.smooth(duration: 0.2)) {
                tv.targets = CastScreen.merge(found: found, saved: savedTVs)
                tv.networkBlocked = DIALDiscovery.lastError == EHOSTUNREACH   // o macOS não deixa ver a rede local
                tv.scanning = false
            }
            TestMode.log("CAST procura: \(found.count) na rede, \(tv.targets.count) no total")
        }
    }

    /// Pergunta ao YouTube quais das TVs guardadas estão ligadas (não se liga a elas)
    private func checkTVsOnline() async {
        await withTaskGroup(of: (String, String?, Bool?).self) { group in
            for id in savedTVs.compactMap(\.screenId) {
                let known = tv.tokens[id]
                group.addTask {
                    var token = known
                    if token == nil { token = await LoungeAPI.loungeToken(screenId: id) }
                    guard let token else { return (id, nil, nil) }
                    return (id, token, await LoungeAPI.isOnline(token: token))
                }
            }
            for await (id, token, on) in group {
                if let token { tv.tokens[id] = token }
                tv.online[id] = on
            }
        }
    }

    /// "Associar com código de TV" (Definições do YouTube na TV → Associar com código de TV)
    func pairTV(code: String) async -> Bool {
        guard let (screen, token) = await LoungeAPI.pair(code: code), let id = screen.screenId else { return false }
        tv.tokens[id] = token
        tv.online[id] = true
        let saved = remember(screen)
        if !tv.targets.contains(where: { $0.screenId == id }) { tv.targets.insert(saved, at: 0) }
        return true
    }

    // MARK: Ligar

    /// Manda um vídeo (por defeito o que está aberto) para a TV e passa a comandá-la daqui.
    /// `remoteOnly`: só liga o comando, sem mudar o que a TV está a mostrar.
    func castTo(_ target: CastScreen, video: Video? = nil, remoteOnly: Bool = false) {
        let v = remoteOnly ? nil : video ?? lightVideo
        guard remoteOnly || v != nil else { showToast(L("Abre um vídeo para o ver na TV")); return }
        guard tv.connecting == nil else { return }
        tv.connecting = target.id
        Task {
            defer { tv.connecting = nil }
            var screen = target
            // Android TV e Chromecast: abre lá o YouTube (também liga a TV, se estiver em espera).
            // Com o YouTube já aberto e à escuta não se mexe: podia recomeçar a app.
            var channel: CastChannel?
            defer { if let channel { Task { try? await Task.sleep(for: .seconds(5)); channel.close() } } }
            var ready = false
            if let service = screen.castService {
                if let id = screen.screenId, let token = tv.tokens[id] { ready = await LoungeAPI.isOnline(token: token) == true }
                if !ready, let r = await GoogleCast.openYouTube(service: service) {
                    screen.screenId = r.screenId; channel = r.channel; ready = true
                }
            }
            // app do YouTube fechada na TV: abre-a (DIAL) e espera que fique pronta. Também numa TV já conhecida:
            // antes mandava-se o vídeo para uma app fechada e não acontecia nada.
            if !ready, let app = screen.appURL {
                var state = await DIALDiscovery.youtubeApp(app)
                if state?.running == false {
                    _ = await DIALDiscovery.launchYouTube(app)
                    for _ in 0..<15 {
                        try? await Task.sleep(for: .seconds(1))
                        state = await DIALDiscovery.youtubeApp(app)
                        if state?.running == true, state?.screenId != nil || screen.screenId != nil { break }
                    }
                }
                if let id = state?.screenId { screen.screenId = id }
            }
            guard let id = screen.screenId else {
                TVLog.write("enviar: \(screen.name) sem screenId depois de abrir a app")
                showToast(L("A TV não respondeu. Abre a app do YouTube na TV e tenta de novo.")); return
            }
            var token = tv.tokens[id]
            if token == nil { token = await LoungeAPI.loungeToken(screenId: id); tv.tokens[id] = token }
            guard let token else { showToast(L("O YouTube não deu acesso a esta TV. Tenta associar com o código.")); return }
            let start = v.map { $0.id == lightVideo?.id ? (player.time > 3 && !player.ended ? player.time : 0) : castStart(for: $0) } ?? 0

            if let old = tv.session { tv.session = nil; await old.disconnect() }
            let key = UUID()
            tv.key = key
            // antes de ligar: a TV diz logo o volume e o que está a tocar
            tv.state = TVState()
            tv.video = nil; tv.queue = []; tv.played = []; tv.held = nil
            tv.expected = v.map { ($0.id, Date().addingTimeInterval(20)) }
            let session = loungeSession(screen, token: token, key: key)
            guard await session.connect() else {
                await session.disconnect()
                guard tv.key == key else { return }
                endCast()
                showToast(L("%@ não aceitou a ligação. Confirma que a app do YouTube está aberta.", screen.name)); return
            }
            guard tv.key == key else { await session.disconnect(); return }   // desistiu-se ou mudou-se de conta entretanto
            tv.session = session
            screen = remember(screen)
            withAnimation(.smooth(duration: 0.3)) { castingTo = screen; showCastPanel = false }
            await session.listen()
            // no Mac fica a página desse vídeo; com outra página à vista, basta a barra em baixo
            if miniPlayer { closeMini() }
            else if let v, let open = lightVideo, open.id != v.id { openWithoutCasting(v) }
            playerCommand("pause")
            if let v {
                castPlay(v, at: start)
                TVLog.write("enviar: \(screen.name) a tocar \(v.id) desde \(Int(start)) s")
            }
            showToast(v == nil ? L("A comandar %@", screen.name) : L("A ver em %@", screen.name))
            castWatchdog(key: key)
            askWhatIsPlaying(session, key: key)
        }
    }

    /// Nem todas as TVs dizem logo o que estão a tocar quando o comando se liga: sem isso não havia vídeo para comandar
    private func askWhatIsPlaying(_ s: LoungeSession, key: UUID) {
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard tv.key == key else { return }
            if tv.video == nil, tv.expected == nil { await s.send("getNowPlaying") }
            await s.send("getSubtitlesTrack")
        }
    }

    /// Sem notícias da TV ao fim de 12 s: deve estar desligada (o YouTube aceita os comandos na mesma)
    private func castWatchdog(key: UUID) {
        Task {
            try? await Task.sleep(for: .seconds(12))
            guard tv.key == key, castingTo != nil, tv.state.status == .waiting else { return }
            withAnimation(.smooth(duration: 0.2)) { tv.silent = true }
        }
    }

    // MARK: O que a TV diz

    func castReceived(_ messages: [LoungeMessage], key: UUID) {
        guard key == tv.key else { return }
        // a TV nunca confirmou o vídeo: passado o prazo, volta-se a acreditar no que ela diz (os comandos ficavam presos)
        if let e = tv.expected, Date() >= e.until { tv.expected = nil }
        checkSleepTimer()   // sem vídeo aberto no Mac, são os avisos da TV que marcam o tempo
        for m in messages {
            if m.name == "nowPlaying", let id = m.info["videoId"] as? String, !id.isEmpty {
                if let e = tv.expected, id != e.id { continue }   // ainda é o vídeo anterior
                tv.expected = nil
                if id != tv.video?.id { castFollow(id) }
            } else if m.name == "onStateChange", tv.expected != nil {
                continue   // também do anterior: o "acabou" dele saltava o vídeo novo
            }
            if m.name == "onVolumeChanged", Date() < tv.volumeHeldUntil { continue }
            tv.state.apply(m)
            keepAskedStatus()
            logTV(m)
        }
        if tv.state.status != .waiting { tv.silent = false }
        if tv.state.closed {
            let name = castingTo?.name ?? "TV"
            endCast()
            showToast(L("O YouTube fechou-se em %@", name)); return
        }
        guard tv.expected == nil, let v = tv.video, tv.state.videoId == v.id else { return }
        if tv.state.status != .ad, tv.state.duration > 0, tv.state.position > 0 {
            ResumeStore.save(id: v.id, time: tv.state.position, duration: tv.state.duration)   // continua no Mac onde a TV ficou
        }
        if tv.state.status == .stopped, tv.state.duration > 0, tv.state.position >= tv.state.duration - 3 { castEnded(v) }
    }

    /// Mantém o que se acabou de pedir até a TV confirmar. Se ao fim do prazo ela continuar a dizer o contrário, tem razão ela.
    private func keepAskedStatus() {
        guard let h = tv.held, [.playing, .paused].contains(tv.state.status) else { return }
        if tv.state.status == h.status || Date() >= h.until { tv.held = nil; return }
        tv.held?.denied = tv.state.status
        tv.state.set(h.status)
    }

    /// No registo fica o que a TV respondeu (estado e tempo, nunca o vídeo)
    private func logTV(_ m: LoungeMessage) {
        guard ["nowPlaying", "onStateChange", "onHasPreviousNextChanged", "loungeScreenDisconnected",
               "onPlaybackSpeedChanged", "onSubtitlesTrackChanged"].contains(m.name) else { return }
        TVLog.write("TV: \(m.name) \(tv.state.status) \(Int(tv.state.position))/\(Int(tv.state.duration)) s · vídeo \(tv.video == nil ? "não" : "sim") · seguinte \(tv.state.hasNext) · anterior \(tv.state.hasPrevious) · \(tv.state.rate)× · legendas \(tv.state.caption?.code ?? "não")")
    }

    /// A TV passou a outro vídeo (acabou o anterior, ou alguém escolheu outro no comando): o Mac acompanha
    private func castFollow(_ id: String) {
        guard Browser.isVideoId(id) else { return }
        // passou sozinha ao seguinte da lista que lhe demos, mas entretanto juntou-se outro à fila: esse vai primeiro
        if let mine = userQueue.first, mine.id != id, tv.queue.contains(where: { $0.id == id }) {
            lightVideo != nil ? open(mine, keepPlace: true) : castPlay(mine, at: 0)
            return
        }
        userQueue.removeAll { $0.id == id }
        rememberPlayed(next: id)
        tv.state.canSkipAd = false
        tv.video = tv.queue.first { $0.id == id } ?? lightVideo.flatMap { $0.id == id ? $0 : nil }
            ?? lightVideo.flatMap { l in upNext(excluding: l.id).first { $0.id == id } }
        if let v = tv.video {
            if lightVideo != nil, lightVideo?.id != id { openWithoutCasting(v) }
        } else if lightVideo != nil {
            tv.following = true; openWatch(id: id, playlistId: nil); tv.following = false
            tv.video = lightVideo
        } else {
            tv.video = Video(id: id, playlistId: nil, title: "", channel: "", meta: "", badge: nil, thumbnail: nil, avatar: nil, progress: nil)
            Task {
                guard let v = await Browser.basicInfo(id: id, playlistId: nil), tv.video?.id == id else { return }
                tv.video = v
            }
        }
    }

    private func rememberPlayed(next id: String) {
        guard lightVideo == nil, let old = tv.video, old.id != id else { return }
        tv.played = tv.played.suffix(49) + [old]
    }

    private func openWithoutCasting(_ v: Video) {
        tv.following = true
        open(v, keepPlace: true)
        tv.following = false
    }

    /// O vídeo acabou na TV. Com lista (Mix, fila) a TV passa sozinha; senão é o Mac que manda o seguinte.
    private func castEnded(_ v: Video) {
        guard tv.endedId != v.id else { return }
        tv.endedId = v.id
        if sleepStopsAtEnd() { Task { await tv.session?.send("pause") }; return }
        let rest = tv.queue.drop { $0.id != v.id }.dropFirst()
        if rest.isEmpty || !userQueue.isEmpty, continuesAutomatically { castNext(asked: false) }
    }

    /// A ligação a uma TV. `key` diz de que tentativa é: as respostas de uma já abandonada não contam.
    private func loungeSession(_ screen: CastScreen, token: String, key: UUID) -> LoungeSession {
        LoungeSession(screen: screen, token: token,
                      onMessages: { [weak self] m in await self?.castReceived(m, key: key) },
                      onLost: { [weak self] in await self?.castLost(key: key) })
    }

    private func castLost(key: UUID) {
        guard key == tv.key, castingTo != nil else { return }
        let name = castingTo?.name ?? "TV"
        endCast()
        showToast(L("Perdeu-se a ligação a %@", name))
    }

    // MARK: Comandos

    var castTime: Double { tv.state.time() }

    /// Onde começar na TV: onde se ficou neste Mac, ou o progresso que o YouTube mostra no cartão
    private func castStart(for v: Video) -> Double {
        guard v.playlistId == nil, !queue.contains(where: { $0.id == v.id }) else { return 0 }
        if let t = ResumeStore.position(v.id, channel: v.channel) { return t }
        guard let f = v.progress, let d = v.seconds.map(Double.init),
              ResumeStore.worthResuming(at: f * d, duration: d, channel: v.channel) else { return 0 }
        return f * d
    }

    /// Manda este vídeo para a TV, com o que de certeza vem a seguir (a tua fila e o resto do Mix)
    func castPlay(_ v: Video, at start: Double) {
        guard let s = tv.session else { return }
        userQueue.removeAll { $0.id == v.id }
        rememberPlayed(next: v.id)
        tv.held = nil
        let rest = queue.firstIndex { $0.id == v.id }.map { Array(queue[($0 + 1)...]) } ?? []
        var seen = Set([v.id])
        tv.queue = [v] + (userQueue + rest).filter { $0.playlistId == nil && seen.insert($0.id).inserted }.prefix(49)
        tv.video = v
        tv.endedId = nil
        tv.expected = (v.id, Date().addingTimeInterval(8))
        let waiting = tv.state.status == .waiting
        tv.state.videoId = v.id
        tv.state.duration = v.seconds.map(Double.init) ?? 0
        tv.state.canSkipAd = false
        tv.state.set(waiting ? .waiting : .buffering, position: start)
        let ids = tv.queue.map(\.id)
        Task {
            guard await !s.play(ids, at: start), tv.session === s else { return }
            showToast(L("Ligado a %@, mas o vídeo não foi aceite", s.screen.name))
        }
    }

    /// Outro vídeo (Seguinte, fila, clicar num cartão) enquanto se vê na TV: vai para a TV
    func castCurrentVideo() {
        guard !tv.following, let v = lightVideo else { return }
        castPlay(v, at: castStart(for: v))
    }

    func castTogglePlay() {
        guard let s = tv.session else { return }
        let pause = !tv.state.paused
        let status: TVState.Status = pause ? .paused : .playing, until = Date().addingTimeInterval(2)
        tv.state.set(status)
        tv.held = (status, until, nil)
        Task {
            await s.send(pause ? "pause" : "play")
            try? await Task.sleep(for: .seconds(max(0, until.timeIntervalSinceNow)))
            guard let h = tv.held, h.until == until else { return }
            tv.held = nil
            if let real = h.denied { tv.state.set(real) }
        }
    }

    func castSeek(to t: Double) {
        guard let s = tv.session, t.isFinite, abs(t) < 1e9 else { return }
        let end = tv.state.duration > 0 ? tv.state.duration - 1 : t
        let t = max(0, min(t, end))
        tv.state.set(position: t)
        Task { await s.send("seekTo", ["newTime": String(Int(t))]) }
    }

    func castSeek(by d: Double) { castSeek(to: castTime + d) }

    /// `asked`: alguém carregou em Seguinte. Sem lista nossa, passa-se ao seguinte da própria TV; se ela também não
    /// tem nenhum, a um vídeo relacionado (no fim de um vídeo não: ela já avança sozinha e saltava dois).
    func castNext(asked: Bool = true) {
        if let cur = lightVideo, let n = upNext(excluding: cur.id).first {
            open(n, keepPlace: true)
        } else if let n = userQueue.first ?? tv.queue.drop(while: { $0.id != tv.video?.id }).dropFirst().first {
            castPlay(n, at: 0)
        } else if asked, tv.state.hasNext {
            Task { await tv.session?.send("next") }
        } else if asked, let cur = tv.video, let key = tv.key {
            Task {
                let related = (try? await CommentsAPI.watchPage(videoId: cur.id))?.info.related ?? []
                guard tv.key == key, tv.video?.id == cur.id else { return }
                guard let n = ChannelBlocklist.shared.filter(related).first(where: { $0.playlistId == nil && $0.id != cur.id }) else {
                    showToast(L("Não há vídeo a seguir")); return
                }
                lightVideo != nil ? open(n, keepPlace: true) : castPlay(n, at: 0)
            }
        }
    }

    /// Anterior: depois dos 5 s recomeça; antes disso, volta ao anterior (do Mac, da lista da TV ou do que lá passou).
    /// Conta o tempo da TV: o leitor do Mac está parado noutro sítio.
    func castPrevious() {
        if castTime > 5 { castSeek(to: 0) }
        else if lightVideo != nil, hasPrevious { openPrevious() }
        else if tv.state.hasPrevious { Task { await tv.session?.send("previous") } }
        else if lightVideo == nil, let v = tv.played.popLast() {
            castPlay(v, at: 0)
            _ = tv.played.popLast()   // o vídeo de onde se voltou não é um "anterior"
        } else { castSeek(to: 0) }
    }

    var castHasNext: Bool { tv.video != nil }

    /// Volume da TV (0…100). Ao arrastar, juntam-se os valores (e a sessão só manda o último que estiver à espera).
    func castSetVolume(_ v: Int) {
        guard tv.session != nil else { return }
        let v = min(100, max(0, v))
        tv.state.volume = v
        tv.volumeHeldUntil = Date().addingTimeInterval(1.5)   // as confirmações atrasadas faziam a barra saltar
        guard tv.volumeTask == nil else { return }
        tv.volumeTask = Task {
            try? await Task.sleep(for: .milliseconds(40))
            tv.volumeTask = nil
            guard let s = tv.session, let now = tv.state.volume else { return }
            await s.send("setVolume", ["volume": String(now)])
        }
    }

    func castToggleMute() {
        guard let v = tv.state.volume else { return }
        if v > 0 { tv.volumeBeforeMute = v; castSetVolume(0) } else { castSetVolume(tv.volumeBeforeMute ?? 20) }
    }

    func castSkipAd() {
        tv.state.canSkipAd = false
        Task { await tv.session?.send("skipAd") }
    }

    /// Da barra "a ver na TV" para a página do vídeo, sem o recomeçar na TV
    func showCastVideo() {
        guard let v = tv.video else { return }
        tv.following = true
        open(v)
        tv.following = false
    }

    // MARK: Parar

    /// Pára na TV e continua no Mac, no mesmo sítio
    func stopCasting(continueHere: Bool = true) {
        let t = castTime, s = tv.session, sameVideo = tv.video?.id == lightVideo?.id
        tv.session = nil   // antes de endCast: ainda se quer mandar a pausa
        endCast()
        Task { await s?.send("pause"); await s?.disconnect() }
        if continueHere, sameVideo, lightVideo != nil { pendingResume = nil; seek(to: t); playerCommand("play") }
    }

    /// Larga a TV sem parar o que lá está
    func leaveTV() { endCast() }

    /// Esquece a sessão (fechada na TV, perdida ou trocada de conta)
    func endCast() {
        let s = tv.session, t = castTime, sameVideo = tv.video != nil && tv.video?.id == lightVideo?.id
        tv.session = nil
        tv.key = nil
        tv.volumeTask?.cancel(); tv.volumeTask = nil
        withAnimation(.smooth(duration: 0.3)) { castingTo = nil; tv.video = nil; tv.silent = false }
        tv.queue = []; tv.expected = nil; tv.endedId = nil; tv.played = []; tv.held = nil
        tv.state = TVState()
        if sameVideo, t > 0 { pendingResume = nil; seek(to: t) }   // fica em pausa no sítio certo
        if let s { Task { await s.disconnect() } }
    }
}
