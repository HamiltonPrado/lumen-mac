import Foundation
import Testing
@testable import TubeLimpo

/// Os mesmos testes contra o YouTube verdadeiro, sem sessão. Só correm com LUMEN_LIVE=1
/// (no GitHub, todos os dias: se falharem abre-se uma issue — o YouTube mudou alguma coisa).
@Suite("YouTube ao vivo (LUMEN_LIVE=1)", .enabled(if: ProcessInfo.processInfo.environment["LUMEN_LIVE"] == "1"),
       .serialized)
struct LiveTests {
    /// "aviso de cookies já respondido": sem isto, na Europa o YouTube responde com a página de consentimento
    let cookie = "SOCS=CAI"

    @Test("Pesquisa")
    func search() async throws {
        let videos = try await HomeFeed.fetch(path: "/results?search_query=synthwave", cookie: cookie)
        expectUsable(videos, atLeast: 10, "pesquisa ao vivo")
    }

    @Test("Canal")
    func channel() async throws {
        let (info, videos) = try await HomeFeed.fetchChannel(path: "/@RickAstleyYT", cookie: cookie)
        let i = try #require(info, "canal sem cabeçalho")
        #expect(i.title == "Rick Astley")
        #expect(i.avatar != nil)
        expectUsable(videos, atLeast: 12, "canal ao vivo", needsChannel: false)
    }

    @Test("Página do vídeo")
    func watch() async throws {
        let (panel, info) = try await CommentsAPI.watchPage(videoId: "dQw4w9WgXcQ")
        #expect(info.ownerName == "Rick Astley")
        #expect(!info.description.isEmpty)
        #expect(info.storyboard != nil, "sem miniaturas para a barra de tempo")
        expectUsable(info.related, atLeast: 5, "relacionados ao vivo")
        #expect(panel != nil, "sem painel de comentários")
    }

    @Test("Sugestões da pesquisa")
    func suggestions() async {
        let s = await SearchAPI.suggestions("rick ast")
        #expect(s.count >= 3, "sugestões: \(s)")
    }

    @Test("Página dos Shorts")
    func shorts() async throws {
        let root = try await HomeFeed.fetchRoot(path: "/shorts/", cookie: cookie)
        #expect(root != nil, "página dos Shorts sem dados")
    }
}
