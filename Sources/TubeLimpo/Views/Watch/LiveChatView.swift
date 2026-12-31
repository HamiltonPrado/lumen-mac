import Combine
import SwiftUI
import WebKit

/// Chat de um direto: a página de chat do próprio YouTube numa WebView pequena e à parte
/// (com a mesma sessão, para se poder escrever). Só existe enquanto o direto está no ecrã.
struct LiveChatColumn: View {
    @EnvironmentObject var browser: Browser
    let videoId: String
    /// Repetição: o código do chat gravado, que anda com o tempo do vídeo
    var replay: String?
    /// Largura (coluna lateral) ou nil para ocupar a largura do leitor (janelas estreitas)
    var width: CGFloat? = LightLayout.sideWidth
    var height: CGFloat? = nil
    /// Por cima do vídeo em ecrã inteiro: só as mensagens, sem caixa nem título (esconde-se na barra do leitor)
    var fullscreen = false
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage(Pref.chatTextSize, store: TestMode.defaults) private var textSize = ChatTextSize.normal
    @StateObject private var chat = ChatState()
    private var scheme: ColorScheme { fullscreen ? .dark : systemScheme }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !fullscreen { header }
            LiveChatWebView(videoId: videoId, replay: replay, time: browser.player.$time.eraseToAnyPublisher(), dark: scheme == .dark, floating: fullscreen, all: chat.all, zoom: textSize.zoom,
                            store: browser.webView.configuration.websiteDataStore) { chat.loading = $0 }
                .id(videoId + (replay == nil ? "" : "-r") + (scheme == .dark ? "-d" : "-l"))   // o YouTube fixa as cores ao carregar: outro tema = outra página
                .frame(height: height)
                .overlay {
                    if chat.loading && !fullscreen { ProgressView().controlSize(.small).accessibilityLabel("A carregar") }
                }
                .padding(.bottom, fullscreen ? 16 : 0)
                .accessibilityLabel(replay == nil ? L("Chat em direto") : L("Repetição do chat"))
        }
        // na janela: um painel como o da descrição e o dos comentários (em ecrã inteiro só as letras)
        .background(.primary.opacity(fullscreen ? 0 : 0.05))
        .clipShape(.rect(cornerRadius: fullscreen ? 0 : 12))
        .padding(.bottom, height == nil ? 24 : 0)
        .frame(width: width)
        .frame(maxHeight: fullscreen ? .infinity : nil, alignment: .bottom)
        .background(alignment: .trailing) {
            if fullscreen {   // escurece só a margem direita, para as letras se lerem numa imagem clara
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.5), location: 0.45),
                                       .init(color: .black.opacity(0.7), location: 1)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: (width ?? 0) * 1.4)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(replay == nil ? L("Chat em direto") : L("Repetição do chat"))
                .font(.system(size: 15, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Menu {
                Picker("Mensagens", selection: $chat.all) {
                    Text("Principais").tag(false)
                    Text("Todas").tag(true)
                }
                .pickerStyle(.inline)
                Picker("Letras do chat", selection: $textSize) {
                    ForEach(ChatTextSize.allCases, id: \.self) { Text(L($0.title)).tag($0) }
                }
                .pickerStyle(.menu)
            } label: {
                HStack(spacing: 4) {
                    Text(chat.all ? L("Todas") : L("Principais"))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .fixedSize()
            .help("Mensagens do chat")
            Button { browser.setLiveChatVisible(false) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Esconder o chat (mostra «A seguir»)")
            .accessibilityLabel("Esconder o chat")
        }
        .lineLimit(1)
        .frame(height: 28)
        .padding(.leading, 20).padding(.trailing, 12)   // a cruz alinha com a margem, não a área de clique
        .padding(.top, 12).padding(.bottom, 8)
    }
}

private final class ChatState: ObservableObject {
    /// Principais (o YouTube tira o que parece spam) ou todas as mensagens
    @Published var all = TestMode.flag("CHATALL")
    /// A página do chat demora vários segundos: até lá, o painel vazio parecia avariado
    @Published var loading = true
}

/// Sabe se se está a escrever no chat: aí as teclas são do chat, não atalhos do leitor
final class LiveChatWeb: WKWebView {
    var typing = false

    /// Tira também o cursor da caixa: só mudar o foco da janela deixava-o lá, e o teclado podia voltar ao chat
    func stopTyping() {
        typing = false
        evaluateJavaScript("document.activeElement && document.activeElement.blur(); 0")
        window?.makeFirstResponder(nil)
    }
}

private struct LiveChatWebView: NSViewRepresentable {
    let videoId: String
    let replay: String?
    let time: AnyPublisher<Double, Never>
    let dark: Bool
    let floating: Bool
    let all: Bool
    let zoom: Double
    let store: WKWebsiteDataStore
    let onLoading: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> LiveChatWeb {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        // sem a barra de título do popout (o título já está na coluna) e com o fundo da app
        config.userContentController.addUserScript(WKUserScript(source: """
          const s = document.createElement('style');
          s.textContent = 'yt-live-chat-app { min-width: 0 !important; } yt-live-chat-header-renderer #close-button, yt-live-chat-header-renderer #overflow, #picker-buttons yt-live-chat-icon-toggle-button-renderer[hidden] { display: none !important; }';
          document.documentElement.appendChild(s);
        """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController.addUserScript(WKUserScript(source: """
          const tell = on => window.webkit.messageHandlers.typing.postMessage(on);
          document.addEventListener('focusin', e => {
            const t = e.composedPath()[0];
            tell(!!(t && (t.isContentEditable || t.tagName === 'INPUT' || t.tagName === 'TEXTAREA')));
          }, true);
          document.addEventListener('focusout', () => tell(false), true);
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        config.userContentController.addUserScript(WKUserScript(source: Self.windowStyle + Self.floatingStyle + Self.setFloating(floating),
                                                                injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(context.coordinator, contentWorld: .defaultClient, name: "typing")
        let wv = LiveChatWeb(frame: .zero, configuration: config)
        wv.customUserAgent = Browser.safariUA
        wv.navigationDelegate = context.coordinator
        wv.underPageBackgroundColor = .tlBackground
        wv.setValue(false, forKey: "drawsBackground")   // o fundo é o da página: transparente por cima do vídeo
        context.coordinator.floating = floating
        context.coordinator.all = all
        context.coordinator.onLoading = onLoading
        DispatchQueue.main.async { onLoading(true) }   // outro vídeo ou outro tema: página nova
        wv.pageZoom = zoom
        var c = URLComponents(string: "https://www.youtube.com/live_chat" + (replay == nil ? "" : "_replay"))!
        c.queryItems = [replay.map { URLQueryItem(name: "continuation", value: $0.removingPercentEncoding ?? $0) } ?? URLQueryItem(name: "v", value: videoId),
                        URLQueryItem(name: "is_popout", value: "1")]
        if dark { c.queryItems?.append(URLQueryItem(name: "dark_theme", value: "1")) }
        if let u = c.url { wv.load(URLRequest(url: u)) }
        if replay != nil {   // como a página do YouTube: diz ao chat em que segundo vai o vídeo
            context.coordinator.clock = time.throttle(for: .seconds(1), scheduler: DispatchQueue.main, latest: true).sink { [weak wv] t in
                wv?.evaluateJavaScript("window.postMessage({ 'yt-player-video-progress': \(t) }, '*'); 0")
            }
        }
        return wv
    }

    func updateNSView(_ nsView: LiveChatWeb, context: Context) {
        if nsView.pageZoom != zoom { nsView.pageZoom = zoom; nsView.evaluateJavaScript(Self.toBottom) }
        if context.coordinator.all != all {
            context.coordinator.all = all
            nsView.evaluateJavaScript(Self.choose(all: all))
        }
        guard context.coordinator.floating != floating else { return }
        context.coordinator.floating = floating
        nsView.evaluateJavaScript(Self.setFloating(floating) + Self.toBottom)
    }

    /// Mudou de altura ou de letra: sem isto o chat parava numa mensagem antiga
    private static let toBottom = "setTimeout(() => { const s = document.querySelector('#item-scroller'); if (s) s.scrollTop = s.scrollHeight }, 400); 0;"

    /// O menu do YouTube está escondido, mas continua a ser ele que troca as mensagens. Ao abrir ainda pode não existir: espera até 10 s
    fileprivate static func choose(all: Bool) -> String {
        """
        (() => { let n = 0; const go = () => {
          const a = document.querySelectorAll('yt-live-chat-header-renderer tp-yt-paper-listbox > a')[\(all ? 1 : 0)];
          if (a) { if (a.getAttribute('aria-selected') !== 'true') a.click(); }
          else if (n++ < 40) setTimeout(go, 250);
        }; go(); })(); 0;
        """
    }

    private static func setFloating(_ on: Bool) -> String { "document.documentElement.toggleAttribute('tl-floating', \(on)); 0;" }

    /// Sempre: sem fundos (vê-se o painel da app ou o vídeo), cabeçalho nem avisos.
    /// Na janela: a letra da app, o nome por cima da mensagem como nos comentários, e poucas mensagens começam em cima
    /// (o YouTube encostava-as ao fundo e deixava um vazio)
    private static let windowStyle: String = {
        let empty = (try? String(data: JSONEncoder().encode(L("Ainda não há mensagens")), encoding: .utf8)) ?? "\"\""
        let w = "html:not([tl-floating])", list = "\(w) yt-live-chat-item-list-renderer"
        return """
      (() => { const s = document.createElement('style'); s.textContent = `
        html { background: transparent !important; --yt-live-chat-background-color: transparent !important;
          --yt-live-chat-header-background-color: transparent !important; --yt-live-chat-action-panel-background-color: transparent !important; }
        html :is(body, yt-live-chat-app, yt-live-chat-renderer, #contents, #chat-messages, #chat, yt-live-chat-item-list-renderer,
          #item-list, #item-scroller, #input-panel, #action-panel, #panel-pages, yt-live-chat-message-input-renderer, yt-live-chat-message-renderer) { background: transparent !important; border: 0 !important; }
        html :is(yt-live-chat-header-renderer, yt-live-chat-viewer-engagement-message-renderer,
          yt-live-chat-message-subtext-renderer, #separator) { display: none !important; }
        \(w) yt-live-chat-app, \(w) yt-live-chat-app :is(#message, #author-name, #timestamp, #card, #card *, yt-formatted-string, button, #input) { font-family: -apple-system, system-ui, sans-serif !important; }
        \(list) #item-offset { min-height: 0 !important; }
        \(list) #items { top: 0 !important; bottom: auto !important; padding: 4px 0 12px !important; }
        \(list) #item-scroller { scrollbar-width: thin; }
        \(list) #item-scroller:not(:has(#items > :is(yt-live-chat-text-message-renderer, yt-live-chat-paid-message-renderer, yt-live-chat-paid-sticker-renderer,
          yt-live-chat-membership-item-renderer, ytd-sponsorships-live-chat-gift-purchase-announcement-renderer, ytd-sponsorships-live-chat-gift-redemption-announcement-renderer)))::before {
          content: \(empty); display: block; padding: 4px 20px; font: 13px -apple-system, system-ui, sans-serif; color: rgb(128,128,128);
          animation: tl-vazio .3s 6s both; }   /* as primeiras mensagens ainda podem estar a chegar */
        @keyframes tl-vazio { from { opacity: 0 } to { opacity: 1 } }
        \(list) yt-live-chat-text-message-renderer { padding: 6px 20px !important; }
        \(list) yt-live-chat-text-message-renderer > #author-photo { margin: 2px 12px 0 0 !important; }
        \(list) yt-live-chat-text-message-renderer yt-live-chat-author-chip { display: flex !important; margin: 0 !important; }
        \(list) yt-live-chat-text-message-renderer #author-name { font-size: 12px !important; font-weight: 500 !important; line-height: 16px !important; }
        \(list) yt-live-chat-text-message-renderer #message { font-size: 14px; line-height: 19px; overflow-wrap: anywhere; }
        \(w) #author-name.owner { background: rgba(128,128,128,.28) !important; color: inherit !important; border-radius: 5px !important; }
        \(list) :is(yt-live-chat-paid-message-renderer, yt-live-chat-paid-sticker-renderer, yt-live-chat-membership-item-renderer) { padding: 6px 12px !important; }
        \(list) #card { border-radius: 10px !important; box-shadow: none !important; }
        \(w) yt-live-chat-banner-renderer { margin: 0 12px 8px !important; padding: 0 !important; }
        \(w) yt-live-chat-banner-renderer #banner-container { background: rgba(128,128,128,.16) !important; border-radius: 10px !important; padding-left: 8px !important; }
        \(w) yt-live-chat-banner-renderer :is(#contents, #header, yt-live-chat-text-message-renderer) { background: transparent !important; }
        \(w) #input-panel { border-top: 1px solid rgba(128,128,128,.2) !important; }
      `; document.documentElement.appendChild(s); })();
    """
    }()

    /// Por cima do vídeo: as mais antigas desvanecem no topo.
    /// A mensagem fixada fica numa linha discreta por baixo das outras, e um Super Chat é uma mensagem normal
    /// com o valor na cor dele e um traço ao lado (os cartões coloridos do YouTube tapavam o vídeo)
    private static let floatingStyle = """
      (() => { const s = document.createElement('style'); s.textContent = `
        html[tl-floating] yt-live-chat-ticker-renderer { display: none !important; }
        html[tl-floating] yt-live-chat-banner-renderer:not(:has(yt-live-chat-text-message-renderer)) { display: none !important; }
        html[tl-floating] yt-live-chat-banner-renderer { margin: 4px 8px !important; background: transparent !important; }
        html[tl-floating] yt-live-chat-banner-renderer :is(#banner-container, #contents, #header, yt-live-chat-text-message-renderer) { background: transparent !important; border: 0 !important; }
        html[tl-floating] yt-live-chat-banner-renderer #banner-container { background: rgba(255,255,255,.14) !important; border-radius: 10px !important; }
        html[tl-floating] yt-live-chat-banner-renderer #header { display: none !important; }
        html[tl-floating] yt-live-chat-banner-renderer #message-container { display: -webkit-box !important; -webkit-box-orient: vertical; -webkit-line-clamp: 2; overflow: hidden; overflow-wrap: anywhere; }
        html[tl-floating] yt-live-chat-banner-renderer #message, html[tl-floating] yt-live-chat-banner-renderer #message * { white-space: normal !important; overflow-wrap: anywhere !important; }
        html[tl-floating] yt-live-chat-banner-renderer #author-name { text-shadow: none !important; }
        html[tl-floating] :is(yt-live-chat-paid-message-renderer, yt-live-chat-paid-sticker-renderer, yt-live-chat-membership-item-renderer) {
          --tl-cor: var(--yt-live-chat-paid-message-primary-color, var(--yt-live-chat-paid-sticker-chip-background-color, #2ba640)); padding: 4px 16px !important; }
        html[tl-floating] :is(yt-live-chat-paid-message-renderer, yt-live-chat-paid-sticker-renderer, yt-live-chat-membership-item-renderer) #card {
          background: transparent !important; box-shadow: none !important; border-radius: 0 !important; border-left: 3px solid var(--tl-cor) !important; }
        html[tl-floating] :is(yt-live-chat-paid-message-renderer, yt-live-chat-membership-item-renderer) :is(#header, #content) {
          background: transparent !important; padding: 2px 8px !important; min-height: 0 !important; }
        html[tl-floating] :is(yt-live-chat-paid-message-renderer, yt-live-chat-membership-item-renderer) #card * { color: #fff !important; text-shadow: 0 1px 3px rgba(0,0,0,.85); }
        html[tl-floating] #card :is(#purchase-amount, #purchase-amount-chip) { background: var(--tl-cor) !important; color: var(--yt-live-chat-paid-message-header-color, #fff) !important;
          text-shadow: none !important; border-radius: 9px; padding: 0 8px !important; font-weight: 700; }
        html[tl-floating] :is(yt-live-chat-paid-message-renderer, yt-live-chat-paid-sticker-renderer) :is(#action-buttons, #menu, #gradient-container, #creator-heart-button) { display: none !important; }
        html[tl-floating] #item-list { -webkit-mask-image: linear-gradient(transparent, #000 30%); }
        html[tl-floating] :is(yt-live-chat-text-message-renderer, #input-panel) { text-shadow: 0 1px 3px rgba(0,0,0,.85); }
        html[tl-floating] #author-name:not(.moderator, .member, .owner) { color: rgba(255,255,255,.8) !important; }
        html[tl-floating] #item-scroller { scrollbar-width: none; }
      `; document.documentElement.appendChild(s); })();
    """

    static func dismantleNSView(_ nsView: LiveChatWeb, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeAllScriptMessageHandlers()
        coordinator.clock = nil
        nsView.stopLoading()
        nsView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var floating = false
        var all = false
        var onLoading: (Bool) -> Void = { _ in }
        var clock: AnyCancellable?

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { onLoading(false) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { onLoading(false) }

        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            (message.webView as? LiveChatWeb)?.typing = message.body as? Bool ?? false
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoading(false)
            if all { webView.evaluateJavaScript(LiveChatWebView.choose(all: true)) }   // página nova: o YouTube começa nas principais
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
