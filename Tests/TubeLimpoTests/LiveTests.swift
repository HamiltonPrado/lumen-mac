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
        let videos = try #require(await HealthReport.gather(atLeast: 10) {
            try await HomeFeed.fetch(path: "/results?search_query=\($0)", cookie: cookie)
        }, "a pesquisa não respondeu")
        expectUsable(videos, atLeast: 10, "pesquisa ao vivo")
    }

    @Test("Canal")
    func channel() async throws {
        let load = try #require(await HealthReport.again({ try await HomeFeed.fetchChannel(path: "/@RickAstleyYT", cookie: cookie) }, until: { $0.info != nil }), "o canal não respondeu")
        let (info, videos) = (load.info, load.videos)
        let i = try #require(info, "canal sem cabeçalho")
        #expect(load.tabs.contains { $0.name == "videos" }, "sem o separador Vídeos")
        #expect(i.title == "Rick Astley")
        #expect(i.avatar != nil)
        expectReadableStat(i.subtitle, "cabeçalho do canal")
        #expect(load.tabs.count >= 3, "só \(load.tabs.count) separadores")
        expectUsable(videos, atLeast: 12, "canal ao vivo", needsChannel: false)
    }

    @Test("Página do vídeo")
    func watch() async throws {
        let (panel, info) = try #require(await HealthReport.again({ try await CommentsAPI.watchPage(videoId: "dQw4w9WgXcQ") }, until: { !$0.info.title.isEmpty }), "a página do vídeo não respondeu")
        #expect(info.ownerName == "Rick Astley")
        #expect(!info.description.isEmpty)
        expectReadableStat(info.views, "visualizações do vídeo")
        expectReadableStat(info.ownerSubs, "subscritores no vídeo")
        #expect(info.storyboard != nil, "sem miniaturas para a barra de tempo")
        expectUsable(info.related, atLeast: 5, "relacionados ao vivo")
        #expect(panel != nil, "sem painel de comentários")
    }

    @Test("Pesquisa de Shorts")
    func shortsSearch() async throws {
        let page = try #require(await HealthReport.again({ try await HomeFeed.fetchList(path: SearchFilter(kind: .shorts).resultsPath("iphone"), cookie: cookie) }, until: { $0.shorts.count >= 10 }), "a pesquisa não respondeu")
        #expect(page.shorts.count >= 10, "só \(page.shorts.count) Shorts")
        #expect(page.shorts.allSatisfy { !$0.title.isEmpty && $0.thumbnail != nil })
        for s in page.shorts { expectReadableStat(s.meta, "visualizações do Short") }
        #expect(page.next != nil, "sem página seguinte")
    }

    @Test("Pesquisa de canais")
    func channelSearch() async throws {
        let c = try #require(await SearchAPI.channels("mkbhd").first, "sem canais")
        #expect(!c.name.isEmpty)
        #expect(c.avatar != nil, "canal sem foto")
        expectReadableStat(c.subscribers, "subscritores na pesquisa")
    }

    @Test("Sugestões da pesquisa")
    func suggestions() async {
        let s = await SearchAPI.suggestions("rick ast")
        #expect(s.count >= 3, "sugestões: \(s)")
    }

    @Test("Playlist: cabeçalho, vídeos e página seguinte")
    func playlist() async throws {
        let page = try #require(await HealthReport.again({ try await HomeFeed.fetchList(path: "/playlist?list=PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI", cookie: cookie) }, until: { $0.playlist != nil && $0.videos.count >= 50 }), "a playlist não respondeu")
        expectUsable(page.videos, atLeast: 50, "playlist ao vivo")
        #expect(page.next != nil, "sem página seguinte (a playlist tem mais de 100 vídeos)")
        let info = try #require(page.playlist, "playlist sem cabeçalho")
        #expect(info.cover != nil && !info.owner.isEmpty && !info.facts.isEmpty)
    }

    @Test("Página dos Shorts")
    func shorts() async throws {
        let root = await HealthReport.again({ try await HomeFeed.fetchRoot(path: "/shorts/", cookie: cookie) }, until: { $0 != nil }) ?? nil
        #expect(root != nil, "página dos Shorts sem dados")
    }
}
