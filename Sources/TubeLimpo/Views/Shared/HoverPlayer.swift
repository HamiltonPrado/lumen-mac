import AppKit
import SwiftUI
import WebKit

/// O vídeo a dar, sem som, dentro do cartão onde o rato está parado. Uma só página web para a app toda:
/// nasce no primeiro uso e vai-se embora meio minuto depois do último (gasta memória).
/// Sessão à parte e vazia: o que se espreita não entra no histórico do YouTube nem no do Lumen.
@MainActor
final class HoverPlayer: NSObject, WKScriptMessageHandler {
    static let shared = HoverPlayer()

    private(set) var webView: WKWebView?
    private weak var owner: HoverFramesModel?
    private var serial = 0
    private var release: Task<Void, Never>?
    var rules: WKContentRuleList?

    func play(_ id: String, for model: HoverFramesModel) {
        guard Browser.isVideoId(id) else { return }
        release?.cancel(); release = nil
        owner = model
        serial += 1
        let web = webView ?? make()
        webView = web
        let src = "https://www.youtube.com/embed/\(id)?autoplay=1&mute=1&rel=0&playsinline=1&controls=0&disablekb=1&fs=0&iv_load_policy=3&enablejsapi=1&origin=\(Browser.lightOrigin)"
        web.loadHTMLString("""
        <!doctype html><html><head><meta charset="utf-8"><meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{position:fixed;inset:0;width:100%;height:100%;border:0}</style></head>
        <body><iframe name="tl;q=large;c=;n=\(serial)" src="\(src)" allow="autoplay; encrypted-media" referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
        """, baseURL: URL(string: Browser.lightOrigin + "/preview"))
    }

    func stop(_ model: HoverFramesModel) {
        guard owner === model else { return }   // outro cartão já tomou conta do leitor
        owner = nil
        serial += 1
        webView?.loadHTMLString("", baseURL: nil)
        release = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.webView?.removeFromSuperview()
            self?.webView = nil
        }
    }

    private func make() -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsAirPlayForMediaPlayback = false
        let ucc = cfg.userContentController
        // __tlPreview: não mexe no "A tocar" do sistema, que é do vídeo que se está mesmo a ver
        ucc.addUserScript(WKUserScript(source: "window.__tlPreview = true;" + (ProcessInfo.processInfo.isLowPowerModeEnabled ? "" : "window.__tlAllowVP9 = true;"),
                                       injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        ucc.addUserScript(WKUserScript(source: AdBlock.pageScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        ucc.addUserScript(WKUserScript(source: AdBlock.cleanupScript, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient))
        ucc.add(self, contentWorld: .defaultClient, name: "tubelimpo")
        if let rules { ucc.add(rules) }
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.customUserAgent = Browser.safariUA
        return web
    }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard Browser.isTrustedOrigin(message.frameInfo.securityOrigin.host),
              let st = (message.body as? [String: Any])?["player"] as? [String: Any], st["n"] as? Int == serial,
              st["paused"] as? Bool == false, st["waiting"] as? Bool == false, st["ad"] as? Bool == false,
              let t = st["t"] as? Double, t > 0 else { return }
        let d = st["d"] as? Double ?? 0
        owner?.videoPlaying(at: t, of: st["live"] as? Bool == true ? 0 : d)
    }
}

/// Mostra a página do HoverPlayer. Deixa passar os cliques e o rato: o cartão por baixo é que manda.
struct HoverPlayerSurface: NSViewRepresentable {
    final class Holder: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); subviews.forEach { $0.frame = bounds } }
    }

    func makeNSView(context: Context) -> Holder {
        let v = Holder()
        v.wantsLayer = true
        v.layer?.masksToBounds = true
        attach(v)
        return v
    }

    func updateNSView(_ v: Holder, context: Context) { attach(v) }

    private func attach(_ v: Holder) {
        guard let web = HoverPlayer.shared.webView, web.superview !== v else { return }
        web.frame = v.bounds
        v.addSubview(web)
    }
}
