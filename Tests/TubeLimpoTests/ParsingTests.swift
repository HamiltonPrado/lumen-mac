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

