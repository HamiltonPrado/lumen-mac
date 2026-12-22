import Foundation
import os
import WebKit

/// Lê os feeds do YouTube sem abrir o site: um pedido HTTP com os cookies da sessão
/// e extrai o `ytInitialData` que vem no HTML. Muito mais leve do que renderizar a página.
enum HomeFeed {
    @MainActor
    static func cookieHeader(from store: WKWebsiteDataStore) async -> (header: String, loggedIn: Bool) {
        let cookies = await store.httpCookieStore.allCookies()
            .filter { $0.domain.hasSuffix("youtube.com") }
        let header = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        let loggedIn = cookies.contains { $0.name == "LOGIN_INFO" || $0.name == "SAPISID" || $0.name == "__Secure-3PSID" }
        return (header, loggedIn)
    }

    static func fetch(path: String, cookie: String) async throws -> [Video] {
        let root = try await fetchRoot(path: path, cookie: cookie)
        return await Task.detached(priority: .userInitiated) { root.map(parse) ?? [] }.value
    }

    /// Canal: cabeçalho + vídeos. Tenta o separador "Vídeos"; se não existir (canais de tópico
    /// como "Música"), usa os vídeos da página principal do canal.
    /// A página do canal: cabeçalho, vídeos, separadores e o conteúdo do Início
    struct ChannelLoad: Sendable {
        var info: ChannelInfo?
        var videos: [Video]
        var tabs: [ChannelTab] = []
        var browseId: String?
        var searchParams: String?
        var home: ChannelTabPage?
        var videosPage: ChannelTabPage?
    }

    static func fetchChannel(path: String, cookie: String) async throws -> ChannelLoad {
        let base = path.split(separator: "?").first.map(String.init) ?? path
        let isChannel = base.hasPrefix("/@") || base.hasPrefix("/channel/") || base.hasPrefix("/c/") || base.hasPrefix("/user/")
        async let rootReq = fetchRoot(path: base, cookie: cookie)
        async let videosReq: Any? = isChannel ? (try? await fetchRoot(path: base + "/videos", cookie: cookie)) : nil
        let root = try await rootReq
        let vroot = await videosReq
        return await Task.detached(priority: .userInitiated) {
            let info = root.flatMap(parseChannel)
            var videos = vroot.map(parse) ?? []
            if videos.count < 4, let root { videos = parse(root) }
            var load = ChannelLoad(info: info, videos: videos)
            if let root {
                let t = parseChannelTabs(root)
                load.tabs = t.tabs; load.browseId = t.browseId; load.searchParams = t.search
                if let sel = t.selected { load.home = parseChannelTabPage(sel, shorts: false) }
            }
            if let vroot, let sel = parseChannelTabs(vroot).selected { load.videosPage = parseChannelTabPage(sel, shorts: false) }
            return load
        }.value
    }

    /// Versão do cliente web do YouTube (lida das páginas; usada nos pedidos à API interna)
    static var clientVersion: String {
        get { shared.withLock { $0.version } }
        set { shared.withLock { $0.version = newValue } }
    }

    /// Lido e escrito por vários pedidos ao mesmo tempo: sem o cadeado, uma leitura a meio da escrita podia fechar a app
    static let shared = OSAllocatedUnfairLock(initialState: Shared())
    struct Shared: Sendable {
        var version = "2.20261125.00.00"
        var cookieSink: (@Sendable ([HTTPCookie]) -> Void)?
    }

    /// Categoria do Início ("Música", "Podcasts"…) com o token que a carrega
    struct Chip: Sendable, Hashable { let title: String; let token: String? }

    /// Início: vídeos + categorias, numa só leitura
    static func fetchHome(cookie: String) async throws -> (videos: [Video], chips: [Chip], next: String?, loggedOut: Bool) {
        let root = try await fetchRoot(path: "/", cookie: cookie)
        return await Task.detached(priority: .userInitiated) {
            guard let root else { return ([], [], nil, false) }
            // o YouTube diz se aceitou a sessão (os cookies podem existir e já não valer)
            let loggedOut = (J.first("mainAppWebResponseContext", in: root) as? [String: Any])?["loggedOut"] as? Bool ?? false
            let chips: [Chip] = J.all("chipCloudChipRenderer", in: root).compactMap { c in
                guard let d = c as? [String: Any] else { return nil }
                let title = J.runs(d["text"])
                return title.isEmpty ? nil : Chip(title: title, token: J.first("token", in: d["navigationEndpoint"] ?? [:]) as? String)
            }
            return (parse(root), chips, continuation(in: root), loggedOut)
        }.value
    }

    /// Token da página seguinte de uma lista (o "carregar mais" do fundo; não os das categorias)
    nonisolated static func continuation(in root: Any) -> String? {
        J.all("continuationItemRenderer", in: root).compactMap { c in
            J.first("token", in: (c as? [String: Any])?["continuationEndpoint"] ?? c) as? String
        }.last
    }

    /// Uma página de uma lista (pesquisa, Subscrições, Histórico, playlists): vídeos, Shorts e o token da seguinte
    struct ListPage: Sendable {
        var videos: [Video] = []
        var shorts: [Video] = []
        var next: String?
        var playlist: PlaylistInfo?

        init(_ root: Any?, kind: ListKind = .plain) {
            guard let root else { return }
            videos = parse(root); shorts = parseShorts(root).videos
            next = kind == .playlist ? playlistContinuation(in: root) : continuation(in: root)
            if kind == .playlist { playlist = playlistInfo(in: root) }
            if kind == .history { addHistoryDetails(&videos, from: root) }
        }
    }

    static func fetchList(path: String, cookie: String) async throws -> ListPage {
        let root = try await fetchRoot(path: path, cookie: cookie)
        return await Task.detached(priority: .userInitiated) { ListPage(root, kind: ListKind(path: path)) }.value
    }

    /// A página seguinte; nil se o pedido falhar
    @MainActor
    static func listMore(token: String, search: Bool, kind: ListKind = .plain, store: WKWebsiteDataStore) async -> ListPage? {
        guard let data = try? await signedPOST(search ? "search" : "browse", body: ["continuation": token], store: store) else { return nil }
        return await Task.detached(priority: .userInitiated) { ListPage(try? JSONSerialization.jsonObject(with: data), kind: kind) }.value
    }

    /// Mais uma página do Início (e o token da seguinte), assinada com a sessão
    @MainActor
    static func homePage(token: String, store: WKWebsiteDataStore) async -> (videos: [Video], next: String?) {
        guard let data = try? await signedPOST("browse", body: ["continuation": token], store: store) else { return ([], nil) }
        return await Task.detached(priority: .userInitiated) { () -> ([Video], String?) in
            guard let root = try? JSONSerialization.jsonObject(with: data) else { return ([], nil) }
            return (parse(root), continuation(in: root))
        }.value
    }

    /// Página de uma categoria do Início: pedido à API interna, assinado com a sessão (para vir personalizado).
    @MainActor
    static func browse(token: String, store: WKWebsiteDataStore) async throws -> [Video] {
        let data = try await signedPOST("browse", body: ["continuation": token], store: store)
        return await Task.detached(priority: .userInitiated) {
            (try? JSONSerialization.jsonObject(with: data)).map(parse) ?? []
        }.value
    }
}
