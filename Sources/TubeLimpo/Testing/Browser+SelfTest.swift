#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Modo de teste (só nas compilações com LUMEN_TESTS e com TL_TEST_URL definido).
/// Ver ARCHITECTURE.md para a lista de variáveis TL_TEST_*.
extension Browser {
    /// Scripts extra só para testes: relatam o estado do vídeo de qualquer frame.
    static func installTestScripts(_ ucc: WKUserContentController) {
        let env = ProcessInfo.processInfo.environment
            // só em teste: relata o estado do vídeo de qualquer frame (incluindo o leitor leve)
            ucc.addUserScript(WKUserScript(source: """
              setInterval(() => { const v = document.querySelector('video'); if (!v) return;
                const e = document.querySelector('.ytp-error-content-wrap-reason');
                window.webkit.messageHandlers.tubelimpo.postMessage({ debug: location.host + location.pathname.slice(0, 20) +
                  ' t=' + v.currentTime.toFixed(1) + ' paused=' + v.paused + ' pip=' + v.webkitPresentationMode + ' codec=' + (document.documentElement.dataset.tlCodec || '?') + ' ' + v.videoWidth + 'x' + v.videoHeight + ' ad=' +
                  !!document.querySelector('.ad-showing') + ' erro=' + (e ? e.innerText.slice(0, 50) : '-') + ' sessao=' + (document.documentElement.dataset.tlLogged || '?') }); }, 2500);
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .defaultClient))
            // só em teste: o YouTube vê este frame com sessão iniciada? (ytcfg só existe no mundo da página)
            ucc.addUserScript(WKUserScript(source: """
              setInterval(() => { try { document.documentElement.dataset.tlLogged = String(window.ytcfg && ytcfg.get('LOGGED_IN')); } catch (_) {} }, 2000);
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .page))
            // TL_TEST_FRAMEJS: código no mundo da página, dentro do leitor; o que devolver aparece no registo como "FRAME …"
            if let js = env["TL_TEST_FRAMEJS"] {
                ucc.addUserScript(WKUserScript(source: "if (window.top !== window) setInterval(() => { try { document.documentElement.dataset.tlProbe = String((() => { \(js) })()); } catch (e) { document.documentElement.dataset.tlProbe = 'erro ' + e; } }, 1000);",
                                               injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .page))
                ucc.addUserScript(WKUserScript(source: "if (window.top !== window) setInterval(() => window.webkit.messageHandlers.tubelimpo.postMessage({ debug: 'FRAME ' + (document.documentElement.dataset.tlProbe || '-') }), 1000);",
                                               injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .defaultClient))
            }
            if env["TL_TEST_UIPROBE"] == "1" {
                ucc.addUserScript(WKUserScript(source: """
                  if (window.top !== window) setTimeout(() => {
                    const out = [];
                    document.querySelectorAll('body *').forEach(el => {
                      const r = el.getBoundingClientRect(); const cs = getComputedStyle(el);
                      if (r.width > 30 && r.height > 12 && cs.display !== 'none' && cs.visibility !== 'hidden' && +cs.opacity > 0.05
                          && el.children.length < 6 && el.tagName !== 'VIDEO' && ((el.innerText || '').trim().length > 0 || el.getAttribute('aria-label')))
                        out.push(el.tagName.toLowerCase() + '.' + [...el.classList].join('.') + ' [' + (el.innerText||'').trim().slice(0,24).replace(/\\n/g,' ') + ']');
                    });
                    window.webkit.messageHandlers.tubelimpo.postMessage({ debug: 'UI ' + out.slice(0, 40).join(' | ') });
                  }, 8000);
                """, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .defaultClient))
            }
    }

    /// Primeiro ecrã de um teste (TL_TEST_URL): home, page:…, page:search:…, watch:ID, light:ID ou um URL.
    func startSelfTest(_ test: String) {
        if test == "home" {
            showHome()
        } else if test.hasPrefix("page:") {
            let arg = String(test.dropFirst(5))
            if arg.hasPrefix("search:") { search(String(arg.dropFirst(7))) } else { openPath(arg) }
        } else if test.hasPrefix("watch:") {
            // "watch:ID" ou "watch:ID&list=RD…" (um Mix)
            let parts = test.dropFirst(6).components(separatedBy: "&list=")
            openWatch(id: parts[0], playlistId: parts.count > 1 ? parts[1] : nil)
        } else if test.hasPrefix("light:") {
            loadLightPlayer(String(test.dropFirst(6)))
        } else if let u = URL(string: test) {
            var req = URLRequest(url: u)
            if u.path().hasPrefix("/embed/") { req.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer") }
            webView.load(req)
        }
        runSelfTest()
    }

    /// Modo de teste (só com TL_TEST_URL): regista o estado do leitor e grava capturas.
    func runSelfTest() {
        if TestMode.flag("REVIEW") { runReviewTest() }
        if TestMode.flag("LEAVING") { runLeavingTest() }
        if ProcessInfo.processInfo.environment["TL_TEST_CHIPS"] == "1" {
            Task { @MainActor in
                let (cookie, _) = await HomeFeed.cookieHeader(from: self.webView.configuration.websiteDataStore)
                guard let root = try? await HomeFeed.fetchRoot(path: "/", cookie: cookie) else { print("CHIPS sem dados"); return }
                let chips = J.all("chipCloudChipRenderer", in: root)
                if let m = (chips.compactMap { $0 as? [String: Any] }).first(where: { J.runs($0["text"]) == "Música" }),
                   let tok = J.first("token", in: m["navigationEndpoint"] ?? [:]) as? String {
                    let v = (try? await HomeFeed.browse(token: tok, store: self.webView.configuration.websiteDataStore)) ?? []
                    print("CHIP Música: \(v.count) vídeos — " + v.prefix(3).map { "\($0.title.prefix(30)) (\($0.channel.prefix(16)))" }.joined(separator: " | "))
                }
                print("CHIPS \(chips.count): " + chips.compactMap { c -> String? in
                    guard let d = c as? [String: Any] else { return nil }
                    let tok = J.first("token", in: d["navigationEndpoint"] ?? [:]) != nil
                    return J.runs(d["text"]) + (tok ? "✓" : "∅") + ((d["isSelected"] as? Bool) == true ? "*" : "")
                }.joined(separator: ", "))
                fflush(stdout)
            }
        }
        if ProcessInfo.processInfo.environment["TL_TEST_MENUHIDE"] == "1" {
            // menu aberto → a barra não se esconde; menu fechado → esconde-se
            let ui = OverlayUI()
            ui.menuOpen = true
            ui.hideSoon(after: 0.3)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                print("MENUHIDE com menu aberto: visível=\(ui.visible)")
                ui.menuOpen = false
                ui.hideSoon(after: 0.3)
                try? await Task.sleep(for: .seconds(1))
                print("MENUHIDE menu fechado: visível=\(ui.visible)")
                fflush(stdout)
            }
        }
        if ProcessInfo.processInfo.environment["TL_TEST_FEED"] == "1" {
            Task { @MainActor in
                let (cookie, loggedIn) = await HomeFeed.cookieHeader(from: self.webView.configuration.websiteDataStore)
                print("FEED loggedIn=\(loggedIn)")
                for path in ["/", "/feed/subscriptions", "/feed/history", "/playlist?list=WL"] {
                    do {
                        let t = Date()
                        let v = try await HomeFeed.fetch(path: path, cookie: cookie)
                        let sample = v.prefix(2).map { "[\($0.title.prefix(40)) | \($0.channel.prefix(20)) | \($0.meta) | badge=\($0.badge ?? "-") | prog=\($0.progress.map { String(format: "%.2f", $0) } ?? "-") | thumb=\($0.thumbnail != nil) avatar=\($0.avatar != nil)]" }
                        print("FEED \(path): \(v.count) vídeos em \(Int(Date().timeIntervalSince(t)*1000)) ms; com progresso: \(v.filter { ($0.progress ?? 0) > 0 }.count)")
                        sample.forEach { print("FEED   \($0)") }
                    } catch { print("FEED \(path): erro \(error)") }
                }
                fflush(stdout)
            }
        }
        let shot = ProcessInfo.processInfo.environment["TL_TEST_SHOT"] ?? "/tmp/tubelimpo.png"
        // não incomodar quem está a usar o Mac: janela atrás de tudo e sem rato
        // (a janela pode só aparecer depois, se o macOS arrancar a app sem nenhuma: espera-se por ela)
        Task { @MainActor [weak self] in
            for _ in 0..<50 where self?.webView.window == nil { try? await Task.sleep(for: .seconds(0.1)) }
            // logo de início, só em teste: continuar a desenhar (e a tocar) a página mesmo com a janela tapada
            let sel = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
            if let wv = self?.webView, let m = class_getInstanceMethod(type(of: wv), sel) {
                typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
                unsafeBitCast(method_getImplementation(m), to: Setter.self)(wv, sel, false)
            }
            guard let w = self?.webView.window else { return }
            w.ignoresMouseEvents = true
            if !TestMode.flag("BACKGROUND") { w.orderBack(nil) }   // TL_TEST_BACKGROUND: arranque escondido, fica fora do ecrã
            // TL_TEST_WINSIZE=900x600: muda o tamanho da janela (como arrastar a borda), depois de reposto o guardado
            if let sz = ProcessInfo.processInfo.environment["TL_TEST_WINSIZE"]?.split(separator: "x").compactMap({ Double($0) }), sz.count == 2 {
                try? await Task.sleep(for: .seconds(1.5))
                w.setContentSize(NSSize(width: sz[0], height: sz[1]))
            }
        }
        for i in 0..<(ProcessInfo.processInfo.environment["TL_TEST_TICKS"].flatMap(Int.init) ?? 14) {   // TL_TEST_TICKS: cenários mais compridos
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 2.5) { [weak self] in
                guard let self else { return }
                self.webView.evaluateJavaScript("""
                  JSON.stringify((() => { const p=document.querySelector('#movie_player'); const v=document.querySelector('video');
                  return {ad: p?.classList.contains('ad-showing'), t: v?.currentTime?.toFixed(1), paused: v?.paused,
                  masthead: getComputedStyle(document.querySelector('#masthead-container')||document.body).display,
                  shorts: document.documentElement.classList.contains('tl-hide-shorts')} })())
                """) { r, e in print("TEST \(i) removed=\(self.adsRemoved) webpid=\(self.webPID) \(r ?? e ?? "")"); fflush(stdout) }
                if i == 8, ProcessInfo.processInfo.environment["TL_TEST_THEN_HOME"] == "1" { self.showHome() }
                if ProcessInfo.processInfo.environment["TL_TEST_PLAYER"] == "1", self.lightVideo != nil {
                    if i == 6 { self.seek(to: 60); print("CMD seek 60 @\(Date().timeIntervalSince1970)") }
                    if i == 7 { self.togglePlay(); print("CMD pause @\(Date().timeIntervalSince1970)") }
                    if i == 9 { self.togglePlay(); print("CMD play @\(Date().timeIntervalSince1970)") }
                    let p = self.player
                    print("PLAYER i=\(i) t=\(p.time) d=\(p.duration) paused=\(p.paused) live=\(p.live) q=\(p.quality) qs=\(p.qualities.count) cc=\(p.captionTracks.count) vol=\(p.volume)")
                    print("TBSLOT \(self.accountSlot) visible=\(self.webView.window?.toolbar?.isVisible ?? false)")
                    fflush(stdout)
                }
                let env = ProcessInfo.processInfo.environment
                if let scen = env["TL_TEST_BUG"] {
                    let st = { "início=\(self.showingHome) mini=\(self.miniPlayer) vídeo='\(self.lightVideo?.title.prefix(28) ?? "-")' fila=\(self.queue.count) pausa=\(self.player.paused) t=\(Int(self.player.time))" }
                    switch (scen, i) {
                    case ("A", 3): self.showHome(); print("BUG A: fui para o Início → \(st())")
                    case ("A", 4): if self.player.duration > 5 { self.seek(to: self.player.duration - 2) }; print("BUG A: a saltar para o fim")
                    case ("A", 7), ("A", 9): print("BUG A: \(st())")
                    case ("B", 4):
                        self.open(Video(id: "kJQP7kiw5Fk", playlistId: "RDkJQP7kiw5Fk", title: "Mix – Despacito", channel: "", meta: "",
                                        badge: "Mix", thumbnail: nil, avatar: nil, progress: nil))
                        print("BUG B: abri o Mix do mesmo vídeo")
                    case ("B", 8): print("BUG B: \(st()) · na fila: " + self.queue.prefix(3).map { String($0.title.prefix(20)) }.joined(separator: " | "))
                    case ("C", 4): print("BUG C: antes de fechar → \(st())"); self.webView.window?.performClose(nil)
                    case ("C", 7): print("BUG C: depois de fechar → \(st())")
                    default: break
                    }
                    fflush(stdout)
                }
                self.extraTestSteps(i, env)
                if env["TL_TEST_FS"] == "1", i == 8 { self.showProfiles = true }
                if env["TL_TEST_FS"] == "1", i == 10, let win = self.webView.window {
                    print("FS com o ecrã de perfis: barra visível=\(win.toolbar?.isVisible ?? false) · itens=\(win.toolbar?.items.count ?? -1)"); fflush(stdout)
                }
                if env["TL_TEST_FS"] == "1" {
                    // simula o estado de ecrã inteiro (sem mudar o ecrã de quem está a usar o Mac)
                    if i == 4 { self.playerFullscreen = true }
                    if i == 6, let win = self.webView.window, let content = win.contentView {
                        let f = self.webView.convert(self.webView.bounds, to: content)
                        print("FS barra visível=\(win.toolbar?.isVisible ?? false) · itens=\(win.toolbar?.items.count ?? -1) · ecrã inteiro do leitor=\(self.playerFullscreen)")
                        print("FS janela=\(Int(content.bounds.width))x\(Int(content.bounds.height)) vídeo=\(Int(f.width))x\(Int(f.height)) em y=\(Int(f.minY)) · falta em baixo=\(Int(f.minY)) px · falta em cima=\(Int(content.bounds.height - f.maxY)) px")
                        fflush(stdout)
                    }
                }
                if env["TL_TEST_END"] == "1" {
                    let cur = "'\(self.lightVideo?.title.prefix(30) ?? "-")'"
                    if (3...5).contains(i), self.player.duration > 5, !self.player.ended, self.player.time < self.player.duration - 3 { self.seek(to: self.player.duration - 2); print("END a saltar para o fim de \(cur)") }
                    if (5...9).contains(i) {
                        print("END i=\(i) a tocar=\(cur) terminou=\(self.player.ended) cartão=\(self.upcoming?.title.prefix(30) ?? "-") contagem=\(self.countdown.map(String.init) ?? "-")")
                    }
                    fflush(stdout)
                }
                if env["TL_TEST_NAV"] == "1" {
                    let cur = { "'\(self.lightVideo?.title.prefix(32) ?? "-")' t=\(Int(self.player.time))" }
                    if i == 4 { print("NAV início: \(cur()) · seguinte será '\(self.nextVideo?.title.prefix(32) ?? "-")'"); self.playNext() }
                    if i == 6 { print("NAV depois de Seguinte: \(cur())"); self.playNext() }
                    if i == 9 { print("NAV depois de 2.º Seguinte: \(cur()) · anterior disponível=\(self.hasPrevious)"); self.playPrevious() }
                    if i == 10 { print("NAV Anterior com >5 s → recomeçou: \(cur())"); self.playPrevious() }
                    if i == 12 { print("NAV Anterior logo a seguir → \(cur())") }
                    fflush(stdout)
                }
                // TL_TEST_SCROLLTO=below-comments (TL_TEST_SCROLLAT=6): desliza a página do vídeo até essa parte
                if let t = env["TL_TEST_SCROLLTO"], i == Int(env["TL_TEST_SCROLLAT"] ?? "6") { self.belowScrollTarget = t }
                if env["TL_TEST_MIX"] == "1" {
                    let state = { (tag: String) in
                        let v = self.lightVideo
                        print("MIX \(tag): '\(v?.title.prefix(40) ?? "-")' canal='\(v?.channel ?? "-")' link=\(v?.channelPath ?? "-") avatar=\(v?.avatar != nil) artistas=\(self.comments.info.collaborators.map { "\($0.name)→\($0.path) foto=\($0.avatar != nil)" }) | fila=\(self.queue.count) '\(self.queueTitle.prefix(40))' posição=\((self.queue.firstIndex { $0.id == v?.id }).map { String($0 + 1) } ?? "-") | a seguir: " + self.upNext(excluding: v?.id ?? "").prefix(2).map { String($0.title.prefix(28)) }.joined(separator: " | "))
                        fflush(stdout)
                    }
                    if i == 4 {
                        let all = self.home.hero + self.home.shelves.flatMap(\.videos)
                        if let m = all.first(where: { $0.playlistId?.hasPrefix("RD") == true }) {
                            print("MIX a abrir: '\(m.title.prefix(45))' (\(m.channel.prefix(30)))"); self.open(m)
                        } else { print("MIX nenhum Mix no Início") }
                    }
                    if i == 7 { state("depois de abrir") }
                    // fim da janela do Mix: salta para a penúltima música e vê se chegam mais
                    if env["TL_TEST_MIXEND"] == "1", i == 8, self.queue.count > 2 {
                        print("MIX a saltar para a música \(self.queue.count - 1) de \(self.queue.count)"); fflush(stdout)
                        self.open(self.queue[self.queue.count - 2])
                    }
                    if env["TL_TEST_MIXEND"] == "1", i == 12 { state("perto do fim") }
                    if i == 8, env["TL_TEST_MIXEND"] != "1", self.player.duration > 5 { self.seek(to: self.player.duration - 2); print("MIX a saltar para o fim") }
                    if i == 12 { state("depois de acabar") }
                }
                if env["TL_TEST_RELATED"] == "1", i == 7 {
                    let v = self.lightVideo
                    print("REL '\(v?.title.prefix(36) ?? "-")' (\(v?.channel ?? "-"), link=\(v?.channelPath ?? "-")) → relacionados=\(self.comments.info.related.count): " + self.upNext(excluding: v?.id ?? "").prefix(4).map { "\($0.title.prefix(30)) (\($0.channel.prefix(14)))" }.joined(separator: " | "))
                    fflush(stdout)
                }
                if let qs = env["TL_TEST_LIB"] {
                    if i == 1 { self.library.refresh(store: self.webView.configuration.websiteDataStore) }
                    if i == 4 {
                        print("LIB entradas=\(self.library.entries.count)")
                        for q in qs.split(separator: ",").map(String.init) {
                            let m = self.library.match(q, limit: 4)
                            print("LIB '\(q)' → " + m.map { "\($0.title.prefix(38)) (\($0.channel.prefix(14)))" }.joined(separator: " | "))
                        }
                        let sm = SearchSuggestModel()
                        let q = qs.split(separator: ",").first.map(String.init) ?? ""
                        sm.update(q, library: self.library)
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(3))
                            print("SUG '\(q)' histórico=\(sm.personal.count) recentes=\(sm.recents) vídeos=" + sm.videos.map { String($0.title.prefix(25)) }.joined(separator: " | ")
                                  + " sugestões=\(sm.texts) canais=" + sm.channels.map(\.name).joined(separator: ", "))
                            fflush(stdout)
                        }
                    }
                    fflush(stdout)
                }
                if let q = env["TL_TEST_SUGGEST"], i == 2 {
                    Task { @MainActor in
                        async let t = SearchAPI.suggestions(q)
                        async let c = SearchAPI.channels(q)
                        let (texts, chans) = await (t, c)
                        print("SUGGEST '\(q)' canais=" + chans.map { "\($0.name) [\($0.handle) · \($0.subscribers)] \($0.path)" }.joined(separator: " | "))
                        print("SUGGEST '\(q)' texto=" + texts.joined(separator: " | "))
                        fflush(stdout)
                    }
                }
                if env["TL_TEST_INFO"] == "1", i == 6 {
                    let w = self.comments.info
                    print("INFO vistas='\(w.views)' data='\(w.date)' rel='\(w.relative)' desc=\(w.description.count) carateres links=\(w.runs.count) [\(w.runs.prefix(4).map(\.url.absoluteString).joined(separator: " "))] capítulos=\(w.chapters.count) \(w.chapters.prefix(3).map { "\($0.title)@\(Int($0.start))" }) atual=\(self.player.chapter(at: self.player.time)?.title ?? "-")")
                    fflush(stdout)
                }
                if env["TL_TEST_RESUME"] == "1", i == 4 {
                    print("RESUME t=\(self.player.time) aviso=\(self.resumedFrom.map { String(Int($0)) } ?? "-")"); fflush(stdout)
                }
                if env["TL_TEST_CHIPSEL"] == "1" {
                    if i == 6, let idx = self.home.chips.firstIndex(where: { $0.title == "Música" }) {
                        print("CHIPSEL a escolher Música (\(idx) de \(self.home.chips.count))"); self.home.selectChip(idx, store: self.webView.configuration.websiteDataStore)
                    }
                    if i == 9 { print("CHIPSEL vídeos=\(self.home.chipVideos.count) a carregar=\(self.home.chipLoading) escolhido=\(self.home.chipIndex)") }
                    fflush(stdout)
                }
                if env["TL_TEST_MINI"] == "1", i >= 8 {
                    if i == 8 { self.showHome(); print("MINI a ir para o Início") }
                    print("MINI i=\(i) mini=\(self.miniPlayer) início=\(self.showingHome) vídeo=\(self.lightVideo?.title.prefix(20) ?? "-") t=\(self.player.time) pausa=\(self.player.paused)")
                    if i == 12 { self.expandMini(); print("MINI expandido: mini=\(self.miniPlayer) início=\(self.showingHome)") }
                    fflush(stdout)
                }
                if env["TL_TEST_COMMENTS"] == "1" {
                    let c = self.comments
                    let line = { (tag: String) in
                        let f = c.comments.first
                        print("COM \(tag) fase=\(c.phase) n=\(c.comments.count) total='\(c.count)' ordem=\(c.sortTitles)[\(c.sortIndex)] 1.º=\(f?.author ?? "-") «\((f?.text ?? "").prefix(40))» \(f?.time ?? "") 👍\(f?.likes ?? "") resp=\(f?.replyCount ?? 0)")
                    }
                    if i == 5 { line("inicial") }
                    if i == 6, let r = c.comments.first(where: { $0.replyCount > 0 }) { c.toggleReplies(r); print("COM abrir respostas de \(r.author) (\(r.replyCount))") }
                    if i == 7 { print("COM respostas carregadas: \(c.replies.values.first?.count ?? 0)"); c.setSort(1) }
                    if i == 9 { line("recentes"); c.loadMore() }
                    if i == 11 { line("depois de carregar mais") }
                    fflush(stdout)
                }
                if i == 5, env["TL_TEST_OPEN_LIVE"] == "1" {
                    let all = self.home.hero + self.home.shelves.flatMap(\.videos)
                    if let v = all.first(where: { $0.badge == "EM DIRETO" }) { print("OPENLIVE \(v.title.prefix(40))"); self.open(v) }
                    else { print("OPENLIVE nenhum direto no Início") }
                    fflush(stdout)
                }
                // TL_TEST_OFFLINE=1: faz de conta que a rede caiu (bloqueia o vídeo no leitor) e que voltou
                if env["TL_TEST_OFFLINE"] == "1" {
                    let ucc = self.webView.configuration.userContentController
                    if i == 4 {
                        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "tl-offline", encodedContentRuleList:
                            #"[{"trigger":{"url-filter":"googlevideo"},"action":{"type":"block"}}]"#) { list, _ in
                            if let list { ucc.add(list) }
                            self.connectivity?.update(lost: true)
                            if TestMode.flag("OFFLINE_SEEK") { self.seek(to: self.player.duration * 0.8) }
                        }
                    }
                    if i == Int(env["TL_TEST_OFFLINE_END"] ?? "9") {
                        WKContentRuleListStore.default().lookUpContentRuleList(forIdentifier: "tl-offline") { list, _ in
                            if let list { ucc.remove(list) }
                            self.connectivity?.update(lost: false)
                        }
                    }
                    print("OFFLINE \(i) aviso=\(self.offline) t=\(self.player.time) à espera=\(self.player.waiting) pausa=\(self.player.paused) aviso2=\(self.toast ?? "-")"); fflush(stdout)
                }
                if env["TL_TEST_CC"] == "1", self.lightVideo != nil {
                    if i == 8 { let c = self.player.captionTracks.first?.code ?? ""; print("CMD captions \(c)"); self.setCaptions(c) }
                    if i == 7 || i == 11 { print("CC tracks=\(self.player.captionTracks.map(\.code)) atual='\(self.player.caption)'") }
                    if i == 12 { self.copyLink(); print("TOAST \(self.toast ?? "-")") }
                    fflush(stdout)
                }
                if env["TL_TEST_SETTINGS"] == "1" {
                    if i == 2, let t = env["TL_TEST_SETTINGS_TAB"] { TestMode.defaults.set(t, forKey: "settingsTab") }
                    if i == 2, TestMode.flag("SETTINGS_NEXT") { SettingsPage.playback.showNext() }
                    if i == 3, let appMenu = NSApp.mainMenu?.items.first?.submenu,
                       let idx = appMenu.items.firstIndex(where: { $0.keyEquivalent == "," }) {
                        print("MENU '\(appMenu.items[idx].title)'"); fflush(stdout)
                        appMenu.performActionForItem(at: idx)
                    }
                    if i == 5 { print("WINDOWS " + NSApp.windows.map { "\($0.title)|\($0.isVisible)|\(Int($0.frame.width))" }.joined(separator: " ; ")); fflush(stdout) }
                    if i == 5, let w = NSApp.windows.first(where: { $0.isVisible && $0 != self.webView.window && $0.frame.width > 300 }),
                       let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                        v.cacheDisplay(in: v.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: env["TL_TEST_SETTINGS_SHOT"] ?? "/tmp/s.png"))
                        print("SETTINGS \(w.title) \(Int(w.frame.width))x\(Int(w.frame.height))"); fflush(stdout)
                        settingsExtras(w, v)
                    }
                }
                if i == 5, ProcessInfo.processInfo.environment["TL_TEST_OPEN_FIRST"] == "1", let v = self.home.hero.first {
                    print("OPEN \(v.title.prefix(40)) hero=\(self.home.hero.count) shelves=\(self.home.shelves.map { "\($0.title):\($0.videos.count)" })"); fflush(stdout)
                    self.open(v)
                }
                if i == 6, let extra = ProcessInfo.processInfo.environment["TL_TEST_JS"] {
                    self.webView.evaluateJavaScript(extra) { r, e in print("TESTJS \(r ?? e ?? "")"); fflush(stdout) }
                }
                if i == Int(ProcessInfo.processInfo.environment["TL_TEST_WINSHOT_AT"] ?? "11"), let out = ProcessInfo.processInfo.environment["TL_TEST_WINSHOT"],
                   let window = self.webView.window?.attachedSheet ?? self.webView.window,
                   let view = window.contentView?.superview ?? window.contentView {
                    // desenha a própria janela para um PNG (funciona mesmo com o Stage Manager)
                    if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                        print("WINSHOT \(Int(view.bounds.width))x\(Int(view.bounds.height))"); fflush(stdout)
                    }
                }
                if i == 2, ProcessInfo.processInfo.environment["TL_TEST_CONTINUE"] != nil, let v = self.home.hero.first {
                    // barra "Continuar a ver" com valores conhecidos (11:28 de 15:30 → 74 %, faltam 5 min)
                    self.continueOffer = LastSession.Saved(id: v.id, title: v.title, channel: v.channel,
                                                           thumb: v.thumbnail?.absoluteString, channelPath: v.channelPath,
                                                           time: 688, duration: 930)
                }
                if i == 4, ProcessInfo.processInfo.environment["TL_TEST_TBDUMP"] != nil,
                   let root = self.webView.window?.contentView?.superview {
                    // mede as vistas da barra (lado direito) para perceber espaços
                    let winH = self.webView.window?.frame.height ?? 800
                    @MainActor func walk(_ v: NSView, _ d: Int) {
                        let f = v.convert(v.bounds, to: nil)
                        if f.minY > winH - 60, f.maxX > 750, f.width < 600, d < 14 {
                            print("TB \(String(repeating: " ", count: d))\(type(of: v)) x=\(Int(f.minX)) w=\(Int(f.width)) h=\(Int(f.height))")
                        }
                        v.subviews.forEach { walk($0, d + 1) }
                    }
                    walk(root, 0)
                    for (n, it) in (self.webView.window?.toolbar?.items ?? []).enumerated() {
                        print("TBI \(n) \(type(of: it)) \(it.itemIdentifier.rawValue.prefix(60)) view=\(it.view.map { "\(type(of: $0)) win=\($0.window != nil) x=\(Int($0.convert($0.bounds, to: nil).minX))" } ?? "nil")")
                    }
                    fflush(stdout)
                }
                if i == 13 {
                    self.webView.takeSnapshot(with: nil) { img, _ in
                        if let img, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                           let png = rep.representation(using: .png, properties: [:]) {
                            try? png.write(to: URL(fileURLWithPath: shot))
                        }
                        print("TEST done"); fflush(stdout)
                    }
                }
            }
        }
    }

    /// Cenários mais pequenos, à parte (a closure principal já é grande demais para o compilador)
    func extraTestSteps(_ i: Int, _ env: [String: String]) {
        // cada tema num ficheiro: Browser+SelfTest{Account,Playback,Cast,UI}.swift
        accountTestSteps(i, env)
        playbackTestSteps(i, env)
        castTestSteps(i, env)
        uiTestSteps(i, env)
        windowTestSteps(i, env)
    }
}
#endif

#if LUMEN_TESTS
extension Optional {
    func asyncMap<T>(_ f: (Wrapped) async -> T) async -> T? { if let v = self { return await f(v) } else { return nil } }
}
#endif
