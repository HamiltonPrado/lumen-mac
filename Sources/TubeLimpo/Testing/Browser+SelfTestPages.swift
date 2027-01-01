#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Páginas: pesquisa, listas, grupos, cartões e sessão.
extension Browser {
    func pageSteps(_ i: Int, _ env: [String: String]) {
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
    }
}
#endif
