import SwiftUI
import WebKit

/// Chat de um direto: a página de chat do próprio YouTube numa WebView pequena e à parte
/// (com a mesma sessão, para se poder escrever). Só existe enquanto o direto está no ecrã.
struct LiveChatColumn: View {
    @EnvironmentObject var browser: Browser
    let videoId: String
    /// Largura (coluna lateral) ou nil para ocupar a largura do leitor (janelas estreitas)
    var width: CGFloat? = LightLayout.sideWidth
    var height: CGFloat? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Chat em direto", systemImage: "bubble.left.and.bubble.right")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { browser.setLiveChatVisible(false) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Esconder o chat (mostra «A seguir»)")
                    .accessibilityLabel("Esconder o chat")
            }
            .padding(.horizontal, 8)
            LiveChatWebView(videoId: videoId, dark: scheme == .dark,
                            store: browser.webView.configuration.websiteDataStore)
                .id(videoId + (scheme == .dark ? "-d" : "-l"))
                .clipShape(.rect(cornerRadius: 12))
                .frame(height: height)
                .padding(.bottom, height == nil ? 24 : 0)
        }
        .frame(width: width)
    }
}

private struct LiveChatWebView: NSViewRepresentable {
    let videoId: String
    let dark: Bool
    let store: WKWebsiteDataStore

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        // sem a barra de título do popout (o título já está na coluna) e com o fundo da app
        config.userContentController.addUserScript(WKUserScript(source: """
          const s = document.createElement('style');
          s.textContent = 'yt-live-chat-header-renderer #overflow, #picker-buttons yt-live-chat-icon-toggle-button-renderer[hidden] { display: none !important; }';
          document.documentElement.appendChild(s);
        """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.customUserAgent = Browser.safariUA
        wv.navigationDelegate = context.coordinator
        wv.underPageBackgroundColor = .tlBackground
        var c = URLComponents(string: "https://www.youtube.com/live_chat")!
        c.queryItems = [URLQueryItem(name: "v", value: videoId), URLQueryItem(name: "is_popout", value: "1")]
        if dark { c.queryItems?.append(URLQueryItem(name: "dark_theme", value: "1")) }
        if let u = c.url { wv.load(URLRequest(url: u)) }
        return wv
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.stopLoading()
        nsView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in TestMode.log("CHAT carregado \(webView.url?.path() ?? "-") título='\(webView.title ?? "")'") }
        }

        /// Fica no chat; links (perfis, sites) abrem no navegador
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard let u = action.request.url, action.navigationType == .linkActivated,
                  action.targetFrame?.isMainFrame ?? true else { decisionHandler(.allow); return }
            if u.path().hasPrefix("/live_chat") { decisionHandler(.allow); return }
            Browser.openExternally(u)   // só http/https
            decisionHandler(.cancel)
        }
    }
}
