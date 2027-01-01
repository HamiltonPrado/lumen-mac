import CoreAudio
import CoreGraphics
import Foundation
import Testing
@testable import TubeLimpo

/// Respostas reais do YouTube (sem sessão), guardadas em Fixtures/. Se o YouTube mudar o formato,
/// atualizar com `Tests/update-fixtures.sh` e ver o que deixou de passar.
enum Fixture {
    static func text(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }
    static func json(_ name: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(text(name).utf8))
    }
}

/// O que um vídeo lido do YouTube tem de ter para aparecer bem num cartão
func expectUsable(_ videos: [Video], atLeast n: Int, _ where_: String, needsChannel: Bool = true, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(videos.count >= n, "\(where_): só \(videos.count) vídeos", sourceLocation: sourceLocation)
    for v in videos {
        #expect(v.id.count == 11 || v.playlistId != nil, "\(where_): id estranho '\(v.id)'", sourceLocation: sourceLocation)
        #expect(!v.title.isEmpty, "\(where_): vídeo \(v.id) sem título", sourceLocation: sourceLocation)
    }
    let withChannel = videos.filter { !$0.channel.isEmpty }.count
    #expect(!needsChannel || withChannel * 10 >= videos.count * 8, "\(where_): \(withChannel)/\(videos.count) com canal", sourceLocation: sourceLocation)
    let withMeta = videos.filter { !$0.meta.isEmpty }.count
    #expect(withMeta * 10 >= videos.count * 7, "\(where_): \(withMeta)/\(videos.count) com visualizações/data", sourceLocation: sourceLocation)
    #expect(Set(videos.map(\.id)).count == videos.count, "\(where_): vídeos repetidos", sourceLocation: sourceLocation)
    let withThumb = videos.filter { $0.thumbnail != nil }.count
    #expect(withThumb * 20 >= videos.count * 19, "\(where_): \(withThumb)/\(videos.count) com miniatura", sourceLocation: sourceLocation)
    let withDuration = videos.filter { $0.badge?.contains(":") == true }.count
    #expect(withDuration * 10 >= videos.count * 4, "\(where_): \(withDuration)/\(videos.count) com duração", sourceLocation: sourceLocation)
    for v in videos { expectNotGlued(v.meta, where_, sourceLocation: sourceLocation) }
}

/// "21,5 M1,8 mil": o YouTube trocou o separador por ícones e os números ficaram colados
func expectNotGlued(_ s: String, _ where_: String, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(HealthReport.glued(s) == nil, "\(where_): números colados em '\(s)'", sourceLocation: sourceLocation)
}

/// Subscritores, visualizações…: um número com palavras, e nada colado
func expectReadableStat(_ s: String, _ where_: String, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(HealthReport.readableStat(s), "\(where_): '\(s)' não se lê bem", sourceLocation: sourceLocation)
}

@Suite("Leitura dos dados do YouTube (respostas guardadas)")
struct ParsingTests {
    @Test("Pesquisa: vídeos com título, canal, duração e visualizações")
    func search() throws {
        let videos = HomeFeed.parse(try Fixture.json("search.json"))
        expectUsable(videos, atLeast: 10, "pesquisa")
        #expect(videos.contains { $0.badge?.contains(":") == true }, "pesquisa: nenhum vídeo com duração")
        #expect(videos.contains { $0.thumbnail != nil }, "pesquisa: sem miniaturas")
    }

    @Test("Canal: cabeçalho (nome, foto, subscritores) e vídeos")
    func channel() throws {
        let info = try #require(HomeFeed.parseChannel(try Fixture.json("channel.json")))
        #expect(info.title == "Rick Astley")
        #expect(info.avatar != nil, "canal sem foto")
        #expect(info.banner != nil, "canal sem faixa")
        #expect(info.subtitle.contains("@RickAstleyYT"), "subtítulo: '\(info.subtitle)'")
        // na página do canal os vídeos não trazem o nome do canal (a app usa o do cabeçalho)
        expectUsable(HomeFeed.parse(try Fixture.json("channelvideos.json")), atLeast: 12, "vídeos do canal", needsChannel: false)
    }

    @Test("Cabeçalho do canal com ícones (dezembro de 2026): os números não ficam colados")
    func iconMetadata() throws {
        let text: [String: Any] = ["content": "21,5 M1,8 mil", "attachmentRuns": [["startIndex": 0], ["startIndex": 6]]]
        let withLabel = try #require(HomeFeed.metadataPartText(["text": text, "accessibilityLabel": "21,5 milhões de subscritores, 1,8 mil vídeos"]))
        #expect(withLabel == "21,5 milhões de subscritores · 1,8 mil vídeos")
        let noLabel = try #require(HomeFeed.metadataPartText(["text": text]))
        #expect(noLabel == "21,5 M · 1,8 mil")
        #expect(HealthReport.glued("21,5 M1,8 mil") != nil, "o teste tem de apanhar o erro original")
        #expect(HealthReport.glued("@canal123 · 21,5 M") == nil, "nomes de canais com números não são erro")
    }

    @Test("Subscrições: idade lida do texto, em quatro línguas")
    func videoAge() {
        let cases: [(String, Double?)] = [("43 mil visualizações · há 16 h", 16), ("38 mil · Transmitido há 2 dias", 48), ("1 M · há 2 sem.", 336), ("há 3 meses", 2160),
            ("1.2M views · 3 days ago", 72), ("Streamed 5 hours ago", 5), ("10K views · 1 year ago", 8760), ("hace 15 minutos", 0.25), ("Emitido hace 2 sem.", 336),
            ("il y a 5 j", 120), ("il y a 10 m.", 7200), ("1,1 Md · il y a 1 an", 8760), ("23 mil visualizações", nil), ("200 a ver", nil), ("", nil)]
        for (text, hours) in cases { #expect(VideoAge.hours(text) == hours, "\(text)") }
    }

    private func feedVideo(_ id: String, _ meta: String, badge: String? = "10:00", channel: String = "C") -> Video {
        Video(id: id, playlistId: nil, title: id, channel: channel, meta: meta, badge: badge, thumbnail: nil, avatar: nil, progress: nil)
    }

    @Test("Subscrições por dia: ordem, calendário e vídeos à espera")
    func feedDays() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let ten = cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 10))!
        // relevantes fora de ordem, os do dia, um sem data e uma estreia
        let page = [feedVideo("velho", "há 9 dias"), feedVideo("a", "há 2 h"), feedVideo("semdata", "23 mil visualizações"), feedVideo("b", "há 4 h"),
                    feedVideo("vivo", "200 a ver", badge: "EM DIRETO"), feedVideo("c", "há 16 h"), feedVideo("d", "há 1 dia"), feedVideo("estreia", "", badge: "Brevemente")]
        let all = SubscriptionFeed(page, complete: true).days(now: ten, calendar: cal)
        #expect(all.map(\.kind) == [.today, .yesterday, .month, .upcoming])
        #expect(all.first?.videos.map(\.id) == ["vivo", "a", "semdata", "b"])
        #expect(all[1].videos.map(\.id) == ["c", "d"], "às 10 h, há 16 h foi ontem")
        // com mais páginas por vir, nada do que já se vê muda de sítio quando elas chegam
        let first = (0..<12).map { feedVideo("p\($0)", "há \($0 + 1) h") }
        let old = [feedVideo("velho", "há 9 dias")]
        let seen = SubscriptionFeed(old + first, complete: false).videos.map(\.id)
        #expect(!seen.contains("velho") && !seen.isEmpty)
        let more = (0..<12).map { feedVideo("q\($0)", "há 1 dia") }
        #expect(Array(SubscriptionFeed(old + first + more, complete: false).videos.map(\.id).prefix(seen.count)) == seen)
        #expect(SubscriptionFeed(old + first + more, complete: true).videos.last?.id == "velho")
    }

    @Test("Fila de canais: quem publicou há menos tempo primeiro")
    func channelRecency() {
        func ch(_ n: String) -> SubChannel { SubChannel(id: "UC" + n, name: n, path: "/@" + n, avatar: nil, hasNew: true) }
        let feed = SubscriptionFeed([feedVideo("1", "há 9 dias", channel: "B"), feedVideo("2", "há 0 h", channel: "C"), feedVideo("3", "há 2 dias", channel: "D")], complete: true)
        let r = ChannelRecency(feed.days(now: Date()))
        #expect(r.sorted(["A", "B", "C", "D"].map(ch), new: ["UCA", "UCB", "UCC"]).map(\.name) == ["C", "B", "A", "D"])
        #expect(r.newToday(ch("C")) == 1 && r.newToday(ch("B")) == 0)
    }

    @Test("Pesquisa: resultados primeiro, histórico sem repetidos, e as setas na mesma ordem")
    func searchLayout() {
        let results = (0..<30).map { feedVideo("r\($0)", "") }
        let l = SearchLayout(results: results, mine: [feedVideo("r3", ""), feedVideo("h", "")], shorts: [feedVideo("s", "")], columns: 4)
        #expect(l.mine.map(\.id) == ["h"])
        let rows = l.rows(columns: 4, shortColumns: 6)
        #expect(rows[0].first?.id == "r0" && rows[l.mineRow(columns: 4)].first?.id == "h" && rows[l.shortsRow(columns: 4)].first?.id == "s")
        #expect(rows.flatMap { $0 }.filter { $0.id.hasPrefix("r") }.map(\.id) == results.map(\.id), "nenhum resultado se perde nem muda de ordem")
        // sem filas pelo meio é uma grelha só
        #expect(SearchLayout(results: results, mine: [], shorts: [], columns: 4).top.isEmpty)
    }

    @Test("Tamanho dos cartões: cabem na página e os passos param nos limites")
    func cardSize() {
        for s in CardSize.allCases {
            for w: CGFloat in [500, 760, 1300, 1470, 2560] {
                let n = CGFloat(s.columns(in: w))
                #expect(n * s.columnWidth(in: w) + (n - 1) * 24 + 80 <= w + 0.5)
            }
        }
        #expect(CardSize.medium.columns(in: 1300) == 4 && CardSize.small.columns(in: 1300) > 4 && CardSize.large.columns(in: 1300) < 4)
        #expect(CardSize.small.stepped(-1) == nil && CardSize.small.stepped(1) == .medium && CardSize.large.stepped(1) == nil)
    }

    @Test("Cartões: visualizações curtas para a data caber")
    func cardStats() {
        #expect(HomeFeed.cardStats("1,9 milhões de visualizações · há 2 dias") == "1,9 M · há 2 dias")
        #expect(HomeFeed.cardStats("1 milhão de visualizações · há 1 ano") == "1 M · há 1 ano")
        #expect(HomeFeed.cardStats("38 mil visualizações · Transmitido há 3 h") == "38 mil · Transmitido há 3 h")
        #expect(HomeFeed.cardStats("2,3 millones de visualizaciones · hace 4 días") == "2,3 M · hace 4 días")
        #expect(HomeFeed.cardStats("5,3 millions de vues · il y a 1 mois") == "5,3 M · il y a 1 mois")
        #expect(HomeFeed.cardStats("1.2M views · 3 days ago") == "1.2M · 3 days ago")
        #expect(HomeFeed.rowStats("61 mil visualizações · Transmitido há 2 dias") == "61 mil · há 2 dias")
        #expect(HomeFeed.rowStats("1.2M views · Streamed 3 days ago") == "1.2M · 3 days ago")
        #expect(HomeFeed.cardStats("200 a ver") == "200 a ver")
        #expect(HomeFeed.cardStats("5 milhões de visualizações") == "5 milhões de visualizações", "sem data fica por extenso")
        #expect(HomeFeed.cardStats("12 visualizações · há 3 min") == "12 visualizações · há 3 min")
        #expect(HomeFeed.cardStats("12 · há 3 min") == "12 visualizações · há 3 min", "um número sozinho não se percebe")
        #expect(HomeFeed.cardStats("1 · há 3 min") == "1 visualização · há 3 min")
        #expect(HomeFeed.rowStats("0 visualizações · há 11 s") == "Sem visualizações · há 11 s")
    }

    @Test("Nomes de canais que parecem dados")
    func channelNamesAreNotStats() {
        for n in ["iReviews", "Santiago", "Revues", "Bom para ver", "Visualizando", "Tech Views"] { #expect(!HomeFeed.isStat(n), "\(n)") }
        for s in ["880 visualizações", "1.2M views", "No views", "3 days ago", "Streamed 2 hours ago", "200 a ver", "1,1 Md de vues", "161 spectateurs", "há 3 dias", "873 mil", "1,8 M de visualizaciones", "Sem visualizações"] { #expect(HomeFeed.isStat(s), "\(s)") }
        #expect(HomeFeed.localizedMore("Ruck P and more") == "Ruck P e mais" && HomeFeed.localizedMore("Lofi Girl") == "Lofi Girl")
    }

    @Test("Short: visualizações no formato novo (secondRow) e no antigo")
    func shortViews() {
        func root(_ overlay: [String: Any]) -> [String: Any] {
            ["shortsLockupViewModel": ["onTap": ["reelWatchEndpoint": ["videoId": "UaSb7wRgA5g"]], "overlayMetadata": overlay]]
        }
        let title = ["content": "Um Short"]
        let new = HomeFeed.parseShorts(root(["primaryText": title, "secondRow": ["metadataParts": [["text": ["content": "607 mil visualizações · há 3 meses"]]]]]))
        #expect(new.videos.first?.meta == "607 mil · há 3 meses")
        #expect(HomeFeed.shortViews("1.5M views · 2 months ago") == "1.5M · 2 months ago")
        #expect(HomeFeed.shortViews("15 M de vues · il y a 1 an") == "15 M · il y a 1 an")
        #expect(HomeFeed.shortViews("6,8 M de visualizaciones · hace 2 meses") == "6,8 M · hace 2 meses")
        #expect(HomeFeed.shortViews("15 M de visualizações") == "15 M de visualizações", "sem data fica a palavra")
        let old = HomeFeed.parseShorts(root(["primaryText": title, "secondaryText": ["content": "15 M de visualizações"]]))
        #expect(old.videos.first?.meta == "15 M de visualizações")
        #expect(old.videos.first?.isShort == true)
    }

    @Test("Página do vídeo: dono, descrição, relacionados, miniaturas da barra de tempo, comentários")
    func watchPage() throws {
        let (panel, info) = CommentsAPI.parseWatchPage(try Fixture.text("watch.html"), videoId: "dQw4w9WgXcQ")
        #expect(info.ownerName == "Rick Astley")
        #expect(info.ownerPath?.hasPrefix("/") == true, "sem link para o canal")
        #expect(info.ownerAvatar != nil)
        #expect(!info.ownerSubs.isEmpty)
        #expect(!info.views.isEmpty && !info.description.isEmpty)
        #expect(info.unplayableReason == nil, "o vídeo devia poder ver-se: \(info.unplayableReason ?? "")")
        #expect(info.storyboard != nil, "sem miniaturas para a barra de tempo")
        expectUsable(info.related, atLeast: 5, "relacionados")
        let p = try #require(panel, "sem painel de comentários")
        #expect(!p.sorts.isEmpty, "comentários sem token para carregar")
    }

    @Test("Etiquetas e textos em várias línguas")
    func labels() {
        #expect(HomeFeed.normalizeBadge("LIVE") == "EM DIRETO")
        #expect(HomeFeed.normalizeBadge("AO VIVO") == "EM DIRETO")
        #expect(HomeFeed.normalizeBadge("12:34") == "12:34")
        #expect(HomeFeed.watchingNow("1,2 mil a ver"))
        #expect(HomeFeed.watchingNow("Rick Astley · 1.2K watching"))
        #expect(!HomeFeed.watchingNow("1,2 mil visualizações · há 3 dias"))
    }

    /// Textos reais do YouTube em espanhol e francês (hl=es / hl=fr), com os espaços inquebráveis que ele usa
    @Test("Espanhol e francês")
    func otherLanguages() {
        #expect(HomeFeed.normalizeBadge("EN DIRECTO") == "EM DIRETO")
        #expect(HomeFeed.normalizeBadge("EN DIRECT") == "EM DIRETO")
        #expect(HomeFeed.watchingNow("Lofi Girl · 1,2\u{a0}K usuarios"))
        #expect(HomeFeed.watchingNow("Lofi Girl · 9,2\u{a0}k\u{a0}spectateurs"))
        #expect(!HomeFeed.watchingNow("1,8\u{a0}M · hace 2 sem."))
        for stat in ["1,8\u{a0}M", "hace 2 sem.", "Emitido hace 2 h", "16.450.222 visualizaciones", "140 usuarios",
                     "1,1\u{a0}Md", "il y a 10 m.", "Diffusé il y a 2\u{a0}j", "181\u{202f}435\u{a0}vues", "161\u{a0}spectateurs"] {
            #expect(HomeFeed.isStat(stat), "\(stat)")
        }
        for channel in ["Pure 80s Retro", "Lofi Shop 24h", "Jazz at 9", "Les Frères Lumière"] {
            #expect(!HomeFeed.isStat(channel), "\(channel)")
        }
    }

    @Test("Extrair o ytInitialData do HTML")
    func initialData() throws {
        let html = #"<script>var ytInitialData = {"a":[1,2]};</script>"#
        let root = try #require(HomeFeed.extractInitialData(html) as? [String: Any])
        #expect((root["a"] as? [Int]) == [1, 2])
        #expect(HomeFeed.extractInitialData("<html></html>") == nil)
    }
}


/// Sininho: só os canais com o sininho em "Todas" (estrutura igual à de /feed/channels, sem dados reais)
@Suite("Canais com o sininho")
struct BellTests {
    static func channel(_ id: String, handle: String, name: String, icon: String) -> [String: Any] {
        let states: [[String: Any]] = [("NOTIFICATIONS_ACTIVE", 2), ("NOTIFICATIONS_NONE", 3), ("NOTIFICATIONS_OFF", 0)].map {
            ["stateId": $0.1, "nextStateId": $0.1, "state": ["buttonRenderer": ["icon": ["iconType": $0.0]]]]
        }
        let current = ["NOTIFICATIONS_ACTIVE": 2, "NOTIFICATIONS_NONE": 3, "NOTIFICATIONS_OFF": 0][icon]!
        return ["channelRenderer": [
            "channelId": id, "title": ["simpleText": name],
            "navigationEndpoint": ["browseEndpoint": ["browseId": id, "canonicalBaseUrl": "/@" + handle]],
            "subscribeButton": ["subscribeButtonRenderer": ["notificationPreferenceButton": [
                "subscriptionNotificationToggleButtonRenderer": ["currentStateId": current, "states": states]]]],
        ]]
    }

    @Test("Lê o estado do sininho e o token da página seguinte")
    func parse() {
        let root: [String: Any] = ["contents": [
            Self.channel("UCaaa", handle: "Todas", name: "Canal Todas", icon: "NOTIFICATIONS_ACTIVE"),
            Self.channel("UCbbb", handle: "Personal", name: "Canal Personalizadas", icon: "NOTIFICATIONS_NONE"),
            Self.channel("UCccc", handle: "Nenhuma", name: "Canal Nenhuma", icon: "NOTIFICATIONS_OFF"),
            ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "seguinte"]]]],
        ]]
        let page = AccountAPI.parseBellChannels(root)
        #expect(page.total == 3)
        #expect(page.bell.count == 1)
        #expect(page.next == "seguinte")
        func video(_ path: String?, _ name: String) -> Video {
            Video(id: "dQw4w9WgXcQ", playlistId: nil, title: "t", channel: name, meta: "há 2 horas", badge: nil,
                  thumbnail: nil, avatar: nil, progress: nil, channelPath: path)
        }
        #expect(page.bell.contains(video("/@Todas", "")))
        #expect(page.bell.contains(video("/channel/UCaaa", "")))
        #expect(page.bell.contains(video(nil, "Canal Todas")))
        #expect(!page.bell.contains(video("/@Personal", "Canal Personalizadas")))
        #expect(!page.bell.contains(video("/@Nenhuma", "Canal Nenhuma")))
    }

    @Test("Vídeos recentes em várias línguas")
    func recent() {
        func v(_ meta: String) -> Video {
            Video(id: "dQw4w9WgXcQ", playlistId: nil, title: "t", channel: "c", meta: meta, badge: nil, thumbnail: nil, avatar: nil, progress: nil)
        }
        for meta in ["1,2 mil visualizações · há 2 horas", "3K views · 15 minutes ago", "93 K visualizaciones · hace 9 horas",
                     "1,8\u{a0}M · hace 5 h", "il y a 3\u{a0}heures", "12\u{a0}k vues · il y a 5\u{a0}h", "il y a 12 min"] {
            #expect(NewVideoNotifier.isRecent(v(meta)), "\(meta)")
        }
        for meta in ["há 2 dias", "3 days ago", "hace 1 m", "il y a 10 m.", "il y a 2\u{a0}j", "hace 2 sem."] {
            #expect(!NewVideoNotifier.isRecent(v(meta)), "\(meta)")
        }
    }
}

/// Proteções: endereços, identificadores e origens que chegam do YouTube ou de páginas
@Suite("Segurança")
struct SecurityTests {
    @Test("Os cookies só vão para www.youtube.com")
    func youtubePaths() {
        #expect(HomeFeed.youtubeURL("/@RickAstleyYT")?.host() == "www.youtube.com")
        #expect(HomeFeed.youtubeURL("/feed/history")?.absoluteString == "https://www.youtube.com/feed/history")
        for bad in ["@evil.com/x", "//evil.com/x", "evil.com", "", ".evil.com/", "/\\evil.com", ":80@evil.com/"] {
            #expect(HomeFeed.youtubeURL(bad) == nil, "\(bad)")
        }
    }

    @Test("Só o YouTube e o início de sessão abrem dentro da app")
    func internalSites() {
        for ok in ["https://www.youtube.com/feed/history", "https://m.youtube.com/", "https://youtu.be/dQw4w9WgXcQ", "about:blank",
                   "https://accounts.google.com/ServiceLogin", "https://accounts.google.pt/x", "https://accounts.google.co.uk/x",
                   "https://accounts.google.com.br/x", "https://accounts.youtube.com/accounts/SetSID", "https://consent.google.com/m",
                   "https://consent.youtube.com/m", "https://player.tubelimpo.local/watch/x", "https://www.google.com/sorry/index"] {
            #expect(TrustedSites.isInternal(URL(string: ok)!), "\(ok)")
        }
        for bad in ["https://accounts.google.evil.com/ServiceLogin", "https://accounts.google.com.evil.com/", "https://accounts.google.evil/",
                    "https://sites.google.com/view/x", "https://docs.google.com/forms/x", "https://script.googleusercontent.com/x",
                    "https://notyoutube.com/", "https://youtube.com.evil.com/", "https://www.google.com/url?q=https://evil.com",
                    "https://www.google.com/amp/s/evil.com", "https://accounts.google.com@evil.com/"] {
            #expect(!TrustedSites.isInternal(URL(string: bad)!), "\(bad)")
            #expect(!TrustedSites.isGoogleLogin(URL(string: bad)!), "\(bad)")
        }
    }

    @Test("Só endereços web saem para o navegador")
    func webOnly() {
        #expect(TrustedSites.isWeb(URL(string: "https://example.com")!))
        #expect(TrustedSites.isWeb(URL(string: "HTTP://example.com/x")!))
        for bad in ["file:///etc/hosts", "smb://servidor/pasta", "x-apple.systempreferences:x", "lumen://watch/x", "javascript:alert(1)", "https:"] {
            #expect(!TrustedSites.isWeb(URL(string: bad)!), "\(bad)")
        }
    }

    @Test("Links da descrição que não são da web ficam de fora")
    func descriptionLinks() {
        func info(_ q: String) -> WatchInfo {
            CommentsAPI.parseInfo(["videoSecondaryInfoRenderer": ["attributedDescription": ["content": "um link", "commandRuns": [
                ["startIndex": 3, "length": 4, "onTap": ["innertubeCommand": ["urlEndpoint": ["url": "https://www.youtube.com/redirect?q=" + q]]]],
            ]]]] as [String: Any], videoId: "dQw4w9WgXcQ")
        }
        #expect(info("https%3A%2F%2Fexample.com%2Fa").runs.first?.url.absoluteString == "https://example.com/a")
        for bad in ["smb%3A%2F%2Fservidor%2Fpasta", "file%3A%2F%2F%2Fetc%2Fhosts", "lumen%3A%2F%2Fwatch%2FdQw4w9WgXcQ"] {
            #expect(info(bad).runs.isEmpty, "\(bad)")
        }
    }

    @Test("Num redirecionamento para outro site, a sessão não vai")
    func redirects() {
        func after(_ from: String, _ to: String) -> URLRequest {
            var r = URLRequest(url: URL(string: to)!)
            r.setValue("a=1", forHTTPHeaderField: "Cookie"); r.setValue("x", forHTTPHeaderField: "Authorization")
            r.setValue("pt", forHTTPHeaderField: "Accept-Language")
            return SessionRequests.redirected(r, from: URL(string: from))
        }
        #expect(after("https://www.youtube.com/a", "https://m.youtube.com/b").value(forHTTPHeaderField: "Cookie") == "a=1")
        for bad in ["https://evil.com/", "http://www.youtube.com/", "https://notyoutube.com/", "https://accounts.google.com/x"] {
            let r = after("https://www.youtube.com/a", bad)
            #expect(r.value(forHTTPHeaderField: "Cookie") == nil && r.value(forHTTPHeaderField: "Authorization") == nil, "\(bad)")
            #expect(r.value(forHTTPHeaderField: "Accept-Language") == "pt")
        }
    }

    @Test("Identificadores de vídeo e de playlist")
    func ids() {
        #expect(Browser.isVideoId("dQw4w9WgXcQ"))
        #expect(Browser.isVideoId("a-b_c123456"))
        for bad in ["dQw4w9WgXc", "dQw4w9WgXcQQ", "abc\"><scrip", "dQw4w9WgX'Q", "dQw4w9WgX Q", "ñQw4w9WgXcQ"] {
            #expect(!Browser.isVideoId(bad), "\(bad)")
        }
        #expect(Browser.isPlaylistId("PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG"))
        #expect(Browser.isPlaylistId("WL"))
        #expect(!Browser.isPlaylistId("PL\"><script>"))
        #expect(!Browser.isPlaylistId(""))
    }

    @Test("Só o YouTube e o leitor leve falam com a app")
    func origins() {
        for ok in ["www.youtube.com", "youtube.com", "m.youtube.com", "player.tubelimpo.local", "www.youtube-nocookie.com"] {
            #expect(Browser.isTrustedOrigin(ok), "\(ok)")
        }
        for bad in ["evilyoutube.com", "youtube.com.evil.com", "doubleclick.net", "googleads.g.doubleclick.net", ""] {
            #expect(!Browser.isTrustedOrigin(bad), "\(bad)")
        }
    }

    @Test("Atualizações só do repositório do Lumen")
    func updates() {
        let ok = URL(string: "https://github.com/HamiltonPrado/lumen-mac/releases/download/v3.8/Lumen-3.8.dmg")!
        #expect(UpdateChecker.isFromRepo(ok, under: "/releases/download/"))
        for bad in ["http://github.com/HamiltonPrado/lumen-mac/releases/download/v3.8/Lumen-3.8.dmg",
                    "https://github.com/outro/lumen-mac/releases/download/v3.8/Lumen-3.8.dmg",
                    "https://github.com.evil.com/HamiltonPrado/lumen-mac/releases/download/v3.8/Lumen-3.8.dmg",
                    "https://evil.com/HamiltonPrado/lumen-mac/releases/download/x.dmg"] {
            #expect(!UpdateChecker.isFromRepo(URL(string: bad)!, under: "/releases/download/"), "\(bad)")
        }
    }
}

@Suite("Auditoria de segurança", .serialized)
struct AuditTests {
    @Test("Os pedidos com sessão não ficam em disco")
    func noCache() {
        let c = SessionRequests.session.configuration
        #expect(c.urlCache == nil && c.httpCookieStorage == nil)
    }

    @Test("Um tempo absurdo não fecha a app", .timeLimit(.minutes(1)))
    @MainActor func hugeNumbers() {
        for bad in ["1e300", "1e6", "inf", "nan", "-5", "999h9999m999999s"] { #expect(Browser.seconds(bad) == nil, "\(bad)") }
        #expect(Browser.seconds("1h2m3s") == 3723 && Browser.seconds("90") == 90)
        #expect(Browser.youtubeLink(in: "https://youtu.be/dQw4w9WgXcQ?t=1e300") == .video(id: "dQw4w9WgXcQ", list: nil, start: nil))
        for s in [1e300, .infinity, .nan, -1] { #expect(PlayerState.clock(s) == "0:00") }
        #expect(PlayerState.clock(3723) == "1:02:03")
        #expect(PlayerState.seconds(clock: "9223372036854775807:00") == nil && PlayerState.seconds(clock: "1:02:03") == 3723)
        let p = PlayerState()
        p.apply(["t": 12.0, "d": 200.0]); p.apply(["t": 1e300, "d": 1e300, "buf": Double.infinity]); p.applyLive("1e300,1e300,0")
        #expect(p.time == 12 && p.duration == 200 && p.buffered == 0 && p.liveWindow == 0)
        // campo 1 com um tamanho negativo (varint de 10 bytes)
        let raw = Data([0x0a] + [UInt8](repeating: 0x80, count: 9) + [0x01, 0x41])
        #expect(AccountAPI.commentId(inReplyParams: raw.base64EncodedString()) == nil)
        #expect(!HomeFeed.shortSequenceParams(for: String(repeating: "a", count: 400)).isEmpty)
        let big = "9223372036854775807"
        #expect(Storyboard.parse("https://i.ytimg.com/$L/$N|160#90#\(big)#\(big)#\(big)#1#M$M#s") == nil)
        #expect(Storyboard.parse("https://i.ytimg.com/$L/$N|160#90#100#5#5#2000#M$M#s")?.frame(at: 1e300) == nil)
    }

    @Test("As TVs só podem dar endereços da rede local")
    func localOnly() {
        for ok in ["http://192.168.1.20:8060/dial", "http://10.0.0.5/", "http://172.16.0.1/", "http://172.31.2.3/", "http://169.254.1.1:80/x"] {
            #expect(LocalDevice.isAllowed(URL(string: ok)!), "\(ok)")
        }
        for bad in ["http://127.0.0.1:8080/", "http://localhost/", "http://evil.com/", "https://192.168.1.20/", "file:///etc/passwd",
                    "http://172.32.0.1/", "http://8.8.8.8/", "http://0.0.0.0/", "http://192.168.1.20.evil.com/", "http://010.0.0.1/",
                    "http://192.168.1/", "http://[::1]/", "http://192.168.1.20@evil.com/"] {
            #expect(!LocalDevice.isAllowed(URL(string: bad)!), "\(bad)")
        }
    }

    @Test("Um aviso da TV que nunca acaba não enche a memória")
    func endlessMessage() {
        var s = LoungeStream()
        for _ in 0...LoungeStream.maxMessage { _ = s.feed(UInt8(ascii: "[")) }
        #expect(s.tooLong)
    }

    @Test("Cada conta tem os seus dados; a principal fica com os antigos")
    @MainActor func perAccount() {
        #expect(Accounts.key("personalLibrary", Accounts.defaultId) == "personalLibrary")
        #expect(Accounts.key("personalLibrary", "A") != Accounts.key("personalLibrary", "B"))
    }
}

@Suite("Novidades, links lumen:// e login")
struct FeaturesTests {
    static let notes = """
    ## Novidades · What's new

    - **Espanhol e francês** · a app passa a estar em espanhol. · **Spanish and French**: the app is now in Spanish.
    - **Correções** · o `brew` funciona. · **Fixes**: `brew` works.

    ## Instalar · Install

    - **Não é novidade** · isto não entra.
    """

    @Test("Notas da versão em português e inglês")
    func whatsNew() {
        let pt = WhatsNew.parse(Self.notes, portuguese: true)
        #expect(pt.count == 2)
        #expect(pt.first == .init(title: "Espanhol e francês", text: "A app passa a estar em espanhol."))
        let en = WhatsNew.parse(Self.notes, portuguese: false)
        #expect(en.map(\.title) == ["Spanish and French", "Fixes"])
        #expect(en.last?.text == "`brew` works.")
        #expect(WhatsNew.parse("sem secção", portuguese: true).isEmpty)
    }

    @Test("Esconder por palavras: inteiras, sem acentos nem maiúsculas")
    func hiddenWords() {
        func has(_ t: String, _ w: String) -> Bool { ChannelBlocklist.title(t, has: w) }
        #expect(has("A minha REAÇÃO ao trailer!", "reacao"))
        #expect(has("Sem spoilers: vale a pena?", "spoiler"))
        #expect(has("Último episódio (final explicado)", "final explicado"))
        #expect(has("日本語の反応動画", "反応"))
        #expect(!has("Artesanato em casa", "arte"))
        #expect(!has("Explicado o final", "final explicado"))
        #expect(!has("Qualquer título", "!!"))
    }

    @Test("Faixas de áudio: original primeiro, uma só não conta")
    @MainActor func audioTracks() {
        let p = PlayerState()
        p.applyAudio(#"{"tracks":[{"id":"pt.3","name":"Português"},{"id":"en-US.4","name":"Inglês original"},{"id":"pt.3","name":"x"},{"name":"sem id"}],"current":"pt.3"}"#)
        #expect(p.audioTracks.map(\.id) == ["en-US.4", "pt.3"])
        #expect(p.audioTracks.first?.isOriginal == true)
        #expect(p.audioTrack == "pt.3")
        p.applyAudio(#"{"tracks":[{"id":"en.4","name":"Inglês"}],"current":"en.4"}"#)
        #expect(p.audioTracks.isEmpty)
        p.applyAudio("lixo")
        #expect(p.audioTracks.isEmpty)
    }

    @Test("Auscultadores: só pára quando se desligam, não ao mudar a saída de propósito")
    @MainActor func headphones() {
        typealias D = AudioOutput.Device
        let bt = D(id: 1, transport: kAudioDeviceTransportTypeBluetooth, source: 0)
        let speakers = D(id: 2, transport: kAudioDeviceTransportTypeBuiltIn, source: 0x6973_706B)
        let jack = D(id: 3, transport: kAudioDeviceTransportTypeBuiltIn, source: D.jack)
        let monitor = D(id: 4, transport: kAudioDeviceTransportTypeHDMI, source: 0)
        #expect(AudioOutput.unplugged(from: bt, to: speakers, oldAlive: false))
        #expect(!AudioOutput.unplugged(from: bt, to: speakers, oldAlive: true))     // escolheu as colunas
        #expect(AudioOutput.unplugged(from: jack, to: speakers, oldAlive: false))
        #expect(AudioOutput.unplugged(from: jack, to: D(id: 3, transport: jack.transport, source: speakers.source), oldAlive: true))   // Intel
        #expect(!AudioOutput.unplugged(from: speakers, to: bt, oldAlive: true))     // ligou-os
        #expect(!AudioOutput.unplugged(from: monitor, to: speakers, oldAlive: false))
        #expect(AudioOutput.unplugged(from: bt, to: nil, oldAlive: false))
    }

    @Test("Links lumen://")
    func links() {
        func a(_ s: String) -> Browser.LinkAction? { Browser.linkAction(URL(string: s)!) }
        #expect(a("lumen://search?q=lofi%20girl") == .search("lofi girl"))
        #expect(a("lumen://search?q=") == nil)
        #expect(a("lumen://open/subscriptions") == .go(.subscriptions))
        #expect(a("lumen://abrir/ver-mais-tarde") == .go(.watchLater))
        #expect(a("lumen://open?to=historico") == .go(.history))
        #expect(a("lumen://open/qualquer-coisa") == nil)
        #expect(a("lumen://continue") == .resume)
        #expect(a("lumen://watch?v=dQw4w9WgXcQ") == .watch(id: "dQw4w9WgXcQ", list: nil))
        #expect(a("lumen://watch?url=https%3A%2F%2Fyoutu.be%2FdQw4w9WgXcQ") == .watch(id: "dQw4w9WgXcQ", list: nil))
        #expect(a("lumen://watch?url=https%3A%2F%2Fwww.youtube.com%2Fshorts%2FdQw4w9WgXcQ") == .watch(id: "dQw4w9WgXcQ", list: nil))
        // nada que não seja navegação, nem identificadores estranhos, nem outros sites
        #expect(a("lumen://watch?v=abc%22%3E%3Cscript%3E") == nil)
        #expect(a("lumen://watch?url=https%3A%2F%2Fevil.com%2Fwatch%3Fv%3DdQw4w9WgXcQ") == nil)
        #expect(a("lumen://subscribe?channel=x") == nil)
        #expect(a("https://lumen/search?q=x") == nil)
    }

    @Test("Links do YouTube largados ou colados")
    func droppedLinks() {
        func l(_ s: String) -> Browser.DroppedLink? { Browser.youtubeLink(in: s) }
        let id = "dQw4w9WgXcQ"
        #expect(l("https://www.youtube.com/watch?v=\(id)") == .video(id: id, list: nil, start: nil))
        #expect(l("vê isto https://youtu.be/\(id)?si=abc&t=1m30s, é bom") == .video(id: id, list: nil, start: 90))
        #expect(l("youtu.be/\(id)?t=42") == .video(id: id, list: nil, start: 42))
        #expect(l("https://www.youtube.com/shorts/\(id)") == .short(id: id))
        #expect(l("https://www.youtube.com/live/\(id)?t=5") == .video(id: id, list: nil, start: 5))
        #expect(l("https://www.youtube.com/@MKBHD/videos").map { if case .channel = $0 { true } else { false } } == true)
        #expect(l("https://www.youtube.com/playlist?list=PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf") == .playlist("PLrAXtmErZgOeiKm4sgNOknGvNjby9efdf"))
        // o primeiro link que sirva, mesmo depois de outro site
        #expect(l("https://exemplo.com https://youtu.be/\(id)") == .video(id: id, list: nil, start: nil))
        for bad in ["", "olá", id, "https://evil.com/watch?v=\(id)", "https://notyoutube.com/watch?v=\(id)", "https://youtu.be/", "https://www.youtube.com/",
                    "file:///watch?v=\(id)", "javascript:alert(1)"] { #expect(l(bad) == nil, "\(bad)") }
    }

    @Test("Deslizar nos Shorts: um gesto, um Short")
    func shortsScroll() {
        var s = ShortsScroll()
        var steps = [s.step(-5, .began, at: 1)]
        for k in 1...20 { steps.append(s.step(-20, .changed, at: 1 + Double(k) * 0.02)) }
        steps.append(s.step(0, .ended, at: 1.5))
        for k in 1...20 { steps.append(s.step(-40, .momentum, at: 1.5 + Double(k) * 0.02)) }
        #expect(steps.filter { $0 == 1 }.count == 1 && steps.reduce(0, +) == 1)
        // gesto para o outro lado, e um toque pequeno que não chega a mudar
        _ = s.step(10, .began, at: 3)
        #expect(s.step(50, .changed, at: 3.1) == -1)
        _ = s.step(0, .ended, at: 3.2); _ = s.step(-5, .began, at: 4)
        #expect(s.step(-10, .changed, at: 4.1) == 0)
        // roda do rato: várias voltas seguidas contam como uma
        var w = ShortsScroll()
        #expect((0..<5).map { w.step(-1, .wheel, at: 10 + Double($0) * 0.05) } == [1, 0, 0, 0, 0])
        #expect(w.step(1, .wheel, at: 11) == -1)
    }

    @Test("Shorts: o ecrã cabe na janela")
    func shortsLayout() {
        for (w, h) in [(760.0, 480.0), (900, 600), (1249, 870), (1470, 870), (2560, 1300)] {
            let size = CGSize(width: w, height: h), p = ShortsLayout.playerSize(in: size), panel = ShortsLayout.panelWidth(in: size)
            #expect(p.width + panel + ShortsLayout.railWidth + ShortsLayout.gap + 88 <= w, "\(w)×\(h)")
            #expect(p.height <= max(360, h - 32) + 1)
        }
    }

    @Test("Página de vídeo incompleta não é \"comentários desativados\"")
    func incompleteWatchPage() {
        let empty = CommentsAPI.parseWatchPage("<html></html>", videoId: "dQw4w9WgXcQ")
        #expect(CommentsAPI.isIncomplete(empty.panel, empty.info))
        var known = WatchInfo(); known.ownerName = "Canal"
        #expect(!CommentsAPI.isIncomplete(nil, known))   // página inteira sem painel: aí sim, desativados
        var blocked = WatchInfo(); blocked.unplayableReason = "Vídeo privado"
        #expect(!CommentsAPI.isIncomplete(nil, blocked))
    }

    @Test("Tempo num link")
    func linkSeconds() {
        #expect(Browser.seconds("90") == 90)
        #expect(Browser.seconds("90s") == 90)
        #expect(Browser.seconds("1h2m3s") == 3723)
        #expect(Browser.seconds("2m") == 120)
        for bad in ["", "abc", "-5", "nan", "inf", "1x"] { #expect(Browser.seconds(bad) == nil, "\(bad)") }
    }

    @Test("Nome do ficheiro da imagem")
    func frameName() {
        #expect(Browser.frameFileName(title: "AC/DC: ao vivo", time: 83.9) == "AC DC  ao vivo 1.23.png")
        #expect(Browser.frameFileName(title: "../..", time: 3723) == "Lumen 1.02.03.png")
        #expect(Browser.frameFileName(title: String(repeating: "a", count: 300), time: 0).count < 100)
    }

    @Test("Canais de um grupo")
    func groupMatcher() {
        let c = SubChannel(id: "UCabc", name: "Canal A", path: "/@CanalA", avatar: nil, hasNew: false)
        func v(_ ch: String, _ path: String?) -> Video {
            Video(id: "dQw4w9WgXcQ", playlistId: nil, title: "t", channel: ch, meta: "", badge: nil, thumbnail: nil, avatar: nil, progress: nil, channelPath: path)
        }
        let m = ChannelMatcher([c])
        #expect(m.matches(v("Canal A", "/@canala")))
        #expect(m.matches(v("Outro nome", "/channel/UCabc")))
        #expect(m.matches(v("Canal A", nil)))
        #expect(!m.matches(v("Canal A", "/@imitador")))   // o mesmo nome noutro endereço não é o mesmo canal
        #expect(!ChannelMatcher([]).matches(v("Canal A", "/@canala")))
    }

    @Test("Passo do login que pede chave de segurança")
    func securityKeyPage() {
        #expect(Browser.isSecurityKeyChallenge(URL(string: "https://accounts.google.com/v3/signin/challenge/sk?TL=x")))
        #expect(Browser.isSecurityKeyChallenge(URL(string: "https://accounts.google.com/signin/v2/challenge/pk")))
        #expect(!Browser.isSecurityKeyChallenge(URL(string: "https://accounts.google.com/v3/signin/challenge/pwd")))
        #expect(!Browser.isSecurityKeyChallenge(URL(string: "https://evil.com/challenge/sk")))
        #expect(!Browser.isSecurityKeyChallenge(nil))
    }
}

@Suite("Fotos dos canais")
struct AvatarTests {
    @Test("Vídeo só com o formato novo da foto (avatar → avatarViewModel)")
    func newAvatarFormat() {
        let root: [String: Any] = ["videoRenderer": [
            "videoId": "dQw4w9WgXcQ",
            "title": ["runs": [["text": "Vídeo"]]],
            "ownerText": ["runs": [["text": "Canal"]]],
            "avatar": ["decoratedAvatarViewModel": ["avatar": ["avatarViewModel": ["image": ["sources": [
                ["url": "https://yt3.ggpht.com/abc=s88-c-k-c0x00ffffff-no-rj", "width": 68, "height": 68]]]]]]],
        ]]
        let v = HomeFeed.parse(root)
        #expect(v.first?.avatar?.absoluteString == "https://yt3.ggpht.com/abc=s88-c-k-c0x00ffffff-no-rj")
    }
}

@Suite("Histórico e fotos por canal")
struct HistoryAvatarTests {
    @Test("Endereço de registo no histórico: só YouTube, com ver=2 e cpn")
    func markURL() {
        let u = WatchHistory.markURL("https://s.youtube.com/api/stats/playback?cl=1&docid=dQw4w9WgXcQ&ver=1")
        let items = URLComponents(url: u!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(items.first { $0.name == "ver" }?.value == "2")
        #expect(items.first { $0.name == "cpn" }?.value?.count == 16)
        #expect(items.first { $0.name == "docid" }?.value == "dQw4w9WgXcQ")
        #expect(WatchHistory.markURL("https://evil.com/api/stats/playback") == nil)
        #expect(WatchHistory.markURL("http://s.youtube.com/api/stats/playback") == nil)
        #expect(WatchHistory.playbackURL(in: ["playbackTracking": ["videostatsPlaybackUrl": ["baseUrl": "https://s.youtube.com/x"]]]) == "https://s.youtube.com/x")
    }

    @Test("Separadores do canal: nomes, ordenações e filas do Início")
    func channelTabs() {
        #expect(HomeFeed.tabName(params: "EgZ2aWRlb3PyBgQKAjoA") == "videos")
        #expect(HomeFeed.tabName(params: "EgZzaG9ydHPyBgUKA5oB") == "shorts")
        #expect(HomeFeed.tabName(params: "EgVwb3N0c_IGBAoCSgA%3D") == "posts")
        #expect(HomeFeed.tabName(params: "lixo") == nil)
        func tab(_ title: String, _ params: String, selected: Bool = false) -> [String: Any] {
            ["tabRenderer": ["title": title, "selected": selected,
                             "endpoint": ["browseEndpoint": ["browseId": "UCx", "params": params]]] as [String: Any]]
        }
        let root: [String: Any] = ["tabs": [tab("Início", "EghmZWF0dXJlZPIGBAoC", selected: true), tab("Vídeos", "EgZ2aWRlb3PyBgQKAjoA"),
                                            tab("Publicações", "EgVwb3N0c_IGBAoCSgA%3D")]]
        let t = HomeFeed.parseChannelTabs(root)
        #expect(t.tabs.map(\.name) == ["featured", "videos"])   // sem publicações
        #expect(t.browseId == "UCx")
        let chips: [String: Any] = ["chips": [
            ["chipViewModel": ["text": "Mais recentes", "selected": true, "tapCommand": ["innertubeCommand": ["continuationCommand": ["token": "a"]]]]],
            ["chipViewModel": ["text": "Populares", "tapCommand": ["innertubeCommand": ["continuationCommand": ["token": "b"]]]]],
        ]]
        let page = HomeFeed.parseChannelTabPage(chips, shorts: false)
        #expect(page.sorts.map(\.title) == ["Mais recentes", "Populares"] && page.sorts.first?.selected == true)
    }

    @Test("Guia: canais subscritos com foto e vídeos novos, só da secção Subscrições")
    func guide() {
        func entry(_ id: String, _ name: String, new: Bool, url: String = "/@x") -> [String: Any] {
            ["guideEntryRenderer": [
                "formattedTitle": ["simpleText": name],
                "navigationEndpoint": ["browseEndpoint": ["browseId": id, "canonicalBaseUrl": url]],
                "thumbnail": ["thumbnails": [["url": "//yt3.ggpht.com/a=s88"]]],
                "presentationStyle": new ? "GUIDE_ENTRY_PRESENTATION_STYLE_NEW_CONTENT" : "GUIDE_ENTRY_PRESENTATION_STYLE_NONE",
            ] as [String: Any]]
        }
        let root: [String: Any] = ["items": [
            ["guideSectionRenderer": ["items": [entry("FEwhat_to_watch", "Início", new: false)]]],
            ["guideSubscriptionsSectionRenderer": ["items": [
                entry("UCaaa", "Canal A", new: true, url: "/@a"),
                ["guideCollapsibleEntryRenderer": ["expandableItems": [entry("UCbbb", "Canal B", new: false, url: "/@b"),
                                                                       entry("UCaaa", "Canal A", new: true, url: "/@a")]]],
                entry("FEchannels", "Todas as subscrições", new: false),
            ]]],
        ]]
        let list = AccountAPI.parseGuide(root)
        #expect(list.map(\.name) == ["Canal A", "Canal B"])
        #expect(list.map(\.hasNew) == [true, false])
        #expect(list.first?.path == "/@a" && list.first?.avatar?.absoluteString == "https://yt3.ggpht.com/a=s88")
    }

    @Test("Filtros da pesquisa: playlists e diretos (os mesmos códigos do site)")
    func searchFilters() {
        #expect(SearchFilter(kind: .playlists).sp == "EgIQAw==")
        #expect(SearchFilter(kind: .live).sp == "EgJAAQ==")
        #expect(SearchFilter(kind: .videos).sp == "EgIQAQ==")
        #expect(SearchFilter(kind: .playlists, length: .long).sp == "EgIQAw==")   // as playlists não têm duração
        #expect(SearchFilter(kind: .channels).sp == nil)
    }

    @Test("Tempo visto: troço, posição, duração e estado")
    func watchtime() {
        let u = WatchHistory.watchtimeURL("https://www.youtube.com/api/stats/watchtime?docid=dQw4w9WgXcQ&cl=1&st=9",
                                          cpn: "abcdefghijklmnop", start: 10, end: 30.5, duration: 213, state: "playing", elapsed: 21, final: false)
        let q = Dictionary(uniqueKeysWithValues: URLComponents(url: u!, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value ?? "") })
        #expect(q["st"] == "10.000" && q["et"] == "30.500" && q["cmt"] == "30.500")
        #expect(q["len"] == "213.000" && q["state"] == "playing" && q["ver"] == "2" && q["cpn"] == "abcdefghijklmnop")
        #expect(q["docid"] == "dQw4w9WgXcQ" && q["final"] == nil)
        #expect(WatchHistory.watchtimeURL("https://evil.com/api/stats/watchtime", cpn: "x", start: 0, end: 1, duration: 1,
                                          state: "paused", elapsed: 1, final: true) == nil)
    }

    @Test("Foto de canal procurada: só o mesmo canal")
    func sameChannel() {
        let c = ChannelResult(path: "/@SorrisoMaroto", name: "Sorriso Maroto", handle: "@SorrisoMaroto", subscribers: "", avatar: nil, channelId: "UClqmzNx7-xd-5_MzdSotYKw")
        #expect(AvatarResolver.same(c, "/channel/UClqmzNx7-xd-5_MzdSotYKw"))
        #expect(AvatarResolver.same(c, "/@sorrisomaroto"))
        #expect(!AvatarResolver.same(c, "/channel/UC3rE94rPZnS9wUbAZ1pE9Uw"))
    }

    @Test("Foto: ignora listas de ícones sem endereço")
    func iconListsSkipped() {
        let root: [String: Any] = ["lockupViewModel": [
            "contentType": "LOCKUP_CONTENT_TYPE_VIDEO",
            "rendererContext": ["commandContext": ["onTap": ["innertubeCommand": ["watchEndpoint": ["videoId": "dQw4w9WgXcQ"]]]]],
            "contentImage": ["thumbnailViewModel": ["image": ["sources": [["url": "https://i.ytimg.com/vi/dQw4w9WgXcQ/hq.jpg", "width": 480]]]]],
            "metadata": ["lockupMetadataViewModel": [
                "title": ["content": "Vídeo"],
                "image": ["avatarStackViewModel": [
                    "rendererContext": ["x": ["trailingImage": ["sources": [["clientResource": ["imageName": "chevron_right"]]]]]],
                    "avatars": [["avatarViewModel": ["image": ["sources": [["url": "https://yt3.ggpht.com/a=s88-c", "width": 68]]]]]],
                ]],
            ]],
        ]]
        #expect(HomeFeed.parse(root).first?.avatar?.absoluteString == "https://yt3.ggpht.com/a=s88-c")
    }
}

@Suite("Canal a partir da foto")
struct ChannelLabelTests {
    @Test("Nome do canal na descrição de acessibilidade da foto")
    func label() {
        func node(_ s: String) -> Any { ["avatarStackViewModel": ["avatars": [["avatarViewModel": ["a11yLabel": s]]]]] }
        #expect(HomeFeed.channelFromAvatarLabel(node("Ir para o canal Ferrugem")) == "Ferrugem")
        #expect(HomeFeed.channelFromAvatarLabel(node("Go to channel Warner Music Brasil")) == "Warner Music Brasil")
        #expect(HomeFeed.channelFromAvatarLabel(node("Uma descrição qualquer")) == "")
        #expect(HomeFeed.channelFromAvatarLabel(nil) == "")
    }
}

@Suite("Playlists e Histórico")
struct ListTests {
    private func obj(_ s: String) throws -> Any { try JSONSerialization.jsonObject(with: Data(s.utf8)) }

    @Test("Página seguinte: a da lista, nunca a das recomendações")
    func continuation() throws {
        let more = #"{"continuationItemViewModel":{"continuationCommand":{"token":"LISTA"}}}"#
        let other = #"{"continuationItemViewModel":{"continuationCommand":{"token":"OUTRA"}}}"#
        #expect(HomeFeed.playlistContinuation(in: try obj(#"{"c":[{"itemSectionRenderer":{"contents":[{"lockupViewModel":{}},\#(more)]}},\#(other)]}"#)) == "LISTA")
        // última página: só sobra a das recomendações
        #expect(HomeFeed.playlistContinuation(in: try obj(#"{"c":[{"itemSectionRenderer":{"contents":[{"lockupViewModel":{}}]}},\#(other)]}"#)) == nil)
        let old = #"{"contents":[{"playlistVideoRenderer":{}},{"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"ANTIGA"}}}}]}"#
        #expect(HomeFeed.playlistContinuation(in: try obj(old)) == "ANTIGA")
    }

    @Test("Cabeçalho da playlist nos dois formatos")
    func header() throws {
        let new = try #require(HomeFeed.playlistInfo(in: try obj(#"""
        {"header":{"pageHeaderRenderer":{"content":{"pageHeaderViewModel":{"title":{"dynamicTextViewModel":{"text":{"content":"Curso"}}},
        "metadata":{"contentMetadataViewModel":{"metadataRows":[{"metadataParts":[{"avatarStack":{"avatarStackViewModel":{"text":{"content":"de Ana","commandRuns":[{"onTap":{"browseEndpoint":{"browseId":"UC1","canonicalBaseUrl":"/@ana"}}}]}}}}]},
        {"metadataParts":[{"text":{"content":"Playlist"}},{"text":{"content":"15 vídeos"}}]}]}},
        "heroImage":{"contentPreviewImageViewModel":{"image":{"sources":[{"url":"https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg","width":336}]},"overlays":[{"icon":{"sources":[{"clientResource":{"imageName":"PLAY"}}]}}]}}}}}}}
        """#)))
        #expect(new.title == "Curso" && new.owner == "de Ana" && new.ownerPath == "/@ana" && new.facts == ["15 vídeos"])
        #expect(new.covers.first?.absoluteString == "https://i.ytimg.com/vi/abcdefghijk/hq720.jpg")
        let old = try #require(HomeFeed.playlistInfo(in: try obj(#"{"header":{"playlistHeaderRenderer":{"title":{"simpleText":"Ver mais tarde"},"numVideosText":{"runs":[{"text":"606"},{"text":" vídeos"}]},"privacy":"PRIVATE"}}}"#)))
        #expect(old.title == "Ver mais tarde" && old.facts.last == "606 vídeos" && old.facts.count == 2)
    }

    @Test("Histórico por dias")
    func history() throws {
        func v(_ id: String) -> Video { Video(id: id, playlistId: nil, title: id, channel: "", meta: "", badge: nil, thumbnail: nil, avatar: nil, progress: nil) }
        func section(_ t: String, _ ids: [String]) -> String {
            let items = ids.map { #"{"lockupViewModel":{"contentId":"\#($0)","m":{"feedbackEndpoint":{"contentId":"\#($0)","feedbackToken":"T\#($0)","uiActions":{"hideEnclosingContainer":true}}}}}"# }
            return #"{"itemSectionRenderer":{"header":{"itemSectionHeaderRenderer":{"title":{"runs":[{"text":"\#(t)"}]}}},"contents":[\#(items.joined(separator: ","))]}}"#
        }
        var list = ["a", "b", "c"].map(v)
        HomeFeed.addHistoryDetails(&list, from: try obj("[" + section("Hoje", ["a", "b"]) + "," + section("quinta-feira", ["b", "c"]) + "]"))
        #expect(list.map(\.day) == ["Hoje", "Hoje", "Quinta-feira"])
        #expect(list.map(\.removeToken) == ["Ta", "Tb", "Tc"])
        list.append(v("d"))   // página seguinte, sem título: continua o mesmo dia
        #expect(VideoSection.byDay(list)?.map(\.videos.count) == [2, 2])
        #expect(VideoSection.byDay([v("x")]) == nil)
    }

    @Test("Ordenar e filtrar uma playlist")
    func filter() {
        func v(_ id: String, _ badge: String?, _ meta: String) -> Video { Video(id: id, playlistId: nil, title: id, channel: "", meta: meta, badge: badge, thumbnail: nil, avatar: nil, progress: nil) }
        let list = [v("a", "12:00", "1 M · há 2 dias"), v("b", "4:30", "há 3 anos"), v("c", "1:02:03", "há 5 h"), v("d", "EM DIRETO", ""), v("e", "10:00", "há 2 dias")]
        func ids(_ f: PlaylistFilter) -> String { f.apply(list) { $0.id == "b" }.map(\.id).joined() }
        #expect(list.map(\.seconds) == [720, 270, 3723, nil, 600])
        #expect(ids(PlaylistFilter()) == "abcde")
        #expect(ids(PlaylistFilter(order: .reversed)) == "edcba")
        #expect(ids(PlaylistFilter(order: .shortest)) == "beacd")   // sem duração: no fim, nos dois sentidos
        #expect(ids(PlaylistFilter(order: .longest)) == "caebd")
        #expect(ids(PlaylistFilter(order: .newest)) == "caebd")     // iguais: ordem da playlist
        #expect(ids(PlaylistFilter(order: .oldest)) == "baecd")
        #expect(ids(PlaylistFilter(length: .short)) == "be")
        #expect(ids(PlaylistFilter(length: .short, unwatched: true)) == "e")
        #expect(ids(PlaylistFilter(length: .long)) == "c")
    }

    @Test("Links de playlists abrem na app; os Mixes não")
    func links() {
        #expect(NativePage.forPath("/playlist?list=PLabc")?.playlistId == "PLabc")
        #expect(NativePage.forPath("/playlist?si=1&list=WL")?.title == L("Ver mais tarde"))
        #expect(NativePage.forPath("/playlist?list=RDabc") == nil)
        #expect(NativePage.forPath("/playlist?list=PL%2F..%2Fx") == nil)
    }
}

@Suite("Cor do vídeo e destaque")
struct TintTests {
    /// Imagem de uma cor, com um retângulo de outra
    private func image(_ base: CGColor, _ patch: CGColor, _ part: CGFloat) -> CGImage {
        let c = CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(base); c.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        c.setFillColor(patch); c.fill(CGRect(x: 0, y: 0, width: 64 * part, height: 36))
        return c.makeImage()!
    }

    @Test("A cor viva ganha ao cinzento; sem cor, nada")
    func tint() throws {
        let gray = CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1), blue = CGColor(red: 0.1, green: 0.2, blue: 0.9, alpha: 1)
        let t = try #require(VideoTint(image(gray, blue, 0.3)))
        #expect(abs(t.hue - 0.65) < 0.04 && t.saturation > 0.8)
        #expect(VideoTint(image(gray, blue, 0)) == nil)
        #expect(VideoTint(image(CGColor(red: 0, green: 0, blue: 0, alpha: 1), gray, 0.5)) == nil)
        let red = try #require(VideoTint(image(CGColor(red: 0.9, green: 0.05, blue: 0.1, alpha: 1), gray, 0.2)))
        #expect(red.hue > 0.95 || red.hue < 0.03)   // o vermelho está nas duas pontas da escala
    }

    @Test("Altura do destaque")
    func hero() {
        for card in [true, false] {
            for window: CGFloat in [500, 700, 900, 1400] {
                #expect(HeroStyle.compact.height(window: window, card: card) < HeroStyle.large.height(window: window, card: card))
            }
        }
        #expect(HeroStyle.off.height(window: 900, card: true) == 0)
    }
}

@Suite("Ver na TV")
struct CastTests {
    @Test("Avisos da TV partidos em qualquer sítio, com parênteses e aspas nos textos")
    func stream() {
        let text = "61\n[[0,[\"c\",\"SID1\",\"\",8]],[1,[\"S\",\"g\"]]]\n99\n[[2,[\"nowPlaying\",{\"videoId\":\"abc\",\"title\":\"é ] \\\"[ {\"}]]\n]"
            + "\n12\n[[3,[\"noop\"]]]\n"
        let all = LoungeStream.parse(text.replacingOccurrences(of: "\n]\n12", with: "]\n12"))
        #expect(all.map(\.name) == ["c", "S", "nowPlaying", "noop"])
        #expect(all.map(\.id) == [0, 1, 2, 3])
        #expect(all[0].args.first as? String == "SID1")
        #expect(all[2].info["videoId"] as? String == "abc")
        #expect(LoungeStream.parse("5\n[[1,").isEmpty)
    }

    @Test("Estado da TV: tempo, pausa, fim, anúncio e volume")
    func state() {
        let t0 = Date(timeIntervalSince1970: 1000)
        func m(_ n: String, _ d: [String: Any]) -> LoungeMessage { LoungeMessage(id: 1, name: n, args: [d]) }
        var s = TVState()
        s.apply(m("nowPlaying", ["videoId": "a", "currentTime": "10.5", "duration": "100", "state": "1"]), now: t0)
        #expect(s.status == .playing && s.videoId == "a")
        #expect(s.time(at: t0 + 5) == 15.5)
        #expect(s.time(at: t0 + 500) == 100)             // nunca passa do fim
        s.apply(m("onStateChange", ["currentTime": "20", "duration": "100", "state": "2"]), now: t0)
        #expect(s.paused && s.time(at: t0 + 50) == 20)
        s.apply(m("onStateChange", ["currentTime": "30", "duration": "100", "state": "3"]), now: t0)
        #expect(s.status == .buffering)
        s.apply(m("onStateChange", ["currentTime": "30", "duration": "100", "state": "1081"]), now: t0)
        s.apply(m("adPlaying", ["isSkipEnabled": "true"]), now: t0)
        #expect(s.status == .ad && s.canSkipAd && s.time(at: t0 + 9) == 30)
        s.apply(m("onStateChange", ["currentTime": "99.5", "duration": "100", "state": "0"]), now: t0)
        #expect(s.status == .stopped && !s.canSkipAd)
        s.apply(m("onVolumeChanged", ["volume": "35", "muted": "false"])); #expect(s.volume == 35)
        s.apply(m("onHasPreviousNextChanged", ["hasPrevious": "false", "hasNext": "true"])); #expect(s.hasNext && !s.hasPrevious)
        s.apply(m("onVolumeChanged", ["volume": "35", "muted": "true"])); #expect(s.volume == 0)
        s.apply(m("nowPlaying", [:]), now: t0); #expect(s.videoId == nil && s.status == .stopped)
        s.apply(m("onStateChange", ["currentTime": "nan", "duration": "inf", "state": "1"]), now: t0)
        #expect(s.position == 0 && s.duration == 0)
        s.apply(m("loungeScreenDisconnected", [:])); #expect(s.closed)
    }

    @Test("Os pedidos à TV levam o Origin (sem ele a LG responde 403)")
    func origin() throws {
        let r = DIALDiscovery.appRequest(try #require(URL(string: "http://192.0.2.1:36866/apps/YouTube")), timeout: 3)
        #expect(r.value(forHTTPHeaderField: "Origin") == "https://www.youtube.com")
    }

    @Test("Comandos seguidos: só vai o que ainda interessa")
    func replaced() {
        #expect(LoungeSession.replaced(by: "pause").contains("play"))
        #expect(LoungeSession.replaced(by: "seekTo") == ["seekTo"])
        #expect(LoungeSession.replaced(by: "setPlaylist").contains("seekTo"))
        #expect(!LoungeSession.replaced(by: "setPlaylist").contains("setVolume"))
        #expect(LoungeSession.replaced(by: "skipAd").isEmpty)
    }

    @Test("A mesma TV não aparece duas vezes")
    func merge() {
        let saved = [CastScreen(name: "Sala", screenId: "s1", appURL: "http://tv/YouTube"), CastScreen(name: "Quarto", screenId: "s2", appURL: nil)]
        // fechada (sem screenId) e por estrear
        let l = CastScreen.merge(found: [CastScreen(name: "Nova", screenId: nil, appURL: "http://nova/YouTube"),
                                         CastScreen(name: "BRAVIA 4K", screenId: nil, appURL: "http://tv/YouTube")], saved: saved)
        #expect(l.map(\.name) == ["Sala", "Quarto", "Nova"])
        #expect(l[0].screenId == "s1" && l[0].appURL != nil)
        // o screenId mudou (app reinstalada): continua a ser a mesma, com o novo
        let m = CastScreen.merge(found: [CastScreen(name: "BRAVIA", screenId: "novo", appURL: "http://tv/YouTube")], saved: saved)
        #expect(m.map(\.name) == ["Sala", "Quarto"] && m[0].screenId == "novo")
    }

    @Test("TV que mudou de porta: a mesma, com o endereço novo")
    func mergePort() {
        let saved = [CastScreen(name: "Sala", screenId: "s1", appURL: "http://10.0.0.5:1111/apps/YouTube")]
        let l = CastScreen.merge(found: [CastScreen(name: "webOS", screenId: nil, appURL: "http://10.0.0.5:2222/apps/YouTube")], saved: saved)
        #expect(l.count == 1 && l[0].name == "Sala" && l[0].screenId == "s1" && l[0].appURL?.contains(":2222/") == true)
        // outra app do YouTube aberta no mesmo endereço, com o seu próprio id: não se confunde
        #expect(CastScreen.merge(found: [CastScreen(name: "Outra", screenId: "s9", appURL: "http://10.0.0.5:2222/apps/YouTube")], saved: saved).count == 2)
    }

    @Test("Android TV: anúncio na rede, sem colunas; junta-se à mesma TV já conhecida")
    func googleCast() {
        let tv = GoogleCast.screen(service: "BRAVIA-abc", txt: ["fn": "Sala", "md": "BRAVIA 4K", "ca": "264709"])
        #expect(tv?.name == "Sala" && tv?.castService == "BRAVIA-abc")
        #expect(GoogleCast.screen(service: "x", txt: ["fn": "Coluna", "ca": "199172"]) == nil)
        #expect(GoogleCast.screen(service: "x", txt: ["fn": "", "md": "Chromecast"])?.name == "Chromecast")
        // responde às duas procuras: uma só
        let dial = CastScreen(name: "Sala", screenId: nil, appURL: "http://tv/YouTube")
        let both = CastScreen.merge(found: [dial, tv!], saved: [])
        #expect(both.count == 1 && both[0].appURL != nil && both[0].castService != nil)
        // já usada, com outro nome dado pela pessoa
        let saved = CastScreen(name: "A minha TV", screenId: "s1", appURL: nil, castService: "BRAVIA-abc")
        let l = CastScreen.merge(found: [tv!], saved: [saved])
        #expect(l.count == 1 && l[0].name == "A minha TV" && l[0].screenId == "s1")
        // as TVs guardadas por versões anteriores continuam a abrir
        let old = try? JSONDecoder().decode(CastScreen.self, from: Data(#"{"name":"Sala","screenId":"s1"}"#.utf8))
        #expect(old?.screenId == "s1" && old?.castService == nil)
    }

    @Test("Mensagens do Google Cast: ida e volta, e lixo recusado")
    func castMessages() {
        let m = CastMessage(destination: "web-1", namespace: "urn:x", payload: String(repeating: "ã", count: 300))
        let d = m.framed
        #expect(d.prefix(4).reduce(0) { $0 << 8 | Int($1) } == d.count - 4)
        #expect(CastMessage(body: d.dropFirst(4)) == m)
        for n in 0..<(d.count - 4) { _ = CastMessage(body: d.dropFirst(4).prefix(n)) }   // cortada em qualquer sítio: não rebenta
        #expect(CastMessage(body: Data([0x12, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01])) == nil)
        #expect(CastMessage(body: Data()) == nil)
    }

    @Test("Números absurdos da TV não fecham a app")
    func hugeNumbers() {
        var s = TVState()
        s.apply(LoungeMessage(id: 1, name: "onStateChange", args: [["state": "1e30", "currentTime": "1e300", "duration": "nan"]]))
        #expect(s.position < 1e9 && s.duration == 0)
    }
}

@Suite("Revisão do código")
struct ReviewTests {
    @Test("Avisos: esquece os vídeos mais antigos, nunca os acabados de ver")
    func notified() {
        let known = (1...600).map { "v\($0)" }
        let r = NewVideoNotifier.remember(["n1", "n2", "v600"], in: known)
        #expect(r.count == 600 && r.suffix(3) == ["v600", "n2", "n1"])
        #expect(!r.contains("v1") && !r.contains("v2") && r.contains("v3"))
        #expect(NewVideoNotifier.remember(["a", "a"], in: []) == ["a"])
    }

    /// Corre o script verdadeiro numa pasta temporária, com um "open" que só escreve o que lhe pedem
    private func swap(blocked: Bool) throws -> (version: String, opened: Bool) {
        let fm = FileManager.default, d = fm.temporaryDirectory.appendingPathComponent("lumen-troca-\(UUID().uuidString)")
        let apps = d.appendingPathComponent("apps"), old = apps.appendingPathComponent("App.app"), new = d.appendingPathComponent("novo/App.app")
        for (u, v) in [(old, "1"), (new, "2")] {
            try fm.createDirectory(at: u, withIntermediateDirectories: true)
            try v.write(to: u.appendingPathComponent("v"), atomically: true, encoding: .utf8)
        }
        if blocked { try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: apps.path) }
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: apps.path); try? fm.removeItem(at: d) }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", "open() { echo ABRIR }\n" + UpdateChecker.swapScript, "lumen-update", "999999", old.path, new.path]
        p.standardOutput = out; p.standardError = Pipe()
        try p.run(); p.waitUntilExit()
        let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (try String(contentsOf: old.appendingPathComponent("v"), encoding: .utf8), text.contains("ABRIR"))
    }

    @Test("Atualizar: troca a app; se não puder, a antiga abre-se na mesma")
    func update() throws {
        #expect(try swap(blocked: false) == ("2", true))
        #expect(try swap(blocked: true) == ("1", true))
    }

    @Test("Cookies de uma resposta")
    func cookies() throws {
        let u = try #require(URL(string: "https://www.youtube.com/x"))
        let r = HTTPURLResponse(url: u, statusCode: 200, httpVersion: nil, headerFields: ["Set-Cookie": "A=1; Domain=.youtube.com; Path=/; Secure"])
        #expect(HomeFeed.cookies(in: r).map(\.name) == ["A"])
        #expect(HomeFeed.cookies(in: nil).isEmpty)
    }

    @Test("Duração escrita no cartão")
    func badgeSeconds() {
        #expect(PlayerState.seconds(clock: "12:34") == 754)
        #expect(PlayerState.seconds(clock: "1:02:03") == 3723)
        for bad in ["EM DIRETO", "Short", "", "12", "1:2:3:4", ":30", "-1:20x"] { #expect(PlayerState.seconds(clock: bad) == nil, "\(bad)") }
    }

    @Test("A miniatura só sai quando o vídeo anda")
    @MainActor func poster() {
        let p = PlayerState()
        p.apply(["t": 0.0, "d": 600.0, "paused": true]); #expect(!p.started)
        p.apply(["t": 300.0, "paused": false, "waiting": true]); #expect(!p.started)
        p.apply(["t": 300.0, "waiting": false]); #expect(!p.started)
        p.apply(["t": 300.3]); #expect(p.started)
        // um salto para o ponto de retoma não é o vídeo a andar
        let q = PlayerState()
        q.apply(["t": 0.0, "paused": false, "waiting": false]); q.apply(["t": 300.0]); #expect(!q.started)
    }
}

@Suite("Escolher vários vídeos e verificação do YouTube")
struct SelectionTests {
    private func video(_ n: Int, playlist: String? = nil, badge: String? = "1:00") -> Video {
        Video(id: "video-0000\(n)", playlistId: playlist, title: "V\(n)", channel: "", meta: "", badge: badge, thumbnail: nil, avatar: nil, progress: nil)
    }

    @Test("Marca pela ordem dos cliques e desmarca")
    func toggle() {
        var s = VideoSelection()
        s.toggle(video(3)); s.toggle(video(1)); s.toggle(video(2)); s.toggle(video(1))
        #expect(s.videos.map(\.title) == ["V3", "V2"])
        s.toggle(video(5, playlist: "PL1")); s.toggle(video(6, badge: "Short"))
        #expect(s.videos.count == 2)
    }

    @Test("⇧-clique marca até ali, nos dois sentidos, sem repetir nem apanhar playlists")
    func range() {
        let list = [video(0), video(1), video(2, playlist: "PL1"), video(3), video(4)]
        var s = VideoSelection()
        s.toggle(list[3]); s.extend(to: list[0], in: list)
        #expect(s.videos.map(\.title) == ["V3", "V0", "V1"])
        s.extend(to: list[4], in: list)
        #expect(s.videos.map(\.title) == ["V3", "V0", "V1", "V4"])
        var alone = VideoSelection()
        alone.extend(to: list[1], in: list)   // sem um primeiro clique marca só esse
        #expect(alone.videos.map(\.title) == ["V1"])
    }

    @Test("Modo sofá: as setas não saem das filas e cada fila lembra-se da coluna")
    func couchFocus() {
        let rows = [CouchRow(id: "a", title: "A", videos: [video(1), video(2), video(3)]), CouchRow(id: "b", title: "B", videos: [video(4)])]
        var f = CouchFocus()
        #expect(f.video(in: []) == nil)
        f.move(dx: -1, dy: -1, in: rows)
        #expect(f.video(in: rows)?.title == "V1")
        for _ in 0..<5 { f.move(dx: 1, dy: 0, in: rows) }
        #expect(f.video(in: rows)?.title == "V3")
        f.move(dx: 0, dy: 3, in: rows); f.move(dx: 1, dy: 0, in: rows)
        #expect(f.video(in: rows)?.title == "V4")
        f.move(dx: 0, dy: -1, in: rows)
        #expect(f.video(in: rows)?.title == "V3")
        // as filas encolheram entretanto (canal bloqueado)
        #expect(f.video(in: [CouchRow(id: "a", title: "A", videos: [video(1)])])?.title == "V1")
    }

    @Test("⇧-clique: o mesmo vídeo em duas filas não arrasta as filas pelo meio")
    func rangeAcrossShelves() {
        let list = [video(1), video(2), video(3), video(4), video(1), video(5), video(6)]
        var s = VideoSelection()
        s.toggle(list[4]); s.extend(to: list[6], in: list)
        #expect(s.videos.map(\.title) == ["V1", "V5", "V6"])
        s.remove(["video-00005"])
        #expect(s.videos.map(\.title) == ["V1", "V6"])
    }

    @Test("Playlists de vários vídeos: junta as respostas de cada um")
    func merge() {
        func o(_ id: String, _ has: Set<String>) -> AccountAPI.PlaylistOption { .init(id: id, title: id, privacy: "PRIVATE", has: has) }
        let all = AccountAPI.merge(AccountAPI.merge([], [o("WL", ["a"]), o("P", [])]), [o("WL", ["b"]), o("P", ["b"])])
        #expect(all == [o("WL", ["a", "b"]), o("P", ["b"])])
    }

    @Test("Verificação: junta várias respostas curtas antes de dar erro")
    func gather() async {
        struct Down: Error {}
        var calls = 0
        let ok = await HealthReport.gather(atLeast: 5, pause: .zero) { (_: String) async throws -> [Video] in
            calls += 1
            if calls == 1 { throw Down() }
            return [self.video(0), self.video(calls), self.video(calls + 4)]
        }
        #expect(calls == 3 && ok?.count == 5)
        calls = 0
        let few = await HealthReport.gather(atLeast: 5, words: ["a", "b", "c", "d"], pause: .zero) { (_: String) async throws -> [Video] in calls += 1; return [self.video(1)] }
        #expect(calls == 4 && few?.count == 1)   // sempre os mesmos: continua a dar erro
        #expect(await HealthReport.gather(atLeast: 1, words: ["a", "b"], pause: .zero) { (_: String) async throws -> [Video] in throw Down() } == nil)
    }
}

@Suite("Tempo visto e fila guardada")
struct StatsTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Lisbon")!; return c }
    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

    @Test("Soma por dia, hora e canal")
    func add() {
        var l = WatchLog()
        l.add(60, channel: "A", path: "/@a", at: at(2026, 3, 10, 9), calendar: cal)
        l.add(30, channel: "B", path: nil, at: at(2026, 3, 10, 21), calendar: cal)
        l.add(45, channel: nil, path: nil, at: at(2026, 3, 9, 21), calendar: cal)
        l.add(-5, channel: "A", path: nil, at: at(2026, 3, 10, 9), calendar: cal)
        let s = l.summary(days: 7, now: at(2026, 3, 10, 23), calendar: cal)
        #expect(s.total == 135 && s.bars.count == 7 && s.bars.last?.seconds == 90 && s.bars[5].seconds == 45)
        #expect(s.channels.map(\.name) == ["A", "B"] && s.channels[0].path == "/@a")
        #expect(s.hours[9] == 60 && s.hours[21] == 75)
        #expect(s.average == 67.5 && s.previous == nil)   // só dois dias contados
    }

    @Test("A mudança da hora não salta nem repete dias")
    func dst() {
        for now in [at(2026, 3, 31, 0), at(2026, 10, 27, 23)] {
            let bars = WatchLog().summary(days: 30, now: now, calendar: cal).bars
            #expect(Set(bars.map { WatchLog.key($0.date, cal) }).count == 30)
        }
    }

    @Test("Compara com o período anterior só quando está completo")
    func previous() {
        var l = WatchLog()
        for d in 1...14 { l.add(Double(d) * 60, channel: "A", path: nil, at: at(2026, 5, d, 12), calendar: cal) }
        #expect(l.summary(days: 7, now: at(2026, 5, 14, 20), calendar: cal).previous == 1680.0)
        #expect(l.summary(days: 7, now: at(2026, 5, 13, 20), calendar: cal).previous == nil)
    }

    @Test("Limite do dia, mais tempo e o dia seguinte")
    func limit() {
        var l = WatchLog()
        let now = at(2026, 5, 1, 20), tomorrow = at(2026, 5, 2, 8)
        #expect(l.remaining(at: now, cal) == nil)
        l.limit = 60
        l.add(3700, channel: nil, path: nil, at: now, calendar: cal)
        #expect(l.remaining(at: now, cal) == -100)
        l.extend(900, at: now, cal)
        #expect(l.remaining(at: now, cal) == 900)
        #expect(l.remaining(at: tomorrow, cal) == 3600)   // o tempo a mais era só para hoje
    }

    @Test("Guarda só o último ano")
    func prune() {
        var l = WatchLog()
        for d in 0..<400 { l.add(1, channel: "c\(d)", path: "/@c\(d)", at: cal.date(byAdding: .day, value: d, to: at(2025, 1, 1, 12))!, calendar: cal) }
        #expect(l.days.count == WatchLog.keptDays && l.paths.count == WatchLog.keptDays && l.paths["c0"] == nil)
    }

    @Test("A fila volta igual, pela ordem; vazia fica vazia")
    func queue() throws {
        let q = ["jNQXAC9IVRw", "aqz-KE-bpKQ"].map {
            Video(id: $0, playlistId: nil, title: "T \($0)", channel: "C", meta: "", badge: "1:00", thumbnail: nil, avatar: nil, progress: nil, channelPath: "/@c")
        }
        let back = QueueStore.decode(try #require(QueueStore.encode(q)))
        #expect(back.map(\.id) == q.map(\.id) && back[0].title == q[0].title && back[0].channelPath == "/@c" && back[0].badge == "1:00")
        #expect(QueueStore.decode(try #require(QueueStore.encode([]))).isEmpty && QueueStore.decode(Data("x".utf8)).isEmpty)
    }
}

@Suite("Cor da app")
struct AccentTests {
    @Test("Lê RRGGBB e recusa o resto")
    func parse() {
        #expect(AccentChoice.rgb("FF0000").map { $0.0 == 1 && $0.1 == 0 && $0.2 == 0 } == true)
        #expect(AccentChoice.rgb("") == nil && AccentChoice.rgb("azul00") == nil && AccentChoice.rgb("+12345") == nil && AccentChoice.rgb("FFF") == nil)
    }

    @Test("Qualquer cor fica legível com branco por cima e sobre preto; as amostras não mudam")
    func contrast() throws {
        for hex in ["FFFFFF", "000000", "FFFF00", "00FF00", "000080", "123456"] + AccentChoice.presets.map(\.hex) {
            let l = AccentChoice.luminance(AccentChoice.readable(try #require(AccentChoice.rgb(hex))))
            #expect(1.05 / (l + 0.05) >= 3 && (l + 0.05) / 0.05 >= 3, "\(hex)")
        }
        for p in AccentChoice.presets {
            let c = try #require(AccentChoice.rgb(p.hex))
            #expect(AccentChoice.readable(c) == c, "\(p.name)")
        }
    }
}

@Test("Tamanho das letras do chat: um valor desconhecido conta como normal")
func chatTextSize() {
    #expect(ChatTextSize.allCases.map(\.zoom) == ChatTextSize.allCases.map(\.zoom).sorted())
    #expect(ChatTextSize(rawValue: "enorme") == nil && ChatTextSize.normal.zoom == 1)
}

@Suite("Diretos e vídeos marcados")
struct LiveAndUpcomingTests {
    @Test("Recuar num direto: a janela, o atraso e quando conta como agora")
    @MainActor func liveState() {
        let p = PlayerState()
        p.apply(["live": true, "dvr": "43186,3.2,1"])
        #expect(p.canRewindLive && p.atLive)
        p.apply(["dvr": "43186,28,0"])
        #expect(p.atLive)   // atraso normal da emissão
        p.holdLive(behind: 18)   // recuou 10 s de propósito
        #expect(!p.atLive)
        p.liveHeldUntil = .distantPast
        p.apply(["dvr": "43186,620.5,0"])
        #expect(!p.atLive && p.liveBehind == 620.5)
        p.holdLive(behind: 0)   // carregou em "Ir para o direto": o atraso antigo que ainda chega não conta
        p.apply(["dvr": "43186,620.5,0"])
        #expect(p.atLive)
        p.reset()
        #expect(!p.canRewindLive && p.liveBehind == 0)
        p.apply(["live": true, "dvr": "0,2.0,1"])   // o canal não deixa recuar
        #expect(!p.canRewindLive)
        p.apply(["dvr": "nan,1,0"]); p.apply(["dvr": ""])
        #expect(p.liveWindow == 0)
    }

    @Test("A hora de um vídeo marcado vem da página; num que já começou, não há")
    func startsAt() {
        let page = #"..."isUpcoming":true,..."liveBroadcastDetails":{"isLiveNow":false,"startTimestamp":"2027-01-07T01:00:00+00:00"}..."#
        #expect(CommentsAPI.startsAt(page) == Date(timeIntervalSince1970: 1_799_283_600))
        #expect(CommentsAPI.startsAt(page.replacingOccurrences(of: #""isUpcoming":true,"#, with: "")) == nil)
    }

    @Test("O aviso fica marcado para o instante certo, seja qual for o fuso do Mac")
    func trigger() {
        let date = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 86_400 * 9).rounded())
        #expect(Reminders.trigger(date).nextTriggerDate() == date)
    }

    @Test("«Agendado para…» não é o nome do canal, nas quatro línguas")
    func schedule() {
        for s in ["Agendado para 06/01/27, 17:00", "Scheduled for 1/6/27, 5:00 PM", "Programado para el 6/1/27, 17:00", "Planifié pour le 06/01/2027 17:00"] {
            #expect(HomeFeed.isSchedule(s), "\(s)")
        }
        for s in ["Estreia Filmes", "Programados", "Première", "CNET", "Agendados Podcast"] { #expect(!HomeFeed.isSchedule(s), "\(s)") }
        for b in ["Brevemente", "Upcoming", "Próximamente", "À venir"] {
            #expect(Video(id: "x", playlistId: nil, title: "", channel: "", meta: "", badge: b, thumbnail: nil, avatar: nil, progress: nil).isUpcoming)
        }
    }

    @Test("Só as repetições com o chat gravado trazem o código do chat")
    func chatReplay() {
        func page(_ replay: String) -> String {
            #"<script>var ytInitialData = {"contents":{"twoColumnWatchNextResults":{"conversationBar":{"liveChatRenderer":{"continuations":[{"reloadContinuationData":{"continuation":"op2w0w"}}]"# + replay + #"}}}}};</script>"#
        }
        #expect(CommentsAPI.parseWatchPage(page(#","isReplay":true"#), videoId: "x").info.chatReplay == "op2w0w")
        #expect(CommentsAPI.parseWatchPage(page(""), videoId: "x").info.chatReplay == nil)
    }
}

@Suite("Letra das músicas")
struct LyricsTests {
    @Test("Versos com tempos: repetidos, pausas seguidas e lixo")
    func lrc() throws {
        let l = try #require(Lyrics(lrc: "[ar:X]\n[00:10.50] Um\n[00:20.00]\n[00:21]\n[01:05.123][00:30.00]Refrão\nsem tempo"))
        #expect(l.lines.map(\.text) == ["Um", "♪", "Refrão", "Refrão"])
        #expect(l.lines.map(\.time) == [10.5, 20, 30, 65.123])
        #expect(l.current(at: 5) == nil && l.current(at: 10.5) == 0 && l.current(at: 64) == 2 && l.current(at: 900) == 3)
        #expect(Lyrics(lrc: "[00:01.00]") == nil && Lyrics(lrc: "") == nil && Lyrics(plain: " \n") == nil)
        #expect(Lyrics(plain: "a\n\nb")?.synced == false)
    }

    @Test("Artista e canção a partir do título do vídeo")
    func names() {
        func n(_ t: String, _ c: String = "Canal") -> [String]? { SongName(title: t, channel: c).map { [$0.artist, $0.track] } }
        #expect(n("Rick Astley - Never Gonna Give You Up (Official Video) (4K Remaster)") == ["Rick Astley", "Never Gonna Give You Up"])
        #expect(n("Self Control", "Laura Branigan - Topic") == ["Laura Branigan", "Self Control"])
        #expect(n("Hello", "RickAstleyVEVO") == ["Rick Astley", "Hello"])
        #expect(n("A – B ft. C [Lyrics] | Letra") == ["A", "B"])
        #expect(n("X - Song (Acoustic)") == ["X", "Song (Acoustic)"])
        #expect(n("Jay-Z - Numb") == ["Jay-Z", "Numb"])
        #expect(n("(Official Video)") == nil)
    }

    @Test("Só usa tempos de uma gravação com a mesma duração, e nunca outra canção")
    func pick() {
        let song = SongName(artist: "Beyoncé", track: "Halo")
        func r(_ a: String, _ t: String, _ d: Double) -> LyricsAPI.Result { .init(trackName: t, artistName: a, duration: d, plainLyrics: "texto", syncedLyrics: "[00:01.00]verso") }
        #expect(LyricsAPI.pick([r("Beyonce", "Halo", 230), r("Beyonce", "Halo (Live)", 262)], song: song, duration: 261)?.synced == true)
        #expect(LyricsAPI.pick([r("Beyonce", "Halo", 230)], song: song, duration: 261)?.synced == false)
        #expect(LyricsAPI.pick([r("Outra", "Halo", 261), r("Beyonce", "Sorry", 261)], song: song, duration: 261) == nil)
    }
}

@Suite("Segurar para acelerar")
@MainActor
struct BoostTests {
    @Test("Vai a 2× e volta à velocidade de antes; nos diretos, em pausa ou já a 2× não faz nada")
    func boost() {
        let p = PlayerState()
        p.apply(["paused": false, "d": 100.0, "rate": 1.25])
        #expect(p.canBoost)
        p.startBoost()
        p.apply(["rate": 1.25])   // a página ainda não aplicou
        #expect(p.rate == 2 && p.boosting && !p.canBoost)
        #expect(p.stopBoost() == 1.25 && p.rate == 1.25 && p.stopBoost() == nil)
        p.apply(["paused": true]); #expect(!p.canBoost)
        p.apply(["paused": false, "rate": 2.0]); #expect(!p.canBoost)
        p.apply(["rate": 1.0, "live": true]); #expect(!p.canBoost)
    }
}

@Suite("Descrição numa linha")
struct DescriptionStartTests {
    @Test("Mostra a primeira linha com texto")
    func start() {
        var w = WatchInfo()
        #expect(w.descriptionStart == "")
        w.description = " \n\n  Olá a todos \nsegunda"
        #expect(w.descriptionStart == "Olá a todos")
    }
}

@Suite("Definições") @MainActor
struct SettingsTests {
    @Test("Os separadores antigos abrem a página nova certa")
    func migration() {
        #expect(SettingsPage(stored: "general") == .appearance)
        #expect(SettingsPage(stored: "filters") == .skip)
        #expect(SettingsPage(stored: "playback") == .playback)
        #expect(SettingsPage(stored: "accounts") == .accounts)
        #expect(SettingsPage(stored: "???") == .appearance)
    }

    @Test("Pesquisa sem acentos nem maiúsculas, com todas as páginas na barra")
    func search() {
        #expect(SettingsPage.search("LEGENDAS").contains { $0.page == .captions })
        #expect(SettingsPage.search("reproducao").count >= 5)
        #expect(SettingsPage.search("spotlight").map(\.page) == [.mac])
        #expect(SettingsPage.search("  ").isEmpty && SettingsPage.search("xyzxyz").isEmpty)
        #expect(Set(SettingsPage.groups.joined()).union([.accounts]) == Set(SettingsPage.allCases))
        let ids = SettingsPage.allCases.flatMap { p in p.options.map { p.rawValue + $0 } }
        #expect(Set(ids).count == ids.count)
    }

    @Test("Repor não toca em contas, histórico nem canais escondidos")
    func reset() {
        for k in SettingsReset.keys {
            #expect(!k.hasPrefix("yt") && !k.lowercased().contains("block") || k == Pref.sponsorBlock, "\(k)")
        }
        #expect(!SettingsReset.keys.contains(Pref.subGroups) && !SettingsReset.keys.contains("settingsTab"))
    }
}
