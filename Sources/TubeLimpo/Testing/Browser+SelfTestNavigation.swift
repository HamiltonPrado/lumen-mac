#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Navegação: destinos, histórico, escolher vários, setas e atualização.
extension Browser {
    func navigationSteps(_ i: Int, _ env: [String: String]) {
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
            // descarrega, confirma a assinatura e prepara um DMG servido neste Mac (sem trocar a app instalada)
            Task {
                guard let u = TestMode.value("UPDATEURL").flatMap(URL.init(string:)), u.host() == "127.0.0.1", let version = TestMode.value("UPDATEVERSION") else { return }
                do {
                    let staged = try await UpdateChecker.download(u, signature: u.appendingPathExtension("sig"), expecting: version) { print("UPDATE passo: \($0)") }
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
