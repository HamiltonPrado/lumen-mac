#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Conta e biblioteca: estado da conta, Ver mais tarde, playlists, histórico, comentários, Início (só leitura salvo indicação).
extension Browser {
    func accountTestSteps(_ i: Int, _ env: [String: String]) {
        if env["TL_TEST_SHORTSPROBE"] == "1", i == 2 {
            // só lê: onde vêm os Shorts e com que forma
            let store = webView.configuration.websiteDataStore
            Task {
                let (cookie, _) = await HomeFeed.cookieHeader(from: store)
                for path in ["/", "/feed/subscriptions", "/results?search_query=gatos&sp=EgIQCQ%3D%3D", "/@RickAstleyYT/shorts"] {
                    guard let root = try? await HomeFeed.fetchRoot(path: path, cookie: cookie) else { print("SHORTS \(path) sem dados"); continue }
                    let a = J.all("shortsLockupViewModel", in: root), b = J.all("reelItemRenderer", in: root)
                    print("SHORTS \(path): lockup=\(a.count) reelItem=\(b.count)")
                    if let f = a.first, let d = try? JSONSerialization.data(withJSONObject: f), let s = String(data: d, encoding: .utf8) {
                        print("SHORTS exemplo: " + String(s.prefix(1800)))
                    }
                }
                fflush(stdout)
            }
        }
        if env["TL_TEST_GPHOTO"] == "1", i == 2 {
            // só lê: a foto da conta Google com sessão (não guarda nada)
            let store = webView.configuration.websiteDataStore
            Task {
                let p = await Accounts.googlePhoto(store: store); print("GPHOTO \(p.map { String($0.prefix(40)) + "…" + String($0.suffix(10)) } ?? "nenhuma")")
                if let p, let u = URL(string: p), let (d, r) = try? await URLSession.shared.data(from: u) {
                    let img = NSImage(data: d)
                    print("GPHOTO imagem http=\((r as? HTTPURLResponse)?.statusCode ?? 0) \(Int(img?.size.width ?? 0))x\(Int(img?.size.height ?? 0)) partes=\(u.pathComponents.count)")
                }
                fflush(stdout)
            }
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
        if env["TL_TEST_ACCOUNT"] == "1", i == 6 {
            let s = actions.state
            print("ACCOUNT vídeo=\(lightVideo?.id ?? "-") sessão=\(s?.loggedIn ?? false) gosto=\(s?.liked ?? false) contagem='\(s?.likeCount ?? "-")' canal=\(s?.channelId ?? "-") subscrito=\(s?.subscribed ?? false) params=\(s?.likeParams != nil)/\(s?.subscribeParams != nil)/\(s?.unsubscribeParams != nil)")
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
        if let t = env["TL_TEST_CHTAB"] {
            // abre só um separador e mostra o que veio
            if i == 6 { pages.selectTab(t, store: webView.configuration.websiteDataStore) }
            if i == 9 || i == 12 { print("CHTAB \(pages.tab): vídeos=\(pages.tabPages[pages.tab]?.videos.count ?? -1) a-carregar=\(pages.loadingMore)"); fflush(stdout) }
        }
        if env["TL_TEST_CHTABS"] == "1" {
            // separadores do canal: abre cada um, muda a ordenação, carrega mais e pesquisa (só contagens)
            let store = webView.configuration.websiteDataStore
            func dump(_ what: String) {
                let p = pages.tabPages[pages.tab]
                print("CHTABS \(what): separador=\(pages.tab) filas=\(p?.sections.count ?? -1) vídeos=\(p?.videos.count ?? -1) shorts-nas-filas=\(p?.sections.filter(\.shorts).count ?? 0) ordenações=\(p?.sorts.map(\.title) ?? []) mais=\(p?.next != nil)")
            }
            let names = pages.tabs.map(\.name)
            switch i {
            case 5: print("CHTABS separadores=\(pages.tabs.map { "\($0.name):\($0.title)" }) pesquisa=\(pages.canSearchChannel)"); dump("inicial")
            case 6: pages.selectTab("videos", store: store)
            case 7: dump("vídeos"); if let s = pages.tabPages["videos"]?.sorts.first(where: { !$0.selected }) { pages.sort(s, store: store) }
            case 8: dump("ordenado"); pages.loadMore(store: store)
            case 9: dump("mais"); if names.contains("shorts") { pages.selectTab("shorts", store: store) }
            case 10: dump("shorts"); if names.contains("streams") { pages.selectTab("streams", store: store) }
            case 11: dump("diretos"); if names.contains("playlists") { pages.selectTab("playlists", store: store) }
            case 12:
                dump("playlists")
                print("CHTABS playlists com id=\(pages.tabPages["playlists"]?.videos.filter { $0.playlistId != nil }.count ?? 0)")
                pages.channelQuery = "iphone"; pages.searchChannel(store: store)
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(4))
                    print("CHTABS pesquisa: \(self.pages.channelResults?.count ?? -1) resultados"); fflush(stdout)
                }
            default: break
            }
            fflush(stdout)
        }
        if env["TL_TEST_SUBSDAYS"] == "1" {
            // só idades, sem títulos nem canais
            if i == 6 || i == 9 { print("SUBSDAYS \(i): sem data=" + pages.videos.filter { $0.badge != "EM DIRETO" && VideoAge.hours($0.meta) == nil }.map { "\($0.badge ?? "-")/\($0.meta.isEmpty ? "vazio" : "texto")" }.joined(separator: " ")) }
            if i >= 6 {
                let rows = navigationRows().map(\.count)
                print("SUBSDAYS \(i): recebidos=\(pages.videos.count) à vista=\(pages.visibleVideos.count) mais=\(pages.next != nil) dias=" + (pages.visibleDays ?? []).map { "\($0.kind)=\($0.videos.count)" }.joined(separator: " ") + " linhas=\(rows.count)/\(rows.reduce(0, +)) hoje=\(SubscribedChannels.shared.channels.filter { pages.recency.newToday($0) > 0 }.count)")
            }
            if i == 5 {   // setas até à primeira linha de ontem
                let today = pages.visibleDays?.first?.videos.count ?? 0
                let cols = TestMode.defaults.bool(forKey: Pref.listLayout) ? 1 : gridColumns
                for _ in 0...(today + cols - 1) / max(1, cols) { moveSelection(dx: 0, dy: 1) }
                print("SUBSDAYS setas: linha \(keyPosition?.row ?? -1), é o 1.º de ontem=\(keySelection == pages.visibleDays?.dropFirst().first?.videos.first?.id)")
            }
            if i == 6 { pages.loadNext(store: webView.configuration.websiteDataStore) }
            fflush(stdout)
        }
        if env["TL_TEST_SUBSROW"] == "1" {
            // Subscrições: escolher um canal da fila e ver só os vídeos dele (só contagens)
            let subs = SubscribedChannels.shared
            if i == 9 {
                let withVideos = subs.channels.first { c in
                    pages.videos.contains { $0.channelPath?.lowercased() == c.path.lowercased() || $0.channel == c.name }
                }
                print("SUBSROW canais=\(subs.channels.count) novos=\(subs.channels.filter(\.hasNew).count) vídeos=\(pages.videos.count) canal-com-vídeos=\(withVideos != nil)")
                let feedCount = pages.videos.filter { $0.channel == withVideos?.name }.count
                print("SUBSROW no feed: \(feedCount) vídeo(s) do canal")
                pages.pickChannel(withVideos, store: webView.configuration.websiteDataStore)
            }
            if i == 12 {
                print("SUBSROW canal escolhido: \(pages.channelVideos.map { "\($0.count) vídeos" } ?? "a carregar"), todos do canal=\(pages.visibleVideos.allSatisfy { $0.channel == pages.channelFilter?.name })")
                pages.pickChannel(nil, store: webView.configuration.websiteDataStore)
                print("SUBSROW todos: \(pages.visibleVideos.count)")
            }
            fflush(stdout)
        }
        if env["TL_TEST_FILTERS"] == "1" {
            // filtros novos da pesquisa: só contagens (sem nomes)
            let steps: [Int: SearchFilter] = [5: SearchFilter(kind: .playlists), 9: SearchFilter(kind: .live), 13: SearchFilter(kind: .all, upload: .today)]
            if i == 2 { search("musica") }
            if let f = steps[i] {
                print("FILTRO antes: \(pages.filter.code) vídeos=\(pages.videos.count) playlists=\(pages.videos.filter { $0.playlistId != nil }.count) diretos=\(pages.videos.filter { $0.badge == "EM DIRETO" }.count) canais=\(pages.channels.count)")
                setSearchFilter(f)
            }
            if i == 17 {
                print("FILTRO antes: \(pages.filter.code) vídeos=\(pages.videos.count) playlists=\(pages.videos.filter { $0.playlistId != nil }.count) diretos=\(pages.videos.filter { $0.badge == "EM DIRETO" }.count) canais=\(pages.channels.count)")
            }
            fflush(stdout)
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
                        print("NEW playlists=\(o.count): " + o.prefix(5).map { "\($0.title)\(!$0.has.isEmpty ? "✓" : "")" }.joined(separator: ", ")); fflush(stdout)
                    }
                }
            default: break
            }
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
        if env["TL_TEST_ACCINFO"] == "1" {   // nome e foto das contas (só leitura), depois o "Quem está a ver?"
            if i == 2 { refreshActiveAccountInfo() }
            if i == 6 { showProfiles = true }
        }
        if env["TL_TEST_ACCDATA"] == "1" { accountDataSteps(i) }
        if env["TL_TEST_BADLINK"] == "1" {   // um tempo absurdo num link fechava a app
            if i == 3 { openDropped("https://youtu.be/dQw4w9WgXcQ?t=1e300") }
            if i > 3, i % 3 == 0 { print("BADLINK aberta t=\(Int(player.time)) retoma=\(resumedFrom.map { "\($0)" } ?? "-")") }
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
                for a in accounts where Accounts.created.contains(a.id) { Task { await Accounts.remove(a.id); print("CONTAS conta de teste apagada"); fflush(stdout) } }
            }
            fflush(stdout)
        }
    }

    /// Duas contas criadas aqui (cofres vazios; nunca abre o da conta principal): cada uma só vê o que é dela
    private func accountDataSteps(_ i: Int) {
        let mine = Accounts.list.filter { Accounts.created.contains($0.id) }
        func say(_ s: String) {
            print("DADOS \(s): vídeos=\(library.entries.count) pesquisas=\(library.recentSearches.count) posição=\(ResumeStore.has("dQw4w9WgXcQ")) continuar=\(LastSession.load() != nil)"); fflush(stdout)
        }
        switch i {
        case 3: _ = Accounts.add(); _ = Accounts.add(); accounts = Accounts.list; switchAccount(to: Accounts.list.filter { Accounts.created.contains($0.id) }[0].id); say("A nova")
        case 4:
            let v = Video(id: "dQw4w9WgXcQ", playlistId: nil, title: "Teste", channel: "Canal", meta: "", badge: "10:00", thumbnail: nil, avatar: nil, progress: nil)
            library.recordPlay(v); library.remember(search: "teste"); ResumeStore.save(id: v.id, time: 100, duration: 600); LastSession.save(v, time: 100, duration: 600)
            say("A com dados")
        case 5: switchAccount(to: mine[1].id); say("B")
        case 6: switchAccount(to: mine[0].id); say("A outra vez"); eraseLocalHistory(); say("A apagada")
        case 7:
            library.remember(search: "teste"); ResumeStore.save(id: "dQw4w9WgXcQ", time: 100, duration: 600)
            Accounts.setActive(Accounts.defaultId)   // sem abrir o cofre da principal
            Task {
                for a in mine { await Accounts.remove(a.id) }
                let left = TestMode.defaults.dictionaryRepresentation().keys.filter { k in mine.contains { k.hasSuffix($0.id) } }
                print("DADOS depois de remover: chaves=\(left.count) contas de teste=\(Accounts.list.filter { a in mine.contains { $0.id == a.id } }.count)"); fflush(stdout)
            }
        default: break
        }
    }
}
#endif
