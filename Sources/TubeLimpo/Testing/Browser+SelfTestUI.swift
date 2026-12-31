#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Ecrãs e navegação: destinos, cartões, setas, atualização.
extension Browser {
    func uiTestSteps(_ i: Int, _ env: [String: String]) {
        if env["TL_TEST_HEALTH"] == "1" { healthSteps(i); return }
        if let mode = env["TL_TEST_SEARCHSHORTS"], mode == "1" || i < 5 {   // "2": pára com um Short escolhido
            let store = webView.configuration.websiteDataStore
            let state = { (t: String) in
                let p = self.currentKeyPosition(in: self.navigationRows())
                print("SHORTSQ \(t): filtro=\(self.pages.filter.code) vídeos=\(self.pages.videos.count) shorts=\(self.pages.shorts.count) mais=\(self.pages.next != nil) linhas=\(self.navigationRows().map(\.count)) seleção=\(p.map { "\($0.row),\($0.col)" } ?? "-") ecrã Shorts=\(self.shortsMode) \(self.shorts.index + 1)/\(self.shorts.items.count) · scroll=\(Int(self.scrollY))")
            }
            switch i {
            case 1: search("iphone")
            case 3: state("Tudo"); pages.loadNext(store: store)
            case 4:
                state("página 2")
                if case .search(let q)? = nativePage {
                    for _ in 0...searchLayout(q, columns: gridColumns).shortsRow(columns: gridColumns) { moveSelection(dx: 0, dy: 1) }
                    moveSelection(dx: 1, dy: 0)
                }
            case 5: print("SHORTSQ histórico na linha \(searchLayout("iphone", columns: gridColumns).mineRow(columns: gridColumns)), colunas=\(gridColumns)"); state("setas até aos Shorts"); openSelection()
            case 7: state("Enter"); exitShorts()
            case 8: state("voltar"); setSearchFilter(SearchFilter(kind: .shorts))
            case 10: state("só Shorts"); pages.loadNext(store: store)
            case 12: state("só Shorts, página 2"); setSearchFilter(SearchFilter(kind: .shorts, upload: .week))
            case 14: state("Shorts desta semana")
            default: break
            }
            fflush(stdout); return
        }
        if env["TL_TEST_LISTS"] == "1" {   // playlist, Histórico por dias e grupos na barra lateral (só contagens; nada é removido)
            let store = webView.configuration.websiteDataStore
            func state(_ n: String) {
                print("LISTS \(n): vídeos=\(pages.videos.count) mais=\(pages.next != nil) capa=\(pages.playlist?.covers.count ?? 0) autor=\(pages.playlist?.owner.isEmpty == false) canal=\(pages.playlist?.ownerPath != nil) dados=\(pages.playlist?.facts.count ?? 0) linhas=\(navigationRows().prefix(6).map(\.count)) secções=\(pages.sections?.map { "\($0.title):\($0.videos.count)" } ?? []) comCódigo=\(pages.videos.filter { $0.removeToken != nil }.count)")
            }
            switch i {
            case 3: state("playlist pública"); pages.loadNext(store: store)
            case 5: state("playlist pública, página 2"); moveSelection(dx: 0, dy: 1); moveSelection(dx: 0, dy: 1); moveSelection(dx: 0, dy: 1); openSelection()
            case 6: print("LISTS a tocar o 3.º: \(lightVideo?.id == queue.dropFirst(2).first?.id) fila=\(queue.count) a seguir é o 4.º: \(nextVideo?.id == queue.dropFirst(3).first?.id)"); go(.watchLater)
            case 8: state("ver mais tarde"); pages.loadNext(store: store)
            case 10: state("ver mais tarde, página 2"); go(.liked)
            case 12: state("gostos"); pages.loadNext(store: store)
            case 14: state("gostos, página 2"); go(.history)
            case 16: state("histórico"); pages.loadNext(store: store)
            case 18:
                state("histórico, página 2")
                let c = SubscribedChannels.shared
                SubGroups.shared.save(SubGroup(id: "teste-listas", name: "Teste", channels: c.recency.sorted(c.channels, new: c.newAtLoad).prefix(6).map(\.id)))
                if let g = SubGroups.shared.groups.first(where: { $0.id == "teste-listas" }) { openGroup(g) }
            case 20:
                let c = SubscribedChannels.shared, order = c.recency.sorted(c.channels, new: c.newAtLoad)
                print("LISTS grupo aberto=\(pages.group?.id == "teste-listas") à vista=\(pages.visibleVideos.count) · barra: canais=\(order.count) novos no topo=\(order.prefix(8).filter(\.hasNew).count)/8 hoje no topo=\(order.prefix(8).filter { c.recency.newToday($0) > 0 }.count)/8")
                if let g = SubGroups.shared.groups.first(where: { $0.id == "teste-listas" }) { SubGroups.shared.delete(g) }
            default: break
            }
            fflush(stdout); return
        }
        if env["TL_TEST_SIDEGROUP"] == "1" {   // captura da barra com um grupo aberto
            let c = SubscribedChannels.shared
            if i == 1 { c.refresh(store: webView.configuration.websiteDataStore) }
            if i == 3 { SubGroups.shared.save(SubGroup(id: "teste-listas", name: "Teste", channels: c.recency.sorted(c.channels, new: c.newAtLoad).prefix(6).map(\.id))) }
            if i == 4, let g = SubGroups.shared.groups.first(where: { $0.id == "teste-listas" }) { openGroup(g) }
            if (3...7).contains(i) { print("SIDEGROUP \(i): fase=\(pages.phase) canais=\(c.channels.count) no grupo=\(pages.group?.channels.count ?? -1) recebidos=\(pages.videos.count) à vista=\(pages.visibleVideos.count) mais=\(pages.next != nil) a carregar=\(pages.loadingNext) comData=\(pages.videos.filter { VideoAge.hours($0.meta) != nil }.count)") }
            if i == 7 { print("SIDEGROUP à vista=\(pages.visibleVideos.count) secções=\(pages.sections?.map(\.videos.count) ?? [])"); pages.pickGroup(nil, store: webView.configuration.websiteDataStore) }
            if i == 8, let g = SubGroups.shared.groups.first(where: { $0.id == "teste-listas" }) { SubGroups.shared.delete(g); print("SIDEGROUP grupos no fim=\(SubGroups.shared.groups.count)") }
            fflush(stdout); return
        }
        if env["TL_TEST_WLSORT"] == "1" {   // ordenar e filtrar "Ver mais tarde" (só contagens; em teste nada é tirado da conta)
            let store = webView.configuration.websiteDataStore
            func state(_ n: String) {
                let v = pages.listVideos, s = v.compactMap(\.seconds), h = v.compactMap { VideoAge.hours($0.meta) }
                func sorted(_ a: [Double]) -> String { a == a.sorted() ? "crescente" : a == a.sorted(by: >) ? "decrescente" : "-" }
                print("WLSORT \(n): lidos=\(pages.videos.count) à vista=\(v.count) a ler=\(pages.loadingAll) falta=\(pages.next != nil) duração=\(sorted(s.map(Double.init))) \(s.min() ?? 0)…\(s.max() ?? 0)s idade=\(sorted(h)) semDuração=\(v.count - s.count) semData=\(v.count - h.count) vistos=\(v.filter(\.watched).count) linhas=\(navigationRows().count)")
            }
            switch i {
            case 3: state("início"); pages.setListFilter(PlaylistFilter(order: .shortest), store: store)
            case 4: state("a meio")
            case 8: state("mais curtos"); pages.setListFilter(PlaylistFilter(order: .newest, length: .short), store: store)
            case 9: state("novos até 10 min"); pages.setListFilter(PlaylistFilter(order: .oldest, length: .long, unwatched: true), store: store)
            case 10:
                state("antigos, longos, por ver")
                let n = pages.videos.filter(\.watched).count, a = Self.removeWatchedAlert(count: n)
                print("WLSORT aviso: \(a.messageText) | \(a.informativeText) | \(a.buttons.map(\.title)) return=\(a.buttons.map(\.keyEquivalent))")
                if let f = pages.listVideos.first { playFromPlaylist(f); print("WLSORT a tocar: fila=\(queue.count) a seguir é o 2.º: \(nextVideo?.id == queue.dropFirst().first?.id)") }
            case 11: show(.library)
            case 13: print("WLSORT biblioteca: filas=\(pages.shelves.map { "\($0.kind.rawValue):\($0.videos.count)" }) atalhos=\(pages.libraryCounts.map { "\($0.key.rawValue)=\($0.value)" }.sorted())")
            default: break
            }
            fflush(stdout); return
        }
        if env["TL_TEST_PEEK"] == "1" {   // o cartão do canal abre no 1.º vídeo (OpensChannel): fotografa a janela dele
            if i == 3 {
                Task { @MainActor in   // abrir, passar para o cartão, sair
                    let s = ChannelPeekState(), store = webView.configuration.websiteDataStore
                    @MainActor func hover(_ on: Bool) { s.label(on, path: "/@LofiGirl", name: "Lofi Girl", store: store) }
                    hover(true); try? await Task.sleep(for: .seconds(0.3)); hover(false); try? await Task.sleep(for: .seconds(1))
                    print("PEEK de passagem: aberto=\(s.open)")
                    hover(true); try? await Task.sleep(for: .seconds(1)); print("PEEK parado: aberto=\(s.open)")
                    hover(false); s.card(true); try? await Task.sleep(for: .seconds(1)); print("PEEK no cartão: aberto=\(s.open)")
                    s.card(false); try? await Task.sleep(for: .seconds(0.6)); print("PEEK fora: aberto=\(s.open)"); fflush(stdout)
                }
            }
            if i == 7, let out = env["TL_TEST_PEEKSHOT"] {
                let wins = NSApp.windows.filter { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
                print("PEEK janelas=\(wins.count)")
                if let v = wins.first?.contentView?.superview ?? wins.first?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                    print("PEEK \(Int(v.bounds.width))x\(Int(v.bounds.height))")
                }
            }
            fflush(stdout)
        }
        if env["TL_TEST_CARDSTEP"] == "1" {   // ⌘+ e ⌘− ao vivo: colunas e linhas das setas têm de acompanhar
            let steps: [Int: Int] = [4: 1, 5: 1, 6: -1, 7: -1, 8: -1]
            if i == 3 { TestMode.defaults.removeObject(forKey: Pref.cardSize) }
            if let d = steps[i] { stepCardSize(d) }
            if i >= 3, i <= 9 { print("CARDSTEP \(i): \(CardSize.current.rawValue) colunas=\(gridColumns) linha=\(navigationRows().first?.count ?? 0) largura=\(Int(gridWidth))") }
            if i == 9 { TestMode.defaults.removeObject(forKey: Pref.cardSize) }
            fflush(stdout); return
        }
        if env["TL_TEST_TOOLS"] == "1" { toolSteps(i); return }
        if let what = env["TL_TEST_STATS"] { statsSteps(i, what); return }
        if env["TL_TEST_GROUPS"] == "1" { groupSteps(i); return }
        if env["TL_TEST_PAGEMORE"] == "1" {   // "carregar mais" nas páginas pessoais: só contagens
            if i == 3 || i == 5 || i == 7 { print("MAIS vídeos=\(pages.videos.count) únicos=\(Set(pages.videos.map(\.id)).count) há mais=\(pages.next != nil)"); fflush(stdout) }
            if i == 3 || i == 5 { pages.loadNext(store: webView.configuration.websiteDataStore) }
            return
        }
        if env["TL_TEST_SHORTCUTS"] == "1", i == 2 { showShortcuts = true }
        if env["TL_TEST_SESSION"] == "1" {
            // depois de um Mix noutra sessão: o "Continuar" tem de trazer a lista de volta
            switch i {
            case 3:
                if let s = continueOffer {
                    print("SESSION oferta: lista=\(s.list?.items.count ?? 0) faltam=\(s.listRemaining) mix=\(s.list?.isMix ?? false) fila=\(s.userQueue?.count ?? 0)")
                    resumeLastSession()
                } else { print("SESSION sem oferta") }
            case 7, 10:
                print("SESSION fila=\(queue.count) mix=\(queueIsMix) lista=\(queueListId != nil) a tocar=\(lightVideo != nil) t=\(Int(player.time)) · \(mixSubtitle)")
            default: break
            }
            fflush(stdout); return
        }
        if env["TL_TEST_STRESS"] == "1", i >= 3 {
            // a app "à frente" (com TL_TEST_ACTIVE=1) enquanto o Início muda por baixo do carrossel:
            // esconder destaques, recarregar, abrir/fechar perfis e andar com as setas, tudo em poucos segundos.
            // Só mexe no ecrã (home.remove), nunca avisa o YouTube.
            for _ in 0..<5 { home.autoAdvanceHero() }
            switch i {
            case 3, 4, 5:
                if let id = home.hero.last?.id { home.remove(id) }
                print("STRESS i=\(i) destaques=\(home.hero.count) índice=\(home.heroIndex)")
            case 6:
                while let id = home.hero.first?.id { home.remove(id); home.autoAdvanceHero() }
                print("STRESS destaques vazios, tiques sem crash · índice=\(home.heroIndex)")
            case 7:
                home.reset(); home.autoAdvanceHero(); home.showHero(3)
                showProfiles = true
                print("STRESS depois de reset: fase=\(home.phase) destaque=\(home.currentHero?.id ?? "-")")
            case 8:
                showProfiles = false; showHome(forceRefresh: true)
            case 10:
                print("STRESS recarregado: destaques=\(home.hero.count) filas=\(home.shelves.count)")
                moveSelection(dx: 0, dy: 1); moveSelection(dx: 1, dy: 0); moveSelection(dx: 1, dy: 0)
            case 11:
                print("STRESS ok (sem crash) · escolhido=\(keySelection ?? "-")")
            default: break
            }
            fflush(stdout)
        }
        if env["TL_TEST_CRASHPROBE"] == "1", i == 1 {
            // só lê: o relatório de crash mais recente (últimos 30 dias) e o endereço da issue, sem abrir nada
            if let r = CrashReporter.newestReport(since: Date().addingTimeInterval(-30 * 86400)) {
                print("CRASH \(r.appVersion) · \(r.osVersion) · \(r.exception)")
                for f in r.frames.prefix(4) { print("CRASH   \(f)") }
                print("CRASH endereço com \(CrashReporter.issueURL(for: r)?.absoluteString.count ?? 0) carateres")
            } else { print("CRASH nenhum relatório") }
            fflush(stdout)
        }
        if env["TL_TEST_DEMO"] == "1", i <= 1 {
            // só em memória: contas de exemplo sem fotos, para capturas de ecrã sem dados pessoais
            let active = activeAccount?.id ?? Accounts.defaultId
            accounts = [YTAccount(id: active, name: "Conta principal"),
                        YTAccount(id: "test-a", name: "Marta", handle: "@marta"),
                        YTAccount(id: "test-b", name: "Miúdos")]
        }
        if env["TL_TEST_ACCOUNTMENU"] == "1", i == 3 {
            // abre o menu da foto de perfil (à esquerda da pesquisa), diz as linhas e fecha-o ao fim de 8 s; nada é escolhido. Usar com DEMO
            func field(_ v: NSView) -> NSSearchField? { v as? NSSearchField ?? v.subviews.lazy.compactMap(field).first }
            if let f = NSApp.windows.lazy.compactMap({ $0.contentView?.superview }).compactMap(field).first, let w = f.window {
                _ = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { n in
                    guard let m = n.object as? NSMenu else { return }
                    print("MENUCONTA " + m.items.map { $0.isSeparatorItem ? "—" : $0.title }.joined(separator: " | ")
                          + " · \(Int(m.size.width))×\(Int(m.size.height))"); fflush(stdout)
                    let close = Timer(timeInterval: 8, repeats: false) { _ in m.cancelTracking() }
                    RunLoop.main.add(close, forMode: .common)
                }
                let box = f.convert(f.bounds, to: nil)
                let at = NSPoint(x: box.minX - 22, y: box.midY)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        NSApp.postEvent(e, atStart: false)
                    }
                }
            } else { print("MENUCONTA sem barra") }
            fflush(stdout)
        }
        if env["TL_TEST_PROFILES"] == "1", i == 1 {
            // só em memória: perfis de exemplo para ver o ecrã "Quem está a ver?"
            if accounts.count < 3 {
                accounts += [YTAccount(id: "test-a", name: "Marta", handle: "@marta"),
                             YTAccount(id: "test-b", name: "Miúdos")]
            }
            // TL_TEST_PHOTOS=/a.jpg,/b.jpg: fotos de exemplo, uma por perfil
            for (n, path) in (env["TL_TEST_PHOTOS"] ?? "").split(separator: ",").enumerated() where n < accounts.count {
                accounts[n].photo = URL(filePath: String(path)).absoluteString
            }
            showProfiles = true
        }
        if env["TL_TEST_PROFILEKEYS"] == "1", i >= 3, i <= 6, let w = webView.window {
            // com PROFILES: → tem de mudar de perfil sem mexer nos cartões por trás
            if i < 6, let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: w.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 124) {
                NSApp.postEvent(e, atStart: false)
            }
            print("PROFILEKEYS cartão por trás=\(keySelection ?? "-") perfis à vista=\(showProfiles)"); fflush(stdout)
        }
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
            if i == 1 { UserDefaults.standard.setVolatileDomain([Pref.miniPlayer: false], forName: UserDefaults.argumentDomain) }   // só nesta execução: sem mini-leitor, fecha mesmo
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
            if i == 5 { userQueue = []; previousSuggestions = pages.videos; enterCouch(); playerFullscreen = true; say("entrar") }
            if i >= 6, rows.isEmpty, !previousSuggestions.isEmpty {
                let v = previousSuggestions
                home.shelves = [Shelf(kind: .forYou, title: L("Para ti"), videos: v), Shelf(kind: .watchLater, title: L("Ver mais tarde"), videos: v.reversed())]
                home.phase = .loaded
            }
            if i == 6 { for c in (env["TL_TEST_COUCHKEYS"] ?? "124,124,123,124").split(separator: ",").compactMap({ UInt16($0) }) { _ = handleCouchKey(c) }; say("setas") }
            if mode == "1" {
                if i == 7 { _ = handleCouchKey(36); say("Enter abre") }
                if i == 10 { say("a tocar=\(!player.paused)"); _ = handleCouchKey(36); say("Enter pausa=\(player.paused)") }
                if i == 11 { _ = handleCouchKey(53); say("Esc volta às filas") }
                if i == 12 { _ = handleCouchKey(53); playerFullscreen = false; say("Esc sai") }
                if i == 13 { enterCouch(); go(.music); say("ir para outra página sai") }
            }
        }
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
        if env["TL_TEST_CHPATH"] == "1", i == 5 {
            // quantos cartões sabem o endereço do canal (para o nome/avatar abrirem o canal)
            var rows: [(String, [Video])] = [("destaque", home.hero)] + home.shelves.map { ($0.title, $0.videos) }
            if !pages.videos.isEmpty { rows.append(("página", pages.videos)) }
            for (t, v) in rows { print("CHPATH \(t): \(v.filter { $0.channelPath != nil }.count) de \(v.count) · avatar \(v.filter { $0.avatar != nil }.count)") }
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
        if env["TL_TEST_HISTORY"] == "1" {
            // duas pesquisas, um canal e um vídeo; Voltar/Avançar têm de seguir esse caminho
            func here() -> String {
                switch currentPlace {
                case .home?: return "Início"
                case .page(let p, _)?: if case .search(let q) = p { return "pesquisa '\(q)'" }; return "página '\(p.title)'"
                case .video?: return "vídeo"
                case .web?: return "site"
                case nil: return "-"
                }
            }
            func step(_ what: String, _ act: () -> Void) {
                act()
                print("HISTORY \(what) → \(here()) · voltar=\(backPlaces.count) avançar=\(forwardPlaces.count) botões=\(backEnabled ? "◀︎" : "·")\(forwardEnabled ? "▶︎" : "·") caixa='\(query)'")
            }
            if env["TL_TEST_HISTORY3"] == "1" {
                // posição na página: desliza, muda de página, volta — tem de voltar ao mesmo sítio
                func y() -> String { "y=\(Int(scrollY))" }
                switch i {
                case 3: step("pesquisa iphone") { search("iphone") }
                case 5: testScrollY = 1500
                case 6: print("HISTORY deslizou \(y())"); step("pesquisa macbook") { search("macbook") }
                case 7: print("HISTORY página nova \(y())")
                case 8: step("voltar") { goBack() }
                case 9: print("HISTORY depois de voltar \(y())"); step("Início") { showHome() }
                case 10: testScrollY = 900
                case 11: print("HISTORY Início deslizou \(y())"); step("canal") { openChannel("/@MKBHD", name: "MKBHD") }
                case 12: print("HISTORY canal \(y())"); step("voltar") { goBack() }
                case 13: print("HISTORY Início depois de voltar \(y())")
                default: break
                }
                fflush(stdout); return
            }
            if env["TL_TEST_HISTORY2"] == "1" {
                // mini-leitor, Shorts e site completo pelo meio
                switch i {
                case 3: if let v = home.hero.first ?? home.shelves.first?.videos.first { step("abre vídeo") { open(v) } }
                case 5: step("Subscrições") { go(.subscriptions) }
                case 6: step("voltar") { goBack() }; print("HISTORY mini=\(miniPlayer) vídeo=\(lightVideo != nil)")
                case 7: step("voltar") { goBack() }; print("HISTORY mini=\(miniPlayer) vídeo=\(lightVideo != nil)")
                case 8: step("avançar") { goForward() }; print("HISTORY mini=\(miniPlayer) vídeo=\(lightVideo != nil)")
                case 9: step("Shorts") { openShorts() }
                case 10: step("voltar") { goBack() }; print("HISTORY shorts=\(shortsMode) mini=\(miniPlayer)")
                case 11: step("site completo") { openWebPath("/feed/trending") }
                case 12: step("voltar") { goBack() }
                case 13: step("avançar") { goForward() }; print("HISTORY site=\(webView.url?.path() ?? "-") vídeo=\(lightVideo != nil)")
                case 14: step("voltar") { goBack() }; print("HISTORY vídeo=\(lightVideo != nil) mini=\(miniPlayer)")
                default: break
                }
                fflush(stdout); return
            }
            switch i {
            case 3: step("pesquisa iphone") { query = "iphone"; search("iphone") }
            case 4: step("pesquisa macbook") { query = "macbook"; search("macbook") }
            case 5: step("canal") { openChannel("/@MKBHD", name: "MKBHD") }
            case 6:
                step("voltar") { goBack() }
                step("voltar") { goBack() }
            case 7: step("avançar") { goForward() }
            case 8: if let v = pages.videos.first { step("abre vídeo") { open(v) } }
            case 9: step("voltar") { goBack() }
            case 10:
                step("voltar") { goBack() }
                step("voltar") { goBack() }
                step("voltar") { goBack() }
            case 11:
                step("avançar") { goForward() }
                step("pesquisa nova") { search("ipad") }
            default: break
            }
            fflush(stdout)
        }
        if let what = env["TL_TEST_SELECT"] {
            // escolher vários vídeos: 1 = o percurso todo (nada se envia à conta); "ver" = deixa três marcados, para a captura
            // (com sessão a fingir, para se verem os botões todos)
            func say(_ n: String) { print("SELECT \(n): marcados=\(selection.map { "\($0.videos.count)" } ?? "-") fila=\(userQueue.count) a tocar=\(lightVideo != nil)"); fflush(stdout) }
            let list = navigationRows().flatMap { $0 }.filter(VideoSelection.accepts)
            if i == 3 { print("SELECT à vista=\(list.count)") }
            if what == "mini" {   // com o mini-leitor em baixo a barra tem de ficar ao lado dele
                if i >= 2 { home.loggedIn = true }
                if lightVideo == nil, let f = list.first { open(f); return }
                if lightVideo != nil, !nativeVisible { show(.search("synthwave")); return }
                if selection == nil, !list.isEmpty { list.prefix(2).forEach { startSelecting($0) }; say("mini") }
                return
            }
            guard list.count > 5 || i > 4 else { return }
            if what == "ver" {
                if i >= 2 { home.loggedIn = true }
                if i == 3 { for n in [0, 1, 3] { startSelecting(list[n]) }; say("ver") }
                if i == 4, TestMode.flag("SHEET") { saveSelectionToPlaylist() }
                return
            }
            switch i {
            case 3:
                userQueue = []
                startSelecting(); say("começar")
                cardClicked(list[1]) { print("SELECT ERRO abriu") }; cardClicked(list[0]) { print("SELECT ERRO abriu") }; say("dois")
                cardClicked(list[1]) {}; say("tirar um")
                selection?.extend(to: list[4], in: list); say("até ao 5.º")
                let a = Self.removeSelectionAlert(count: 5, title: "X")
                print("SELECT aviso: \(a.messageText) | \(a.informativeText) return=\(a.buttons.map(\.keyEquivalent))")
                home.loggedIn = true; addSelectionToWatchLater(); say("ver mais tarde (simulado)")
                endSelecting(); say("sair")
                cardClicked(list[0]) { print("SELECT clique normal abre") }
                if TestMode.flag("PERSIST") {   // só leitura: em que playlists estão 12 vídeos
                    let ids = list.prefix(12).map(\.id), t0 = Date(), store = webView.configuration.websiteDataStore
                    Task { @MainActor in
                        let o = await AccountAPI.playlists(for: ids, store: store)
                        print("SELECT playlists=\(o?.count ?? -1) para \(ids.count) vídeos em \(String(format: "%.1f", Date().timeIntervalSince(t0))) s"); fflush(stdout)
                    }
                }
            case 4:
                queue = [list[5], list[6]]; mixCursor = list[5].id   // lista de um vídeo já fechado
                startSelecting(list[0]); startSelecting(list[1]); startSelecting(list[2]); queueSelection(); say("tocar três")
                print("SELECT lista antiga esquecida=\(queue.isEmpty) · a seguir é o 2.º=\(nextVideo?.id == list[1].id)")
            case 6: userQueue = []; showHome(); startSelecting(); say("no Início")
            case 7: show(.library); say("mudou de página")
            default: break
            }
            return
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
                    print("KEYNAV \(k) → \(currentKeyPosition(in: rows).map { "\($0.row),\($0.col)" } ?? "-")")
                }
            }
            if i == 5 {
                let rows = navigationRows()
                print("KEYNAV linhas=\(rows.map(\.count)) escolhido=\(keySelection ?? "-") posição=\(currentKeyPosition(in: rows).map { "\($0.row),\($0.col)" } ?? "-")")
            }
            fflush(stdout)
        }
    }
}
#endif
