import AppKit
import SwiftUI
import WebKit

// MARK: - Leitor leve e preferências da página

extension Browser {
    /// Leitor leve: só o vídeo (embed do YouTube num iframe), sem o site completo.
    func loadLightPlayer(_ videoId: String, playlistId: String? = nil) {
        // os identificadores entram no HTML: só letras, números, - e _ (um link com aspas ou <script> fica de fora)
        guard Browser.isVideoId(videoId) else { return }
        let playlistId = playlistId.flatMap { Browser.isPlaylistId($0) ? $0 : nil }
        playerFrame = nil   // o frame do vídeo anterior deixa de existir
        var src = "https://www.youtube.com/embed/\(videoId)?autoplay=1&rel=0&playsinline=1&modestbranding=1&controls=0&disablekb=1&fs=0&iv_load_policy=3&enablejsapi=1&origin=\(Self.lightOrigin)"
        if let playlistId { src += "&list=\(playlistId)" }
        // a meio: começa logo no ponto certo (antes começava do zero e saltava)
        startedAtResume = false
        if let r = pendingResume, r.isFinite, r >= 1, r < 1e6 { src += "&start=\(Int(r))"; startedAtResume = true }
        player.started = false
        player.waitForStart()
        // a qualidade vai no nome do iframe: pedida só depois de começar, o YouTube recarregava o vídeo do zero
        // (e o aspeto das legendas, para não mudarem de tamanho a meio)
        captionStyleSent = CaptionStyle.code
        playerSerial += 1
        startedHidden = pictureHidden
        let options = "tl;q=\(startQuality ?? "");c=\(captionStyleSent);a=\(Self.isOn(Pref.originalAudio) ? 1 : 0);f=\(fillScreen ? 1 : 0);n=\(playerSerial)"
        let html = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}
        iframe{position:fixed;inset:0;width:100%;height:100%;border:0}</style></head>
        <body><iframe name="\(options)" src="\(src)" allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
        allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
        """
        webView.loadHTMLString(html, baseURL: URL(string: Self.lightOrigin + "/watch/" + videoId))
    }

    static let qualityOrder = ["tiny", "small", "medium", "large", "hd720", "hd1080", "hd1440", "hd2160", "highres"]

    /// A qualidade com que o vídeo deve começar (nil = automática)
    var startQuality: String? {
        if pictureHidden { return "tiny" }   // só áudio ou modo música: a imagem mais leve possível
        let pref = UserDefaults.standard.string(forKey: Pref.preferredQuality) ?? "auto"
        // Baixo consumo: no máximo 720p (menos descodificação e menos rede)
        if ProcessInfo.processInfo.isLowPowerModeEnabled, !["tiny", "small", "medium", "large", "hd720"].contains(pref) { return "hd720" }
        return Self.qualityOrder.contains(pref) ? pref : nil   // (vai para o HTML: só valores conhecidos)
    }

    func applyPrefs() {
        if lightVideo != nil, captionStyleSent != CaptionStyle.code {
            captionStyleSent = CaptionStyle.code
            playerCommand("capstyle", nil, captionStyleSent)
        }
        let d = UserDefaults.standard
        let js = """
          (() => { const c = document.documentElement.classList;
            c.toggle('tl-hide-shorts', \(d.bool(forKey: Pref.hideShorts)));
            c.toggle('tl-hide-comments', \(d.bool(forKey: Pref.hideComments)));
            c.toggle('tl-hide-related', \(d.bool(forKey: Pref.hideRelated))); })()
        """
        webView.evaluateJavaScript(js)
    }
}

// MARK: - Delegates

extension Browser: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, action.targetFrame?.isMainFrame ?? true,
           ["http", "https"].contains(url.scheme ?? ""), !TrustedSites.isInternal(url) {
            Self.openExternally(url)
            decisionHandler(.cancel)
            return
        }
        // Vídeos abrem no leitor leve (a não ser que se tenha pedido a página completa)
        if let url = action.request.url, action.targetFrame?.isMainFrame ?? true,
           url.host()?.hasSuffix("youtube.com") == true, url.path() == "/watch",
           let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value {
            if allowFullWatchOnce || !lightEnabled {
                allowFullWatchOnce = false
            } else {
                decisionHandler(.cancel)
                let list = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "list" })?.value
                openWatch(id: id, playlistId: list)
                return
            }
        }
        // Canais abrem na página nativa (a não ser que se tenha pedido o site completo)
        if let url = action.request.url, action.targetFrame?.isMainFrame ?? true,
           url.host()?.hasSuffix("youtube.com") == true, NativePage.isChannelPath(url.path()) {
            if allowFullWatchOnce {
                allowFullWatchOnce = false
            } else if let p = NativePage.forPath(url.path()) {
                decisionHandler(.cancel)
                show(p)
                return
            }
        }
        // Playlists também
        if let url = action.request.url, action.targetFrame?.isMainFrame ?? true,
           url.host()?.hasSuffix("youtube.com") == true, url.path() == "/playlist",
           let p = NativePage.forPath("/playlist?" + (url.query() ?? "")) {
            if allowFullWatchOnce {
                allowFullWatchOnce = false
            } else {
                decisionHandler(.cancel)
                show(p)
                return
            }
        }
        // O Início do YouTube passa a ser o Início nativo (ex.: depois de iniciar sessão)
        if let url = action.request.url, action.targetFrame?.isMainFrame ?? true,
           url.host()?.hasSuffix("youtube.com") == true, url.path() == "/" || url.path().isEmpty,
           url.query() == nil {
            decisionHandler(.cancel)
            showHome(forceRefresh: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.refreshActiveAccountInfo() }
            return
        }
        // Troca de identidade ao entrar/sair das páginas de login da Google
        if let url = action.request.url, action.targetFrame?.isMainFrame ?? true {
            let wanted = TrustedSites.isGoogleLogin(url) ? Self.firefoxUA : Self.safariUA
            if webView.customUserAgent != wanted {
                webView.customUserAgent = wanted
                decisionHandler(.cancel)
                webView.load(action.request)
                return
            }
        }
        decisionHandler(.allow)
    }

    /// Se o processo da página terminar (por nós no Início, ou por falha), recupera sozinho.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if let v = lightVideo, lightEnabled {
            pendingResume = player.time > 5 ? player.time : nil   // continua onde ia
            loadLightPlayer(v.id)
        } else if !nativeVisible {
            webView.reload()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyPrefs()
        TestMode.log("PAGINA \(webView.url.map { ($0.host() ?? "") + $0.path() } ?? "-")")   // sem os parâmetros
    }

    // Links com target=_blank
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if TrustedSites.isWeb(url), TrustedSites.isInternal(url) { webView.load(URLRequest(url: url)) } else { Self.openExternally(url) }
        }
        return nil
    }
}

extension Browser: WKScriptMessageHandler {
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        // a ponte corre num mundo isolado, mas também em iframes: ignora tudo o que não venha do YouTube ou do leitor leve
        guard Self.isTrustedOrigin(message.frameInfo.securityOrigin.host) else { return }
        if let body = message.body as? [String: Any], let st = body["player"] as? [String: Any] {
            // o leitor do vídeo anterior: o tempo dele aparecia no novo e podia fazê-lo saltar
            if let n = st["n"] as? Int, n > 0, n != playerSerial { return }
            playerFrame = message.frameInfo
            if TestMode.flag("PLAYER") {
                TestMode.log("ST @\(Date().timeIntervalSince1970) t=\(st["t"] ?? "") paused=\(st["paused"] ?? "") waiting=\(st["waiting"] ?? "")")
            }
            player.apply(st)
            trackTimeOffline()
            if let v = lightVideo, !isCastingYouTube {   // histórico do YouTube (o embed não leva a sessão)
                WatchHistory.shared.observe(videoId: v.id, time: player.time, duration: player.duration,
                                            paused: player.paused || player.waiting, store: webView.configuration.websiteDataStore)
            }
            if let v = lightVideo, !isCastingYouTube {
                countTime(v, playing: !player.paused && !player.waiting && !player.ended)
            }
            if isCastingYouTube, !player.paused { playerCommand("pause") }   // a ver na TV: o Mac fica calado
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
            repeatSectionIfNeeded()
            skipSegmentIfNeeded()
            checkSleepTimer()
            applyChannelRateIfNeeded()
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
            return
        }
        if let body = message.body as? [String: Any], body["next"] != nil {
            playNext()
            return
        }
        if let body = message.body as? [String: Any], body["prev"] != nil {
            playPrevious()
            return
        }
        if let body = message.body as? [String: Any], let q = body["quality"] as? String {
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
            return
        }
        if let body = message.body as? [String: Any], let z = body["fill"] as? Double {
            TestMode.log("ENCHER zoom=\(z)")
            if fillScreen, fillAsked, z <= 1.01 { showToast(L("Este vídeo não tem faixas para cortar")) }
            fillAsked = false
            return
        }
        if let body = message.body as? [String: Any], let a = body["audio"] as? String { player.applyAudio(a); return }
        if let body = message.body as? [String: Any], let c = body["captions"] as? String {
            let first = !captionsApplied
            player.applyCaptions(c)
            if first, !player.captionTracks.isEmpty || !player.caption.isEmpty {
                captionsApplied = true
                if UserDefaults.standard.string(forKey: Pref.captionsDefault) == "off", !player.caption.isEmpty { setCaptions("") }
            }
            return
        }
        if let body = message.body as? [String: Any], let href = body["channel"] as? String,
           let path = URLComponents(string: href)?.path, let p = NativePage.forPath(path) {
            show(p)
            return
        }
        if let body = message.body as? [String: Any], let href = body["watch"] as? String,
           let c = URLComponents(string: href), let id = c.queryItems?.first(where: { $0.name == "v" })?.value {
            openWatch(id: id, playlistId: c.queryItems?.first(where: { $0.name == "list" })?.value)
            return
        }
        if let body = message.body as? [String: Any], let d = body["debug"] as? String {
            TestMode.log("DBG \(d)"); return
        }
        if let body = message.body as? [String: Any], let n = body["removed"] as? Int {
            adsRemoved += n
        }
    }
}

/// Evita o ciclo de retenção WKUserContentController -> handler
final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ t: any WKScriptMessageHandler) { target = t }
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(ucc, didReceive: message)
    }
}
