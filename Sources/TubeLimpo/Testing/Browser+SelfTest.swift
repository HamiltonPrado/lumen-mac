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
                  !!document.querySelector('.ad-showing') + ' erro=' + (e ? e.innerText.slice(0, 50) : '-') }); }, 2500);
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: .defaultClient))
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
            openWatch(id: String(test.dropFirst(6)), playlistId: nil)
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let w = self?.webView.window else { return }
            // TL_TEST_WINSIZE=900x600: muda o tamanho da janela (como arrastar a borda)
            if let sz = ProcessInfo.processInfo.environment["TL_TEST_WINSIZE"]?.split(separator: "x").compactMap({ Double($0) }), sz.count == 2 {
                w.setContentSize(NSSize(width: sz[0], height: sz[1]))
            }
            w.ignoresMouseEvents = true
            w.orderBack(nil)
            // só em teste: continuar a desenhar a página mesmo com a janela tapada
            let sel = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
            if let wv = self?.webView, let m = class_getInstanceMethod(type(of: wv), sel) {
                typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
                unsafeBitCast(method_getImplementation(m), to: Setter.self)(wv, sel, false)
            }
        }
        for i in 0..<14 {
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
                if env["TL_TEST_MIX"] == "1" {
                    let state = { (tag: String) in
                        let v = self.lightVideo
                        print("MIX \(tag): '\(v?.title.prefix(40) ?? "-")' canal='\(v?.channel ?? "-")' link=\(v?.channelPath ?? "-") avatar=\(v?.avatar != nil) artistas=\(self.comments.info.collaborators.map { "\($0.name)→\($0.path)" }) | fila=\(self.queue.count) '\(self.queueTitle.prefix(40))' posição=\((self.queue.firstIndex { $0.id == v?.id }).map { String($0 + 1) } ?? "-") | a seguir: " + self.upNext(excluding: v?.id ?? "").prefix(2).map { String($0.title.prefix(28)) }.joined(separator: " | "))
                        fflush(stdout)
                    }
                    if i == 4 {
                        let all = self.home.hero + self.home.shelves.flatMap(\.videos)
                        if let m = all.first(where: { $0.playlistId?.hasPrefix("RD") == true }) {
                            print("MIX a abrir: '\(m.title.prefix(45))' (\(m.channel.prefix(30)))"); self.open(m)
                        } else { print("MIX nenhum Mix no Início") }
                    }
                    if i == 7 { state("depois de abrir") }
                    if i == 8, self.player.duration > 5 { self.seek(to: self.player.duration - 2); print("MIX a saltar para o fim") }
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
                if env["TL_TEST_CC"] == "1", self.lightVideo != nil {
                    if i == 8 { let c = self.player.captionTracks.first?.code ?? ""; print("CMD captions \(c)"); self.setCaptions(c) }
                    if i == 7 || i == 11 { print("CC tracks=\(self.player.captionTracks.map(\.code)) atual='\(self.player.caption)'") }
                    if i == 12 { self.copyLink(); print("TOAST \(self.toast ?? "-")") }
                    fflush(stdout)
                }
                if env["TL_TEST_SETTINGS"] == "1" {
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
                   let view = self.webView.window?.contentView?.superview ?? self.webView.window?.contentView {
                    // desenha a própria janela para um PNG (funciona mesmo com o Stage Manager)
                    if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                        print("WINSHOT \(Int(view.bounds.width))x\(Int(view.bounds.height))"); fflush(stdout)
                    }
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
        if env["TL_TEST_DESTS"] == "1" {
            // percorre todos os destinos da barra/menus e diz o que apareceu
            let all = Destination.allCases
            if i > 0, i - 1 < all.count {
                let d = all[i - 1]
                let what: String
                if showingHome { what = "Início nativo hero=\(home.hero.count)" }
                else if let p = nativePage {
                    what = "nativa '\(p.title)' fase=\(pages.phase) vídeos=\(pages.videos.count) filas=\(pages.shelves.count) canal=\(pages.channel?.title ?? "-")"
                } else { what = "site \(webView.url?.absoluteString ?? "-") título='\(title)'" }
                print("DEST \(d.title) [\(d.path)] → \(what)"); fflush(stdout)
            }
            if i < all.count { go(all[i]) }
        }
        if let vid = env["TL_TEST_ACCOUNTPROBE"], i == 2 {
            // grava a resposta de /next com sessão (para ver onde estão gosto e subscrição)
            let out = env["TL_TEST_PROBE_OUT"] ?? "/tmp/next.json"
            Task { @MainActor in
                let d = try? await HomeFeed.signedPOST("next", body: ["videoId": vid], store: self.webView.configuration.websiteDataStore)
                try? d?.write(to: URL(fileURLWithPath: out))
                print("PROBE \(d?.count ?? -1) bytes"); fflush(stdout)
            }
        }
        if env["TL_TEST_QUEUE"] == "1" {
            // fila: abre um vídeo, junta dois (um "a seguir", outro no fim) e avança
            let pool = home.hero + home.shelves.flatMap(\.videos).filter { $0.playlistId == nil }
            let cur = { "'\(self.lightVideo?.title.prefix(24) ?? "-")' fila=\(self.userQueue.map { String($0.title.prefix(14)) }) seguinte='\(self.nextVideo?.title.prefix(20) ?? "-")'" }
            if i == 2, pool.count > 3 { open(pool[0]); print("QUEUE a abrir \(pool[0].title.prefix(24))") }
            if i == 4, pool.count > 3 {
                addToQueue(pool[1]); playNextInQueue(pool[2]); addToQueue(pool[1])
                print("QUEUE juntei [\(pool[2].title.prefix(14))] a seguir e [\(pool[1].title.prefix(14))] no fim → \(cur()) aviso=\(toast ?? "-")")
            }
            if i == 5 { playNext(); print("QUEUE Seguinte →") }
            if i == 7 { print("QUEUE agora \(cur())"); playNext() }
            if i == 9 { print("QUEUE agora \(cur())") }
            fflush(stdout)
        }
        if env["TL_TEST_ACCOUNT"] == "1", i == 6 {
            let s = actions.state
            print("ACCOUNT vídeo=\(lightVideo?.id ?? "-") sessão=\(s?.loggedIn ?? false) gosto=\(s?.liked ?? false) contagem='\(s?.likeCount ?? "-")' canal=\(s?.channelId ?? "-") subscrito=\(s?.subscribed ?? false) params=\(s?.likeParams != nil)/\(s?.subscribeParams != nil)/\(s?.unsubscribeParams != nil)")
            fflush(stdout)
        }
        if env["TL_TEST_SB"] == "1" {
            // SponsorBlock: põe o vídeo 4 s antes da primeira parte e vê se salta sozinho
            let segs = player.segments.map { "\($0.category.rawValue) \(Int($0.start))–\(Int($0.end))" }
            if i == 4, let s = player.segments.first { seek(to: max(0, s.start - 4)); print("SB a pôr em \(Int(s.start - 4)) s (partes: \(segs))") }
            if (5...9).contains(i) { print("SB i=\(i) t=\(Int(player.time)) aviso=\(toast ?? "-") saltadas=\(skippedSegments.count)") }
            if i == 9, let s = player.segments.first { seek(to: s.start + 1); print("SB voltei para dentro da parte (já saltada: não deve saltar outra vez)") }
            if i == 10 { controlsPing += 1 }
            if i == 11 { print("SB i=11 t=\(Int(player.time)) (deve estar dentro da parte)") }
            fflush(stdout)
        }
        if let vid = env["TL_TEST_WL"], i == 3 {
            // guarda e tira logo a seguir (fica tudo como estava); não mexe se o vídeo já lá estava
            let store = webView.configuration.websiteDataStore
            Task { @MainActor in
                let (cookie, _) = await HomeFeed.cookieHeader(from: store)
                let before = (try? await HomeFeed.fetch(path: "/playlist?list=WL", cookie: cookie)) ?? []
                guard !before.contains(where: { $0.id == vid }) else { print("WL já estava na lista: não mexo"); fflush(stdout); return }
                let added = await AccountAPI.setWatchLater(true, videoId: vid, store: store)
                let mid = (try? await HomeFeed.fetch(path: "/playlist?list=WL", cookie: cookie)) ?? []
                let removed = await AccountAPI.setWatchLater(false, videoId: vid, store: store)
                let after = (try? await HomeFeed.fetch(path: "/playlist?list=WL", cookie: cookie)) ?? []
                print("WL antes=\(before.count) guardar=\(added) na lista=\(mid.contains { $0.id == vid }) tirar=\(removed) depois=\(after.count) lá=\(after.contains { $0.id == vid })")
                fflush(stdout)
            }
        }
        if let spec = env["TL_TEST_APIPROBE"], i == 2 {
            // "endpoint|{json}": faz o pedido com sessão e grava a resposta (só para pedidos de leitura!)
            let parts = spec.split(separator: "|", maxSplits: 1).map(String.init)
            let body = (parts.count > 1 ? (try? JSONSerialization.jsonObject(with: Data(parts[1].utf8))) as? [String: Any] : nil) ?? [:]
            let out = env["TL_TEST_PROBE_OUT"] ?? "/tmp/probe.json"
            Task { @MainActor in
                let d = try? await HomeFeed.signedPOST(parts[0], body: body, store: self.webView.configuration.websiteDataStore)
                try? d?.write(to: URL(fileURLWithPath: out))
                print("APIPROBE \(parts[0]) \(d?.count ?? -1) bytes"); fflush(stdout)
            }
        }
        if env["TL_TEST_NEWSTUFF"] == "1" {
            // filtros, bloqueio, só áudio, playlists e avisos (sem mexer na conta)
            switch i {
            case 2: search("rick astley")
            case 3:
                setSearchFilter(SearchFilter(kind: .videos, upload: .week, length: .any))
                print("NEW filtro sp=\(pages.filter.sp ?? "-") caminho=\(pages.filter.resultsPath("x"))")
            case 5:
                print("NEW pesquisa filtrada: \(pages.videos.count) vídeos · 1.º: \(pages.videos.first.map { "\($0.title.prefix(30)) [\($0.meta)]" } ?? "-")")
                setSearchFilter(SearchFilter(kind: .channels))
            case 7:
                print("NEW só canais: \(pages.channels.count) canais, \(pages.videos.count) vídeos")
                if let v = home.hero.first {
                    let before = home.hero.count
                    blockChannel(of: v)
                    print("NEW bloqueei '\(v.channel)': destaque \(before)→\(home.hero.count), bloqueado=\(ChannelBlocklist.shared.isBlocked(v))")
                    if let e = ChannelBlocklist.shared.entries.last { ChannelBlocklist.shared.unblock(e) }
                }
                NewVideoNotifier.shared.dryRun(store: webView.configuration.websiteDataStore)
            case 8:
                if let v = home.hero.first {
                    Task { @MainActor in
                        let o = await AccountAPI.playlists(for: v.id, store: self.webView.configuration.websiteDataStore) ?? []
                        print("NEW playlists=\(o.count): " + o.prefix(5).map { "\($0.title)\($0.contains ? "✓" : "")" }.joined(separator: ", ")); fflush(stdout)
                    }
                }
            default: break
            }
            fflush(stdout)
        }
        if env["TL_TEST_AUDIO"] == "1" {
            if i == 4 { toggleAudioOnly(); print("AUDIO ligado: qualidade=\(player.quality) (lista: \(player.qualities))") }
            if i == 7 { print("AUDIO depois: qualidade=\(player.quality) só áudio=\(audioOnly) a tocar=\(!player.paused) t=\(Int(player.time))") }
            if i == 9 { toggleAudioOnly(); print("AUDIO desligado") }
            if i == 12 { print("AUDIO no fim: qualidade=\(player.quality)") }
            fflush(stdout)
        }
        if let path = env["TL_TEST_PAGEPROBE"], i == 2 {
            // grava o ytInitialData de uma página (com sessão), para estudar a estrutura
            let out = env["TL_TEST_PROBE_OUT"] ?? "/tmp/page.json"
            Task { @MainActor in
                let (cookie, _) = await HomeFeed.cookieHeader(from: self.webView.configuration.websiteDataStore)
                let root = try? await HomeFeed.fetchRoot(path: path, cookie: cookie)
                if let root, let d = try? JSONSerialization.data(withJSONObject: root) { try? d.write(to: URL(fileURLWithPath: out)) }
                print("PAGEPROBE \(path) ok=\(root != nil)"); fflush(stdout)
            }
        }
        if env["TL_TEST_COMMENTPROBE"] != nil, i == 7 {
            // grava a 1.ª página de comentários pedida COM sessão (só leitura), para ver os parâmetros de publicar
            let out = env["TL_TEST_PROBE_OUT"] ?? "/tmp/comments.json"
            Task { @MainActor in
                guard let t = self.comments.currentSortToken else { print("COMMENTPROBE sem token"); fflush(stdout); return }
                let d = try? await HomeFeed.signedPOST("next", body: ["continuation": t], store: self.webView.configuration.websiteDataStore)
                try? d?.write(to: URL(fileURLWithPath: out))
                print("COMMENTPROBE \(d?.count ?? -1) bytes"); fflush(stdout)
            }
        }
        if env["TL_TEST_ROUND3"] == "1" {
            // histórico, comentários, filas do Início: só leitura (não publica, não remove, não pausa)
            let store = webView.configuration.websiteDataStore
            if i == 3 {
                Task { @MainActor in
                    let c = await AccountAPI.historyControls(store: store)
                    print("R3 histórico: pausado=\(c.map { String($0.paused) } ?? "-") botão='\(c?.label ?? "-")' tokens=\(c?.removeTokens.count ?? 0) token-pausa=\(!(c?.toggleToken.isEmpty ?? true))"); fflush(stdout)
                }
                print("R3 filas do Início: \(HomeModel.shelfLayout().map { ($0.visible ? "" : "-") + $0.kind.rawValue }) → no ecrã: \(home.shelves.map(\.kind.rawValue))")
            }
            if i == 6 { comments.preparePosting(store: store) }
            if i == 9 {
                let p = comments.posting
                let ids = Set(comments.comments.map(\.id))
                let mapped = p?.replyParams.keys.filter { ids.contains($0) }.count ?? 0
                print("R3 comentar: pode=\(p?.createParams != nil) respostas=\(p?.replyParams.count ?? 0) (ligadas a comentários no ecrã: \(mapped) de \(comments.comments.count))")
            }
            if i == 10 { print("R3 continuar: oferta=\(continueOffer.map { "\($0.title.prefix(30)) @\(Int($0.time))" } ?? "-")") }
            fflush(stdout)
        }
        if let pos = env["TL_TEST_HOVER"].flatMap(Double.init), i == 8 { testScrubHover = pos; controlsPing += 1 }
        if env["TL_TEST_STORYBOARD"] == "1", i == 6 {
            guard let sb = player.storyboard else { print("SB-PREVIEW sem miniaturas (direto=\(player.live))"); fflush(stdout); return }
            for t in [5.0, player.duration / 2, max(0, player.duration - 3)] {
                guard let f = sb.frame(at: t) else { continue }
                Task { @MainActor in
                    let img = await ImageLoader.shared.image(f.url, maxPixel: 2000)
                    let px = img?.representations.first.map { "\($0.pixelsWide)x\($0.pixelsHigh)" } ?? "falhou"
                    print("SB-PREVIEW t=\(Int(t)) folha=\(f.url.lastPathComponent) col=\(f.col) lin=\(f.row) imagem=\(px) (esperado \(sb.width * sb.cols)x\(sb.height * sb.rows))")
                    fflush(stdout)
                }
            }
            print("SB-PREVIEW nível=\(sb.level) \(sb.width)x\(sb.height) \(sb.cols)x\(sb.rows) a cada \(sb.intervalMs) ms, \(sb.count) fotogramas")
            fflush(stdout)
        }
        if env["TL_TEST_RESUME2"] == "1" {
            // A: um vídeo de "Continuar a ver" (progresso do YouTube) · B: um vídeo de 4–10 min, salta para 1:40
            if i == 3 {
                if let v = home.shelves.first(where: { $0.kind == .continueWatching })?.videos.first(where: { ($0.progress ?? 0) > 0.05 && ($0.progress ?? 1) < 0.9 }) {
                    print("RESUME2 A abrir '\(v.title.prefix(30))' (\(v.channel)) progresso YouTube=\(Int((v.progress ?? 0) * 100))% [\(v.badge ?? "")]")
                    open(v)
                } else { print("RESUME2 A: nada em Continuar a ver") }
            }
            if i == 7 { print("RESUME2 A agora t=\(Int(player.time)) de \(Int(player.duration)) aviso=\(resumedFrom.map { String(Int($0)) } ?? "-")") }
            if i == 8 {
                func secs(_ b: String?) -> Int { (b ?? "").split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 } }
                let pool = home.hero + home.shelves.filter { $0.kind == .forYou || $0.kind == .subscriptions }.flatMap(\.videos)
                if let v = pool.first(where: { $0.playlistId == nil && (300...590).contains(secs($0.badge)) && !ResumeStore.isMusicChannel($0.channel) }) {
                    print("RESUME2 B abrir id=\(v.id) '\(v.title.prefix(30))' [\(v.badge ?? "")]"); open(v)
                }
            }
            if i == 11 { seek(to: 100); print("RESUME2 B saltei para 1:40") }
            fflush(stdout)
        }
        if env["TL_TEST_CHPATH"] == "1", i == 5 {
            // quantos cartões sabem o endereço do canal (para o nome/avatar abrirem o canal)
            var rows: [(String, [Video])] = [("destaque", home.hero)] + home.shelves.map { ($0.title, $0.videos) }
            if !pages.videos.isEmpty { rows.append(("página", pages.videos)) }
            for (t, v) in rows { print("CHPATH \(t): \(v.filter { $0.channelPath != nil }.count) de \(v.count) · avatar \(v.filter { $0.avatar != nil }.count)") }
            fflush(stdout)
        }
        if env["TL_TEST_CAST"] == "1", [4, 8, 12].contains(i) {
            print("CAST i=\(i) airplay disponível=\(player.airplayAvailable) na TV=\(player.airplayActive)"); fflush(stdout)
        }
        if env["TL_TEST_CASTUI"] == "1" {
            // painel e capa "na TV" só no ecrã: não se liga a nenhuma TV
            if i == 4 {
                Task { @MainActor in
                    let bad = await LoungeAPI.pair(code: "000000000000")
                    let tok = await LoungeAPI.loungeToken(screenId: "naoexiste123")
                    print("CASTUI código falso → \(bad == nil ? "recusado (bem)" : "aceite?!") · token falso → \(tok == nil ? "nenhum (bem)" : "?!")"); fflush(stdout)
                }
                controlsPing += 1; testScrubHover = 0.3; showCastPanel = true
            }
            if i == 7, let w = NSApp.windows.first(where: { String(describing: type(of: $0)).contains("Popover") && $0.isVisible }),
               let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: env["TL_TEST_CAST_SHOT"] ?? "/tmp/cast.png"))
                print("CASTUI painel \(Int(v.bounds.width))x\(Int(v.bounds.height)) alvos=\(castTargets.count) a procurar=\(scanningTV)"); fflush(stdout)
            }
            if i == 8 { showCastPanel = false; testScrubHover = nil; castingTo = CastScreen(name: "TV da sala", screenId: "teste", appURL: nil) }
        }
        if env["TL_TEST_DIAL"] == "1", i == 2 {
            // só procura e lê o estado (não abre nada na TV, não se liga a ela)
            Task { @MainActor in
                let t = Date()
                let found = await DIALDiscovery.scan()
                print("DIAL erro=\(DIALDiscovery.lastError)")
                for l in await DIALDiscovery.debugDescribeAll() { print("DIAL> \(l)") }
                let all = await Task.detached { DIALDiscovery.debugSearchAll() }.value
                print("DIAL procura geral: \(all.count) respostas")
                for r in Set(all) { print("DIAL   \(r.prefix(200))") }
                print("DIAL \(found.count) aparelho(s) em \(Int(Date().timeIntervalSince(t) * 1000)) ms: " +
                      found.map { "\($0.name) [youtube=\($0.appURL != nil) screenId=\($0.screenId != nil)]" }.joined(separator: " | "))
                for s in found { if let id = s.screenId {
                    let tok = await LoungeAPI.loungeToken(screenId: id)
                    print("DIAL token para \(s.name): \(tok != nil)")
                } }
                fflush(stdout)
            }
        }
        if env["TL_TEST_FOCUS"] == "1", [3, 6, 9].contains(i) {
            // quem tem o teclado? (se for uma caixa de texto, os atalhos do leitor não funcionam)
            let w = webView.window
            let fr = w?.firstResponder
            var desc = fr.map { String(describing: type(of: $0)) } ?? "nil"
            if let tv = fr as? NSTextView { desc += " (a editar: '\(tv.string.prefix(20))', delegado=\(tv.delegate.map { String(describing: type(of: $0)) } ?? "-"))" }
            print("FOCUS i=\(i) janela-chave=\(w?.isKeyWindow ?? false) primeiro=\(desc)"); fflush(stdout)
        }
        if env["TL_TEST_FOCUSFLOW"] == "1" {
            // pesquisar (o campo fica com o teclado) e abrir um vídeo da pesquisa, como uma pessoa faria
            if i == 2 { focusSearch = true; query = "rick astley" }
            if i == 3 { print("FLOW a escrever na pesquisa: primeiro=\(String(describing: webView.window?.firstResponder.map { type(of: $0) }))"); search(query) }
            if i == 6, let v = pages.videos.first { open(v) }
            if [7, 9].contains(i) {
                let fr = webView.window?.firstResponder
                print("FLOW i=\(i) no vídeo: primeiro=\(fr.map { String(describing: type(of: $0)) } ?? "nil") → atalhos \(fr is NSTextView ? "BLOQUEADOS" : "ativos")")
            }
            fflush(stdout)
        }
        if env["TL_TEST_SAVEDTV"] == "1", i == 2 {
            // TVs guardadas: o YouTube ainda dá acesso sem código? (não se liga à TV)
            Task { @MainActor in
                for s in self.savedTVs {
                    let tok = await s.screenId.asyncMap { await LoungeAPI.loungeToken(screenId: $0) } ?? nil
                    print("SAVEDTV \(s.name): acesso sem código \(tok != nil ? "ok" : "FALHOU")")
                }
                if self.savedTVs.isEmpty { print("SAVEDTV nenhuma") }
                fflush(stdout)
            }
        }
        if env["TL_TEST_HOMEPICK"] == "1", i == 6 {
            print("PICK destaque: " + home.hero.map { "\($0.id)" }.joined(separator: " "))
            let fy = home.shelves.first { $0.kind == .forYou }?.videos ?? []
            print("PICK para-ti(\(fy.count)) 8 primeiros: " + fy.prefix(8).map(\.id).joined(separator: " "))
            var per: [String: Int] = [:]; fy.forEach { per[$0.channel, default: 0] += 1 }
            let all = home.hero + fy
            print("PICK com 'Sem interesse': \(all.filter { $0.notInterestedToken != nil }.count) de \(all.count) · com 'Não recomendar canal': \(all.filter { $0.dontRecommendChannelToken != nil }.count)")
            print("PICK canal mais repetido em Para ti: \(per.values.max() ?? 0)× · canais no destaque: \(Set(home.hero.map(\.channel)).count) de \(home.hero.count)")
            fflush(stdout)
        }
        if env["TL_TEST_UPDATEDL"] == "1", i == 2 {
            // descarrega e prepara a 3.1 do GitHub, como na atualização (sem trocar a app instalada)
            Task {
                let u = URL(string: "https://github.com/HamiltonPrado/lumen-mac/releases/download/v3.1/Lumen-3.1.dmg")!
                do {
                    let staged = try await UpdateChecker.download(u, expecting: "3.1") { print("UPDATE passo: \($0)") }
                    let v = NSDictionary(contentsOf: staged.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] ?? "?"
                    let q = (try? UpdateChecker.run("/usr/bin/xattr", ["-p", "com.apple.quarantine", staged.path])) ?? "sem quarentena"
                    print("UPDATE preparada: \(staged.lastPathComponent) versão \(v) · \(q.isEmpty ? "sem quarentena" : q)")
                    try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
                } catch { print("UPDATE falhou: \(error.localizedDescription)") }
                fflush(stdout)
            }
        }
        if let q = env["TL_TEST_HISTSEARCH"] {
            if i == 4 { print("HIST antes: \(pages.videos.count) vídeos"); pages.searchHistory(q, store: webView.configuration.websiteDataStore) }
            if i == 7 { print("HIST '\(q)': \(pages.videos.count) vídeos · " + pages.videos.prefix(4).map { String($0.title.prefix(30)) }.joined(separator: " | ")) }
            fflush(stdout)
        }
        if env["TL_TEST_PLAYLIST"] == "1" {
            // abre a 1.ª das tuas playlists (só leitura) e vê a página nativa
            if i == 4, let p = pages.videos.first(where: { $0.playlistId?.hasPrefix("PL") == true }) { print("PLAYLIST a abrir '\(p.title)'"); open(p) }
            if i == 7 {
                print("PLAYLIST página='\(nativePage?.title ?? "-")' id=\(nativePage?.playlistId ?? "-") vídeos=\(pages.videos.count) com posição=\(pages.videos.filter { $0.setVideoId != nil }.count) a tocar=\(lightVideo != nil)")
                playList(pages.videos, title: nativePage?.title ?? "", listId: nativePage?.playlistId, shuffle: true)
            }
            if i == 10 { print("PLAYLIST baralhada: a tocar '\(lightVideo?.title.prefix(30) ?? "-")' fila=\(queue.count) '\(queueTitle)' seguinte='\(nextVideo?.title.prefix(25) ?? "-")'") }
            fflush(stdout)
        }
        if env["TL_TEST_KEYNAV"] == "1" {
            func key(_ code: UInt16) {
                if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code) {
                    _ = handleNavigationKey(e)
                }
            }
            if i == 4 {
                for (n, k) in [(125, "↓"), (125, "↓"), (124, "→"), (124, "→"), (124, "→")] {
                    key(UInt16(n))
                    let rows = navigationRows()
                    print("KEYNAV \(k) → \(keySelection.flatMap { rows.position(of: $0) }.map { "\($0.row),\($0.col)" } ?? "-")")
                }
            }
            if i == 5 {
                let rows = navigationRows()
                print("KEYNAV linhas=\(rows.map(\.count)) escolhido=\(keySelection ?? "-") posição=\(keySelection.flatMap { rows.position(of: $0) }.map { "\($0.row),\($0.col)" } ?? "-")")
            }
            fflush(stdout)
        }
        if env["TL_TEST_ACCOUNTS"] == "1" {
            // junta uma conta de teste (cofre vazio), muda para ela, volta à principal e apaga-a
            if i == 2 { refreshActiveAccountInfo() }
            if i == 4 {
                print("CONTAS antes: " + accounts.map { "\($0.name)\($0.id == activeAccountId ? "*" : "")" }.joined(separator: ", "))
                let a = Accounts.add(); accounts = Accounts.list; switchAccount(to: a.id)
            }
            if i == 8 { print("CONTAS na nova: sessão=\(home.loggedIn) destaque=\(home.hero.count) fase=\(home.phase)"); switchAccount(to: Accounts.defaultId) }
            if i == 12 {
                print("CONTAS de volta à principal: sessão=\(home.loggedIn) destaque=\(home.hero.count)")
                for a in accounts where a.id != Accounts.defaultId { Task { await Accounts.remove(a.id); print("CONTAS conta de teste apagada"); fflush(stdout) } }
            }
            fflush(stdout)
        }
        if env["TL_TEST_PIP"] == "1", i == 5 {
            print("PIP pedido frame=\(playerFrame?.request.url?.host() ?? "nil")"); fflush(stdout)
            pictureInPicture()
            if let f = playerFrame {
                webView.callAsyncJavaScript("""
                  const v = document.querySelector('video');
                  const r = { suporta: v.webkitSupportsPresentationMode('picture-in-picture'), pipEnabled: document.pictureInPictureEnabled, disable: v.disablePictureInPicture };
                  try { await v.requestPictureInPicture(); r.req = 'ok'; } catch (e) { r.req = String(e); }
                  r.modo = v.webkitPresentationMode; return JSON.stringify(r);
                """, arguments: [:], in: f, in: .page) { res in print("PIP resultado \(res)"); fflush(stdout) }
            }
        }
        if env["TL_TEST_PIP"] == "1", i == 7 {
            if let f = playerFrame { webView.evaluateJavaScript("document.querySelector('video').webkitPresentationMode", in: f, in: .page) { r in print("PIP modo depois \(r)"); fflush(stdout) } }
        }
    }
}
#endif

#if LUMEN_TESTS
extension Optional {
    func asyncMap<T>(_ f: (Wrapped) async -> T) async -> T? { if let v = self { return await f(v) } else { return nil } }
}
#endif
