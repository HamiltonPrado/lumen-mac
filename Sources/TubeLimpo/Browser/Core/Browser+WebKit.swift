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
        let pref = TestMode.defaults.string(forKey: Pref.preferredQuality) ?? "auto"
        // Baixo consumo: no máximo 720p (menos descodificação e menos rede)
        if ProcessInfo.processInfo.isLowPowerModeEnabled, !["tiny", "small", "medium", "large", "hd720"].contains(pref) { return "hd720" }
        return Self.qualityOrder.contains(pref) ? pref : nil   // (vai para o HTML: só valores conhecidos)
    }

    func applyPrefs() {
        if lightVideo != nil, captionStyleSent != CaptionStyle.code {
            captionStyleSent = CaptionStyle.code
            playerCommand("capstyle", nil, captionStyleSent)
        }
        let d = TestMode.defaults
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

/// Evita o ciclo de retenção WKUserContentController -> handler
final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ t: any WKScriptMessageHandler) { target = t }
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(ucc, didReceive: message)
    }
}
