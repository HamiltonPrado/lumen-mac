import CoreGraphics
import Foundation
import Testing
@testable import TubeLimpo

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
