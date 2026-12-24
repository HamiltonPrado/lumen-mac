#if LUMEN_TESTS
import AppKit
import WebKit

/// TL_TEST_REVIEW=1 (com watch:ID de um vídeo curto): falhas encontradas na revisão, para não voltarem.
/// Só mexe em sessões temporárias e num cofre criado aqui (apagado no fim).
extension Browser {
    func runReviewTest() {
        Task { @MainActor in
            func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
            func say(_ ok: Bool, _ what: String) { TestMode.log("REVISAO \(ok ? "✓" : "✗") \(what)") }

            // 1. cookies da conta B nunca vão para a conta em uso
            let other = WKWebsiteDataStore.nonPersistent(), old = HomeFeed.cookieSink
            let box = NSMutableArray()
            HomeFeed.cookieSink = { c in DispatchQueue.main.async { box.add(c.count) } }
            _ = try? await HomeFeed.signedPOST("guide", body: [:], store: other)
            await wait(0.5)
            if TestMode.flag("PERSIST") {   // com sessão (só leitura): o YouTube devolve mesmo cookies nestes pedidos? (só a contagem)
                HomeFeed.cookieSink = { c in old?(c); DispatchQueue.main.async { TestMode.log("REVISAO · com sessão vieram \(c.count) cookies") } }
                _ = try? await HomeFeed.signedPOST("account/account_menu", body: [:], store: webView.configuration.websiteDataStore)
                await wait(1)
            }
            HomeFeed.cookieSink = old
            let kept = await other.httpCookieStore.allCookies().count
            say(box.count == 0, "cookies de outra conta: para a conta em uso=\(box.count) respostas · no cofre dela=\(kept)")

            // 2. apagar uma conta apaga os cookies, mesmo com o cofre ainda em uso
            let id = UUID(), view = WKWebView(frame: .zero, configuration: { let c = WKWebViewConfiguration(); c.websiteDataStore = WKWebsiteDataStore(forIdentifier: id); return c }())
            let store = view.configuration.websiteDataStore
            if let c = HTTPCookie(properties: [.domain: ".example.com", .path: "/", .name: "a", .value: "b", .expires: Date().addingTimeInterval(9999)]) { await store.httpCookieStore.setCookie(c) }
            view.loadHTMLString("<p>x", baseURL: nil)
            await wait(1)
            Accounts.created.insert(id.uuidString)   // é deste teste: pode apagar-se
            await Accounts.remove(id.uuidString)
            let left = await store.httpCookieStore.allCookies().count
            say(left == 0, "conta apagada: cookies que ficaram=\(left)")

            // 3. teclas numa caixa por cima não comandam o vídeo
            for _ in 0..<40 where player.duration == 0 || player.paused { await wait(0.5) }
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
            panel.orderBack(nil)
            let before = player.paused
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: panel.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49) {
                NSApp.postEvent(e, atStart: false)
            }
            await wait(0.2)
            say(player.paused == before, "espaço noutra janela: vídeo em pausa \(before) → \(player.paused)")
            panel.close()
            await wait(1)

            userQueue = ["dQw4w9WgXcQ", "kJQP7kiw5Fk"].map { Video(id: $0, playlistId: nil, title: "teste", channel: "", meta: "", badge: nil, thumbnail: nil, avatar: nil, progress: nil) }
            // 4. rever o vídeo depois de acabar: o cartão "A seguir" sai e volta no fim
            if player.paused { togglePlay(); await wait(1) }
            @MainActor func toEnd() async { seek(to: player.duration - 1.5); if player.paused { playerCommand("play") }; for _ in 0..<20 where !player.ended { await wait(0.5) }; await wait(0.8) }
            await toEnd()
            TestMode.log("REVISAO · fim: ended=\(player.ended) tratado=\(endedHandled) à espera=\(endedWaitingForNext) seguinte=\(nextVideo != nil) t=\(player.time)/\(player.duration) relacionados=\(comments.info.related.count)")
            let first = upcoming != nil
            togglePlay(); await wait(2)
            let gone = upcoming == nil
            cancelUpcoming()
            await toEnd()
            say(first && gone && upcoming != nil, "fim=\(first) · ao rever o cartão sai=\(gone) · segundo fim=\(upcoming != nil)")
            cancelUpcoming()

            // 5. fechar a janela e voltar a abrir o Lumen pela Dock
            TestMode.log("REVISAO · antes de fechar há janela=\(webView.window != nil)")
            let had = webView.window?.isVisible == true
            webView.window?.performClose(nil)
            await wait(1.5)
            for w in NSApp.windows where w.styleMask.contains(.titled) { TestMode.log("REVISAO · janela visível=\(w.isVisible) principal=\(w.canBecomeMain) \(type(of: w)) id=\(w.identifier?.rawValue.prefix(20) ?? "-")") }
            let closed = !NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
            let handled = BackgroundLaunch.shared?.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false) ?? true
            await wait(1.5)
            let back = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
            say(had && closed && (back || handled), "reabrir: havia=\(had) fechou=\(closed) janela de volta=\(back) deixado ao SwiftUI=\(handled)")
            TestMode.log("REVISAO fim")
        }
    }
}
#endif
