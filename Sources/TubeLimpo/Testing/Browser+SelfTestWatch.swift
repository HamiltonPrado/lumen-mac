#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Ecrã do vídeo, modo música e modo sofá.
extension Browser {
    func watchSteps(_ i: Int, _ env: [String: String]) {
        if env["TL_TEST_DVR"] == "1" {
            // com o URL de um direto que deixa recuar: tecla ←, uma hora atrás e voltar à emissão ("DVRSTAY=1" fica atrasado)
            let say = { (t: String) in
                self.controlsPing += 1
                print("DVR \(t): direto=\(self.player.live) janela=\(Int(self.player.liveWindow)) atrás=\(self.player.liveBehind) agora=\(self.player.atLive) pausa=\(self.player.paused) à espera=\(self.player.waiting) t=\(self.player.time)"); fflush(stdout)
            }
            switch i {
            case 6: say("início"); seek(by: -60)
            case 8: say("−60 s"); seekLive(behind: 3600)
            case 10: say("uma hora"); if env["TL_TEST_DVRSTAY"] != "1" { goLive() }
            case 12: say("fim")
            default: break
            }
            controlsPing += 1
        }
        if env["TL_TEST_GEAR"] != nil, i == 4 { controlsPing += 1; showVideoSettings = true }   // o valor é a página a abrir
        if env["TL_TEST_GEAR"] == "cliques" {
            // carrega mesmo no painel: Repetir, Velocidade, 1,5× e Mais definições (a contar do canto de cima do painel)
            let pop = NSApp.windows.first { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
            func click(_ x: CGFloat, _ y: CGFloat) {
                guard let pop else { return }
                let at = NSPoint(x: 13 + x, y: pop.frame.height - 13 - y)
                for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: pop.windowNumber,
                                                  context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
                }
            }
            print("GEAR passo \(i): ativa=\(NSApp.isActive) principal=\(webView.window?.isKeyWindow ?? false) aberto=\(showVideoSettings) painel=\(pop.map { "\(Int($0.frame.width))x\(Int($0.frame.height))" } ?? "-") repetir=\(player.loop) velocidade=\(player.rate) janelas=\(NSApp.windows.filter(\.isVisible).count) escuro=\(webView.window?.effectiveAppearance.name.rawValue ?? "-")"); fflush(stdout)
            switch i {
            case 3: NSApp.activate()   // um painel destes fecha-se quando a app não está à frente
            case 8: click(230, 34)     // antes disto, uns segundos parado: não se pode fechar sozinho
            case 9: click(100, 148)
            case 10: click(100, 193)
            case 11: click(100, (pop?.frame.height ?? 0) - 26 - 24)
            default: break
            }
        }
        if env["TL_TEST_REPLAY"] == "1", let w = webView.window {
            // com o URL de uma repetição: o chat gravado tem de acompanhar o tempo, também para trás
            func find(_ v: NSView) -> LiveChatWeb? { (v as? LiveChatWeb) ?? v.subviews.lazy.compactMap(find).first }
            let say = { (t: String) in
                let at = Int(self.player.time)
                w.contentView.flatMap(find)?.evaluateJavaScript("(() => { const l = [...document.querySelectorAll('yt-live-chat-text-message-renderer #timestamp')].map(e => e.textContent); return l.length + ' mensagens, de ' + l[0] + ' a ' + l[l.length - 1] + ' | lista=' + [...document.querySelectorAll('yt-live-chat-item-list-renderer #items > *')].map(e => e.tagName.toLowerCase().replace('yt-live-chat-', '')).slice(0, 4) + ' caixa=' + !!document.querySelector('#item-scroller') + ' falta para o fundo=' + (e => e ? Math.round(e.scrollHeight - e.clientHeight - e.scrollTop) + ' de ' + (e.scrollHeight - e.clientHeight) : '-')(document.querySelector('#item-scroller')) + ' erro=' + (document.querySelector('yt-live-chat-message-renderer #text')?.textContent || '-') + ' escolha=' + [...document.querySelectorAll('yt-live-chat-header-renderer tp-yt-paper-listbox > a')].map(e => e.getAttribute('aria-selected')) })()") { r, _ in
                    print("REPLAY \(t): vídeo=\(PlayerState.clock(Double(at))) \(r as? String ?? "-")"); fflush(stdout)
                }
                if self.chatReplay == nil { print("REPLAY \(t): sem chat"); fflush(stdout) }
            }
            switch i {
            case 5: say("início"); seek(to: 7200)
            case 10: say("2 h"); if env["TL_TEST_REPLAYFS"] == "1" { playerFullscreen = true }
            case 11: seek(to: 3600)
            case 16: say("1 h")
            default: say("passo \(i)")
            }
        }
        if env["TL_TEST_REMIND"] == "1", let v = lightVideo {
            // com o URL de um vídeo marcado: marca e cancela (nos testes nada fica no sistema)
            let r = Reminders.shared
            switch i {
            case 5: print("REMIND começa=\(startsAt.map { "\($0)" } ?? "-") ecrã='\(startsAt.map(Reminders.text) ?? "-")' canal=\(v.channel)"); r.toggle(v, browser: self)
            case 7: print("REMIND marcado=\(r.has(v.id)) lista=\(r.items.count)"); r.refresh()
            case 9: if env["TL_TEST_REMINDSTAY"] != "1" { r.toggle(v, browser: self) }; print("REMIND depois=\(r.has(v.id)) lista=\(r.items.count)")
            default: break
            }
            fflush(stdout)
        }
        if let mode = env["TL_TEST_TRAY"], let w = webView.window {
            // "A seguir" em ecrã inteiro (simulado), só com teclas: "aberta" fica à vista, "1" fecha com Esc, volta a abrir e escolhe o 3.º
            let key = { (c: String, code: UInt16) in
                if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code) { NSApp.postEvent(e, atStart: false) }
            }
            let say = { (t: String) in
                print("TRAY \(t): escolha=\(self.trayChoice.map(String.init) ?? "fechada") de \(self.trayVideos.count) inteiro=\(self.playerFullscreen) vídeo=\(self.lightVideo?.id ?? "-") terceiro=\(self.trayVideos.dropFirst(2).first?.id ?? "-") t=\(Int(self.player.time)) pausa=\(self.player.paused) contagem=\(self.countdown.map(String.init) ?? "-")"); fflush(stdout)
            }
            switch i {
            case 5: key("n", 45)   // na janela não faz nada
            case 6: say("na janela"); playerFullscreen = true
            case 7: key("n", 45)
            case 8: say("N"); key("", 124); key("", 124)
            case 9: say("→ →"); if mode == "1" { key("\u{1b}", 53) }
            case 10 where mode == "1": say("Esc"); key("n", 45); key("", 124); key("", 124)
            case 11 where mode == "1": say("outra vez"); key("\r", 36)
            case 13 where mode == "1":
                say("Enter"); key("n", 45); seek(to: player.duration - 2)
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) { say("acabou com a fila aberta"); self.playerFullscreen = false; say("na janela") }
            default: break
            }
        }
        if let mode = env["TL_TEST_FSCHAT"], let w = webView.window {
            // com o URL de um direto: o chat ao lado em ecrã inteiro (simulado), sem recarregar, e as teclas enquanto se escreve.
            // "esconder" acaba sem chat; não envia nada: a caixa de texto é criada pelo teste
            func find(_ v: NSView) -> LiveChatWeb? { (v as? LiveChatWeb) ?? v.subviews.lazy.compactMap(find).first }
            let chat = w.contentView.flatMap(find)
            let key = { (c: String, code: UInt16) in
                if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: code) { NSApp.postEvent(e, atStart: false) }
            }
            let say = { (t: String) in
                let size = chat.map { "\(Int($0.bounds.width))x\(Int($0.bounds.height))" } ?? "-"
                print("FSCHAT \(t): direto=\(self.isLiveNow) inteiro=\(self.playerFullscreen) chat=\(size) vídeo=\(Int(self.webView.bounds.width))x\(Int(self.webView.bounds.height)) a escrever=\(chat?.typing ?? false) foco=\(w.firstResponder.map { String(describing: type(of: $0)) } ?? "-") principal=\(w.isKeyWindow) pausa=\(self.player.paused)")
                fflush(stdout)
                chat?.evaluateJavaScript("[window.tlMark||0, document.documentElement.hasAttribute('dark'), document.querySelectorAll('yt-live-chat-text-message-renderer').length, (document.getElementById('tlbox')||{}).value||''].join(' ')") { r, _ in
                    print("FSCHAT   marca, escuro, mensagens, texto = \(r as? String ?? "-")"); fflush(stdout)
                }
            }
            switch i {
            case 6: say("janela"); chat?.evaluateJavaScript("window.tlMark = 1", completionHandler: nil); playerFullscreen = true
            case 8 where mode == "teclas":
                if let chat { w.makeFirstResponder(chat) }
                chat?.evaluateJavaScript("var b=document.createElement('input');b.id='tlbox';document.body.prepend(b);b.focus();0", completionHandler: nil)
            case 9 where mode == "teclas": say("na caixa"); key("k", 40)
            case 10 where mode == "teclas": say("k no chat"); key("\u{1b}", 53)
            case 11 where mode == "teclas": say("esc"); key("k", 40)
            case 12 where mode == "teclas": say("k no leitor")
            case 10...13 where mode == "paga": chat?.evaluateJavaScript("document.querySelector('yt-live-chat-paid-message-renderer')?.scrollIntoView({block:'center'}); 0", completionHandler: nil)
            case 9: say("inteiro"); if mode == "esconder" { setLiveChatVisible(false) }
            case 11: say("fim"); if mode == "sair" { playerFullscreen = false }
            case 13 where mode == "sair": say("de volta à janela")
            default: break
            }
        }
        if env["TL_TEST_FLIGHT"] != nil, let w = webView.window {
            // com TL_TEST_URL=page:search:… escolhe um cartão com as teclas, abre-o e volta (o valor é a duração da viagem)
            func key(_ code: UInt16) {
                if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code) { NSApp.postEvent(e, atStart: false) }
            }
            if i == 1 { TestMode.defaults.setVolatileDomain([Pref.miniPlayer: false], forName: UserDefaults.argumentDomain) }   // só nesta execução: sem mini-leitor, fecha mesmo
            if i == 4 || i == 5 { key(i == 4 ? 125 : 124) }
            if i == 6 { print("VOO escolhido=\(keySelection ?? "-")"); key(36) }
            if i == 9 { print("VOO antes de voltar: vídeo=\(lightVideo?.id ?? "-") leitor=\(webView.bounds.size)"); goBack() }
            if i == 11 { print("VOO fim: vídeo=\(lightVideo?.id ?? "-") a voar=\(CardFlight.shared.flight != nil)") }
            fflush(stdout)
        }
        // "cr": com as respostas do primeiro comentário; "cx": abre os comentários e fecha-os na cruz
        if env["TL_TEST_CARDS"] == "cr", i == 7, let c = comments.comments.first(where: { $0.replyCount > 0 }) { comments.toggleReplies(c) }
        if env["TL_TEST_CARDS"] == "cr", i == 9, let c = comments.comments.first(where: { $0.replyCount > 0 }) { belowScrollTarget = c.id }
        if let mode = env["TL_TEST_CARDS"], i == 6 || (i == 8 && mode.hasSuffix("x")), let w = webView.window, let r = CardFlight.shared.playerRect {
            // clique verdadeiro no cartão da descrição ("d") ou dos comentários ("c"); "dx"/"cx" fecham depois na cruz
            NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
            let at = CGPoint(x: r.minX + r.width * (mode.hasPrefix("c") ? 0.75 : 0.25), y: (w.contentView?.bounds.height ?? 0) - r.maxY - 160)
            let close = CGPoint(x: r.maxX - 25, y: (w.contentView?.bounds.height ?? 0) - r.maxY - 46)
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: t, location: i == 8 ? close : at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
            }
        }
        if let mode = env["TL_TEST_BOOST"], let w = webView.window {
            // cliques verdadeiros no meio do vídeo: segurar (2×), largar (volta) e um clique normal (pausa)
            let at = webView.convert(CGPoint(x: webView.bounds.midX, y: webView.bounds.midY), to: nil)
            func mouse(_ t: NSEvent.EventType) {
                if let e = NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1) { NSApp.postEvent(e, atStart: false) }
            }
            let say = { (t: String) in print("BOOST \(t): vel=\(self.player.rate) a segurar=\(self.player.boosting) pausa=\(self.player.paused) t=\(self.player.time)"); fflush(stdout) }
            switch i {   // "ver" fica a segurar, para a captura
            case 6... where mode == "ver": say("a segurar")
            case 4: NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)   // numa janela inativa o primeiro clique só a ativa
            case 5: say("antes, janela ativa=\(w.isKeyWindow) alvo=\(w.contentView?.hitTest(at).map { String(describing: type(of: $0)).prefix(40) } ?? "-") em \(at)"); mouse(.leftMouseDown)
            case 6: say("em baixo")
            case 7: say("em baixo"); mouse(.leftMouseUp)
            case 8: say("largou"); mouse(.leftMouseDown); mouse(.leftMouseUp)
            case 9: say("clique"); mouse(.leftMouseDown); mouse(.leftMouseUp)
            case 10: say("outro clique"); mouse(.leftMouseDown)   // fica em baixo, para a captura
            case 11: say("fim")
            default: break
            }
        }
    }

    func bigModeSteps(_ i: Int, _ env: [String: String]) {
        if let mode = env["TL_TEST_MUSIC"] {
            // com TL_TEST_URL=watch:ID&list=RD…: "ver" pára no modo música; "1" salta para o fim e sai
            let say = { (t: String) in
                print("MUSIC \(t): à vista=\(self.musicShown) lista=\(self.queue.count) n.º=\((self.queue.firstIndex { $0.id == self.lightVideo?.id } ?? -1) + 1) a tocar=\(!self.player.paused) t=\(self.player.time) q=\(self.player.quality) cartão=\(self.upcoming != nil)")
                fflush(stdout)
            }
            if i == 3 { setMusicMode(true); say("ligar") }
            if i == 7, mode == "meio" { seek(to: 100) }   // a letra tem de ir atrás
            if i >= 4, mode == "ver", let f = playerFrame {
                say("\(i)")
                webView.evaluateJavaScript("(document.querySelector('video') || {}).videoHeight", in: f, in: .defaultClient) { r in
                    if case .success(let h) = r { print("MUSIC \(i) altura da imagem=\(h)"); fflush(stdout) }
                }
            }
            if mode == "ver", i == 9 || i == 14 { setMusicMode(i == 14) }
            if mode == "1" {
                if i == 5 { say("antes do fim"); seek(to: player.duration - 2) }
                if i == 8 { say("música seguinte"); setMusicMode(false); say("sair") }
                if i == 9 { setMusicMode(true); showHome(); say("Início (mini-leitor)") }
            }
        }
        if let mode = env["TL_TEST_COUCH"] {
            // usa as teclas verdadeiras do modo; "ver" pára nas filas, com N passos em TL_TEST_COUCHKEYS (ex.: 124,124,125)
            let rows = couchRows
            let say = { (t: String) in
                let r = self.couchRows
                print("COUCH \(t): modo=\(self.couchMode) filas à vista=\(self.couchBrowsing) filas=\(r.map { $0.videos.count }) fila=\(self.couchFocus.row(in: r)) coluna=\(r.isEmpty ? -1 : self.couchFocus.column(of: r[self.couchFocus.row(in: r)])) vídeo=\(self.lightVideo != nil) mini=\(self.miniPlayer) heroRoda=\(self.home.heroVisible)")
                fflush(stdout)
            }
            // sem sessão o Início não tem filas: usam-se os resultados da pesquisa (TL_TEST_URL=page:search:…)
            if i == 1 { home.loadIfNeeded(store: webView.configuration.websiteDataStore) }   // já, para não chegar depois e apagar os simulados
            if i == 5 { userQueue = []; previousSuggestions = pages.videos; enterCouch(); playerFullscreen = true; say("entrar") }
            if i >= 6, rows.isEmpty, !previousSuggestions.isEmpty {
                let v = previousSuggestions
                let pages = stride(from: 21, to: v.count, by: 8).map { Array(v[$0..<min($0 + 8, v.count)]) }
                home.shelves = [Shelf(kind: .continueWatching, title: L("Continuar a ver"), videos: Array(v.prefix(7))),
                                Shelf(kind: .forYou, title: L("Para ti"), videos: Array(v.dropFirst(7).prefix(9))),
                                Shelf(kind: .watchLater, title: L("Ver mais tarde"), videos: Array(v.dropFirst(16).prefix(5)))]
                if mode == "ver" { ResumeStore.save(id: v[2].id, time: 1200, duration: 3000) }   // um vídeo a meio: barra e "faltam X min"
                home.allRows = home.shelves   // senão uma mudança nas definições esvaziava as filas
                // as páginas seguintes saem do resto da pesquisa, com um atraso como o da rede
                home.nextPage = { t, _ in
                    try? await Task.sleep(for: .milliseconds(300))
                    let n = Int(t) ?? 0
                    return pages.indices.contains(n) ? (pages[n], "\(n + 1)") : ([], nil)
                }
                home.startMore([], token: "0", watched: [])
                home.phase = .loaded
            }
            if i == 6 { for c in (env["TL_TEST_COUCHKEYS"] ?? "124,124,123,124").split(separator: ",").compactMap({ UInt16($0) }) { _ = handleCouchKey(c) }; say("setas") }
            if mode == "grelha" {   // descer até ao fundo, abrir, voltar: a grelha cresce e o sítio mantém-se
                if i == 7 { _ = handleCouchKey(125); _ = handleCouchKey(124); _ = handleCouchKey(124) }
                if (8...12).contains(i) { _ = handleCouchKey(125); say("↓ total=\(couchRows.flatMap(\.videos).count) escolhido=\(couchFocus.video(in: couchRows)?.id ?? "-")") }
                if i == 13 { _ = handleCouchKey(36) }
                if i == 15 { _ = handleCouchKey(53); say("voltou total=\(couchRows.flatMap(\.videos).count) escolhido=\(couchFocus.video(in: couchRows)?.id ?? "-")") }
            }
            if mode == "fim" {   // o cartão do fim do vídeo
                if i == 7 { _ = handleCouchKey(36) }
                if i == 13 { showUpcoming(countdown: true) }
                if i == 15 { _ = handleCouchKey(125); print("COUCH fim ↓: fila=\(trayChoice != nil) a contar=\(countdown != nil)"); fflush(stdout) }
            }
            if mode == "fila" {   // pára com "A seguir" aberta, para a captura
                if i == 7 { _ = handleCouchKey(36) }
                if i == 13 { _ = handleCouchKey(125); _ = handleCouchKey(124) }
            }
            if mode == "1" {
                if i == 7 { _ = handleCouchKey(36); say("Enter abre") }
                if i == 10 { say("a tocar=\(!player.paused)"); _ = handleCouchKey(36); say("Enter pausa=\(player.paused)") }
                if i == 11 {
                    let tray = { (t: String) in print("COUCH A SEGUIR \(t): escolhido=\(self.trayChoice ?? -1) de \(self.trayVideos.count) a contar=\(self.countdown != nil)"); fflush(stdout) }
                    let t = player.time, v = player.volume
                    _ = handleCouchKey(124); print("COUCH → avança=\(Int(player.time - t)) volume igual=\(player.volume == v)")
                    _ = handleCouchKey(125); tray("↓")
                    _ = handleCouchKey(124); _ = handleCouchKey(124); tray("→ →")
                    _ = handleCouchKey(126); tray("↑")
                    _ = handleCouchKey(125); _ = handleCouchKey(53); tray("↓ Esc"); print("COUCH continua no vídeo=\(!couchBrowsing)")
                    _ = handleCouchKey(125); _ = handleCouchKey(124)
                    let want = trayVideos.indices.contains(1) ? trayVideos[1].id : ""
                    _ = handleCouchKey(36); print("COUCH Enter abre o escolhido=\(lightVideo?.id == want && !want.isEmpty)"); fflush(stdout)
                }
                if i == 14 { _ = handleCouchKey(53); say("Esc volta às filas") }
                if i == 15 { _ = handleCouchKey(53); playerFullscreen = false; say("Esc sai") }
                if i == 16 { enterCouch(); go(.music); say("ir para outra página sai") }
            }
        }
    }
}
#endif
