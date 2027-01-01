import AppKit
import SwiftUI
import WebKit

/// Comandos do leitor leve (via postMessage para o iframe), seguinte/anterior e o cartão "A seguir".
extension Browser {
    func showToast(_ message: String) {
        // traduz aqui (os textos chegam em português; um já traduzido não tem chave e fica igual)
        let text = L(message)
        toastTask?.cancel()
        withAnimation(.smooth(duration: 0.2)) { toast = text }
        AccessibilityNotification.Announcement(text).post()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.2)) { self?.toast = nil }
        }
    }

    func setCaptions(_ code: String) { player.caption = code; playerCommand("captions", nil, code) }
    /// Outra língua (ou o original) só neste vídeo
    func setAudioTrack(_ id: String) { player.audioTrack = id; playerCommand("audio", nil, id) }
    func goLive() {
        player.holdLive(behind: 0)
        playerCommand("live")
        if player.paused { playerCommand("play") }
    }
    /// Direto: vai para `s` segundos atrás da emissão (só se o canal deixar recuar)
    func seekLive(behind s: Double) {
        guard player.canRewindLive else { return }
        let b = min(max(0, s), player.liveWindow - 5)   // o início da janela está sempre a fugir
        if b < 5 { goLive(); return }
        player.holdLive(behind: b)
        playerCommand("behind", b)
    }

    /// "Recomeçar" no aviso de retoma
    func restartFromBeginning() {
        if let v = lightVideo { ResumeStore.forget(v.id) }
        seek(to: 0)
        withAnimation(.smooth(duration: 0.2)) { resumedFrom = nil }
    }

    /// Link para o momento atual do vídeo
    func copyLinkAtTime() {
        guard let v = lightVideo else { return }
        let t = Int(isCastingYouTube ? castTime : player.time)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(v.watchURL.absoluteString + "&t=\(t)s", forType: .string)
        showToast(L("Link copiado em %@", PlayerState.clock(Double(t))))
    }

    func playerCommand(_ op: String, _ value: Double? = nil, _ text: String? = nil) {
        // o texto (código de legendas, qualidade) vem do YouTube: vai codificado em JSON, nunca colado no código
        var msg: [String: Any] = ["tl": "cmd", "op": op]
        if let value, value.isFinite { msg["v"] = value } else if let text { msg["v"] = text }
        guard let data = try? JSONSerialization.data(withJSONObject: msg), let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("document.querySelector('iframe')?.contentWindow.postMessage(\(json), '*')")
    }

    func togglePlay() {
        if isCastingYouTube { castTogglePlay(); return }
        if player.ended { seek(to: 0); playerCommand("play"); return }
        player.paused ? playerCommand("play") : playerCommand("pause")
        if offline { playWhenOnline = player.paused }   // o que se quer quando a rede voltar
        player.paused.toggle() // resposta imediata; o estado real chega a seguir
    }
    func seek(to t: Double) {
        guard t.isFinite, abs(t) < 1e9 else { return }
        guard !player.live else { return }   // nos diretos o tempo do vídeo não é o da emissão: ver seekLive
        let v = max(0, min(t, player.duration > 0 ? player.duration - 0.5 : t))
        player.time = v
        if player.paused, player.duration > 0 { player.started = true }   // em pausa: mostra a imagem do ponto escolhido
        if offline { timeWhenLost = v }
        playerCommand("seek", v)
    }
    func seek(by d: Double) {
        if isCastingYouTube { castSeek(by: d); return }
        if player.live { seekLive(behind: player.liveBehind - d); return }
        seek(to: player.time + d)
    }
    /// Um passo de volume (setas ↑ ↓), no Mac ou na TV
    func nudgeVolume(_ up: Bool) {
        if isCastingYouTube { if let v = tv.state.volume { castSetVolume(v + (up ? 5 : -5)) }; return }
        setVolume(player.volume + (up ? 0.1 : -0.1))
    }
    func setVolume(_ v: Double) {
        let v = (min(1, max(0, v)) * 100).rounded() / 100
        player.volumeHeldUntil = Date().addingTimeInterval(1.5)
        player.volume = v; player.muted = v == 0
        playerCommand("volume", v)
    }
    func toggleMute() {
        if isCastingYouTube { castToggleMute(); return }
        // ativar o som com a barra no zero ficava em silêncio: repõe metade
        if player.muted, player.volume == 0 { setVolume(0.5); return }
        player.volumeHeldUntil = Date().addingTimeInterval(1.5)
        player.muted ? playerCommand("unmute") : playerCommand("mute")
        player.muted.toggle()
    }
    func setRate(_ r: Double) { player.rate = r; playerCommand("rate", r); rememberRate(r) }
    /// Segurar o botão do rato no vídeo: 2× até largar (não fica guardado para o canal)
    func beginBoost() {
        guard player.canBoost, !isCastingYouTube, trayChoice == nil, unplayable == nil else { return }
        player.startBoost()
        playerCommand("rate", 2.0)
    }
    func endBoost() {
        if let r = player.stopBoost() { playerCommand("rate", r) }
    }
    func setQuality(_ q: String) { player.quality = q; playerCommand("quality", nil, q) }

    var fillAvailable: Bool { playerFullscreen && !shortsMode && !couchMode && !musicShown && !audioOnly && !isCastingYouTube }
    func setFill(_ on: Bool) {
        fillScreen = on; fillAsked = on
        playerCommand("fill", on ? 1 : 0)
    }

    func toggleFullscreen() {
        guard let w = webView.window else { return }
        w.toggleFullScreen(nil)
    }

    /// Próximo da lista "A seguir" quando o vídeo acaba
    func playNext() {
        if isCastingYouTube { castNext(); return }
        guard let cur = lightVideo, let next = upNext(excluding: cur.id).first else { return }
        open(next, keepPlace: true)
    }

    // MARK: - "A seguir em 5 s" (cartão no fim do vídeo)

    /// Fim do vídeo: no mini-leitor toca o seguinte; no ecrã do vídeo mostra o cartão "A seguir".
    /// Se ainda não há nada para sugerir (a página do vídeo não chegou), tenta de novo quando chegar.
    func handleEndedWithNext() {
        if sleepStopsAtEnd() { return }   // temporizador "no fim do vídeo"
        guard nextVideo != nil else { endedWaitingForNext = true; return }
        endedWaitingForNext = false
        if miniPlayer || musicShown {   // no modo música as músicas seguem-se sem pausa
            if continuesAutomatically { playNext() }
        } else {
            showUpcoming(countdown: continuesAutomatically)
        }
    }

    func showUpcoming(countdown automatic: Bool) {
        let counting = automatic && trayChoice == nil   // com a fila "A seguir" aberta, espera-se pela escolha
        guard let next = nextVideo else { return }
        withAnimation(.smooth(duration: 0.3)) { upcoming = next; countdown = counting ? 5 : nil }
        AccessibilityNotification.Announcement(counting ? L("A seguir em 5 segundos: %@", next.title) : L("A seguir: %@", next.title)).post()
        countdownTask?.cancel()
        guard counting else { return }
        countdownTask = Task { [weak self] in
            for left in stride(from: 4, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { self?.checkSleepTimer() }   // com o vídeo acabado, o leitor já não manda avisos
                guard let self, !Task.isCancelled, self.upcoming?.id == next.id else { return }
                if left == 0 { self.playUpcoming() } else { withAnimation(.linear(duration: 0.2)) { self.countdown = left } }
            }
        }
    }

    func playUpcoming() {
        guard let v = upcoming else { return }
        cancelUpcoming()
        open(v)
    }

    func cancelUpcoming() { withAnimation(.smooth(duration: 0.2)) { dropUpcoming() } }

    /// Tira o cartão e pára a contagem, sem animação
    func dropUpcoming() {
        countdownTask?.cancel(); countdownTask = nil
        endedWaitingForNext = false
        if upcoming != nil { upcoming = nil }
        if countdown != nil { countdown = nil }
    }

    /// O vídeo que "Seguinte" vai tocar (para mostrar no botão)
    var nextVideo: Video? { lightVideo.flatMap { upNext(excluding: $0.id).first } }

    /// Anterior: com mais de 5 s de vídeo recomeça; senão volta ao vídeo visto antes
    /// (ou, num Mix, à música anterior).
    func playPrevious() {
        if isCastingYouTube { castPrevious(); return }
        if player.time > 5 && !player.live || !hasPrevious { seek(to: 0); return }
        openPrevious()
    }

    func openPrevious() {
        if let prev = previousInMix ?? playedStack.popLast() {
            if previousInMix?.id == prev.id, playedStack.last?.id == prev.id { playedStack.removeLast() }
            goingBack = true
            open(prev, keepPlace: true)
        }
    }

    var hasPrevious: Bool { !playedStack.isEmpty || previousInMix != nil }

    var previousInMix: Video? {
        guard inMix, let i = queue.firstIndex(where: { $0.id == lightVideo?.id }), i > 0 else { return nil }
        return queue[i - 1]
    }

    /// "A seguir": a página de onde se veio primeiro, depois o que o Início já carregou (sem pedidos extra).
    /// Ordem: a tua fila primeiro; depois o resto do Mix; senão os relacionados do YouTube; senão o Início.
    func upNext(excluding id: String) -> [Video] {
        let mine = userQueue.filter { $0.id != id }
        return mine + upNextAfterQueue(excluding: id).filter { v in !mine.contains { $0.id == v.id } }
    }

    /// "A seguir" sem a fila desta pessoa
    func upNextAfterQueue(excluding id: String) -> [Video] {
        if !queue.isEmpty, let i = queue.firstIndex(where: { $0.id == id })
            ?? mixCursor.flatMap({ c in queue.firstIndex { $0.id == c } }) {
            return Array(queue[(i + 1)...])                       // resto do Mix, pela ordem
        }
        // o que o YouTube relaciona com este vídeo, sem os que acabaste de ver
        // (senão "Seguinte" voltava ao vídeo anterior e ficava a saltar entre os dois)
        let played = Set(playedStack.map(\.id))
        let allRelated = ChannelBlocklist.shared.filter(comments.info.videoId == id ? comments.info.related : [])
        let related = allRelated.filter { !played.contains($0.id) }
        if !related.isEmpty { return Array(related.prefix(20)) }
        if !allRelated.isEmpty { return Array(allRelated.prefix(20)) }
        // as deste vídeo ainda não chegaram: continua as do vídeo anterior (sem repetir)
        let carried = previousSuggestions.filter { $0.id != id && !played.contains($0.id) }
        if !carried.isEmpty { return Array(carried.prefix(20)) }
        let pool = ChannelBlocklist.shared.filter(home.hero + (home.shelves.first { $0.kind == .forYou }?.videos ?? []))
        var seen = Set<String>([id])
        return Array(pool.filter { $0.playlistId == nil && seen.insert($0.id).inserted }.prefix(20))
    }

    /// Num Mix: a música seguinte toca sempre (escolheste ouvir o Mix), mesmo sem reprodução automática.
    var inMix: Bool { !queue.isEmpty && queue.contains { $0.id == lightVideo?.id } }

    /// Tocar o seguinte sem perguntar: num Mix, com vídeos na tua fila, ou com reprodução automática.
    var continuesAutomatically: Bool {
        inMix || mixCursor != nil && !queue.isEmpty || !userQueue.isEmpty || TestMode.defaults.bool(forKey: Pref.autoplay)
    }

    // MARK: - Partilhar e janela

    /// Há um vídeo ou página do YouTube cujo link se pode copiar
    var canCopyLink: Bool { lightVideo != nil || webView.url?.host()?.hasSuffix("youtube.com") == true }

    func copyLink() {
        guard let u = lightVideo?.watchURL.absoluteString ?? webView.url?.absoluteString else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(u, forType: .string)
        showToast(L("Link copiado"))
    }

    func pictureInPicture() {
        // Corre o código no próprio frame do vídeo: o evaluateJavaScript conta como gesto do utilizador
        // (um postMessage não conta e o WebKit recusava o PiP em silêncio).
        let js = """
          (() => { const v = document.querySelector('video.html5-main-video') || document.querySelector('video');
            if (v && v.webkitSupportsPresentationMode && v.webkitSupportsPresentationMode('picture-in-picture'))
              v.webkitSetPresentationMode(v.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture'); })()
        """
        if lightVideo != nil, let frame = playerFrame {
            webView.evaluateJavaScript(js, in: frame, in: .page)
        } else {
            webView.evaluateJavaScript(js)
        }
    }

    func toggleFloating() {
        guard let w = webView.window else { return }
        w.level = w.level == .floating ? .normal : .floating
        isFloating = w.level == .floating
    }
}
