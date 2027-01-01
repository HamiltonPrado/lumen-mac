import Foundation
import SwiftUI
import WebKit

/// O que o leitor e as páginas do YouTube contam à app: estado do vídeo, qualidades, legendas, cliques.
extension Browser: WKScriptMessageHandler {
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        // a ponte corre num mundo isolado, mas também em iframes: ignora tudo o que não venha do YouTube ou do leitor leve
        guard Self.isTrustedOrigin(message.frameInfo.securityOrigin.host), let body = message.body as? [String: Any] else { return }
        if let state = body["player"] as? [String: Any] {
            playerChanged(state, frame: message.frameInfo)
        } else if body["next"] != nil {
            playNext()
        } else if body["prev"] != nil {
            playPrevious()
        } else if let q = body["quality"] as? String {
            qualityChanged(q)
        } else if let z = body["fill"] as? Double {
            TestMode.log("ENCHER zoom=\(z)")
            if fillScreen, fillAsked, z <= 1.01 { showToast(L("Este vídeo não tem faixas para cortar")) }
            fillAsked = false
        } else if let a = body["audio"] as? String {
            player.applyAudio(a)
        } else if let c = body["captions"] as? String {
            captionsChanged(c)
        } else if let href = body["channel"] as? String,
                  let path = URLComponents(string: href)?.path, let p = NativePage.forPath(path) {
            show(p)
        } else if let href = body["watch"] as? String,
                  let c = URLComponents(string: href), let id = c.queryItems?.first(where: { $0.name == "v" })?.value {
            openWatch(id: id, playlistId: c.queryItems?.first(where: { $0.name == "list" })?.value)
        } else if let d = body["debug"] as? String {
            TestMode.log("DBG \(d)")
        } else if let n = body["removed"] as? Int {
            adsRemoved += n
        }
    }

    /// Estado do leitor (várias vezes por segundo). A ordem conta: o direto antes de retomar, o fim em último.
    private func playerChanged(_ st: [String: Any], frame: WKFrameInfo) {
        // o leitor do vídeo anterior: o tempo dele aparecia no novo e podia fazê-lo saltar
        if let n = st["n"] as? Int, n > 0, n != playerSerial { return }
        playerFrame = frame
        if TestMode.flag("PLAYER") {
            TestMode.log("ST @\(Date().timeIntervalSince1970) t=\(st["t"] ?? "") paused=\(st["paused"] ?? "") waiting=\(st["waiting"] ?? "")")
        }
        player.apply(st)
        trackTimeOffline()
        trackWatching()
        if isCastingYouTube, !player.paused { playerCommand("pause") }   // a ver na TV: o Mac fica calado
        followLive()
        repeatSectionIfNeeded()
        skipSegmentIfNeeded()
        checkSleepTimer()
        applyChannelRateIfNeeded()
        resumeOrSave()
        handleEnd()
    }

    /// Histórico do YouTube e tempo visto (a ver na TV, quem conta é a TV)
    private func trackWatching() {
        if let v = lightVideo, !isCastingYouTube {   // histórico do YouTube (o embed não leva a sessão)
            WatchHistory.shared.observe(videoId: v.id, time: player.time, duration: player.duration,
                                        paused: player.paused || player.waiting, store: webView.configuration.websiteDataStore)
        }
        if let v = lightVideo, !isCastingYouTube {
            countTime(v, playing: !player.paused && !player.waiting && !player.ended)
        }
    }

    /// Diretos: sem posição guardada, e sempre no momento atual ao abrir
    private func followLive() {
        if player.live, let id = lightVideo?.id, liveVideoId != id { liveVideoId = id }
        if player.live, let id = lightVideo?.id, pendingResume != nil || ResumeStore.has(id) {
            // antes de se saber que era um direto, guardava-se uma posição, e da vez seguinte abria horas atrás
            ResumeStore.forget(id)
            pendingResume = nil
        }
        // abriu numa posição antiga: vai para o direto, e repete até lá chegar (logo ao abrir, o leitor ignora o pedido)
        if player.live, startedAtResume, player.liveWindow > 0, Date() >= player.liveHeldUntil {
            if player.atLive { startedAtResume = false } else { goLive() }
        }
    }

    /// Ao abrir, volta ao ponto onde se ficou; depois vai guardando a posição
    private func resumeOrSave() {
        if let v = lightVideo, !player.live, liveVideoId != v.id, player.duration > 0, !isCastingYouTube {
            if pendingResume == nil, let f = pendingResumeFraction {   // progresso do YouTube → segundos
                pendingResumeFraction = nil
                let t = f * player.duration
                if ResumeStore.worthResuming(at: t, duration: player.duration, channel: v.channel) { pendingResume = t }
            }
            // retomar onde se ficou: o leitor já abre nesse ponto; o salto é só para quando não abriu
            let there = pendingResume.map { abs(player.time - $0) < 5 } ?? false
            if let r = pendingResume, startedAtResume, !there, player.time < 0.5 {
                _ = r   // ainda a caminho do ponto: espera
            } else if let r = pendingResume {
                pendingResume = nil
                if !there { seek(to: r) }
                TestMode.log("RETOMA em \(Int(r)) t=\(player.time) \(there ? "já lá estava" : "saltou")")
                withAnimation(.smooth(duration: 0.25)) { resumedFrom = r }
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(7))
                    withAnimation(.smooth(duration: 0.25)) { self?.resumedFrom = nil }
                }
            } else if abs(player.time - lastSavedTime) >= 5 || player.ended {
                lastSavedTime = player.time
                ResumeStore.save(id: v.id, time: player.ended ? player.duration : player.time, duration: player.duration)
                if player.ended { LastSession.clear() } else { LastSession.save(v, time: player.time, duration: player.duration, list: savedList(around: v.id)) }
            }
        }
    }

    /// Fim do vídeo: repete, passa ao Short seguinte ou mostra o que vem a seguir
    private func handleEnd() {
        if !player.ended, endedHandled {   // voltou atrás depois do fim: o próximo fim conta outra vez
            endedHandled = false
            endedWaitingForNext = false
            if upcoming != nil { cancelUpcoming() }   // senão, passado 5 s, saltava para o seguinte a meio
        }
        if player.ended, !isCastingYouTube, !endedHandled, lightVideo != nil, player.loopEnd == nil {   // com um troço a repetir, o fim não conta
            endedHandled = true
            if player.loop || shortsMode && TestMode.defaults.bool(forKey: Pref.shortsLoop) {
                skippedSegments = []   // cada volta salta os patrocínios outra vez
                seek(to: 0); playerCommand("play"); endedHandled = false
            }
            else if shortsMode { nextShort() }   // Shorts: passa logo ao seguinte
            else { handleEndedWithNext() }
        }
    }

    /// Lista de qualidades: da primeira vez, pede a preferida
    private func qualityChanged(_ q: String) {
        let first = player.qualities.isEmpty
        player.applyQuality(q)
        // já devia ter começado na qualidade certa: só se pede outra vez se não for a que está
        if first, startedHidden, !pictureHidden, !player.qualities.isEmpty {
            restorePicture()   // destapou-se antes de haver lista de qualidades
        } else if first, let want = startQuality, !player.qualities.isEmpty {
            let order = Self.qualityOrder, cap = order.firstIndex(of: want) ?? order.count
            // a melhor disponível que não passe da preferida
            let pick = player.qualities.first { (order.firstIndex(of: $0) ?? 0) <= cap } ?? (pictureHidden ? lowestQuality : nil)
            TestMode.log("QUALIDADE pedida=\(want) escolhida=\(pick ?? "-") atual=\(player.quality)")
            if let pick, pick != player.quality { setQuality(pick) }
        }
    }

    /// Legendas: da primeira vez, desliga-as se for essa a escolha
    private func captionsChanged(_ c: String) {
        let first = !captionsApplied
        player.applyCaptions(c)
        if first, !player.captionTracks.isEmpty || !player.caption.isEmpty {
            captionsApplied = true
            if TestMode.defaults.string(forKey: Pref.captionsDefault) == "off", !player.caption.isEmpty { setCaptions("") }
        }
    }
}
