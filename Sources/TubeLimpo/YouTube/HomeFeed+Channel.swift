import Foundation
import WebKit

/// Um separador da página do canal (Início, Vídeos, Shorts, Em direto, Playlists, Podcasts…)
struct ChannelTab: Hashable, Sendable, Identifiable {
    let name: String     // "featured", "videos", "shorts", "streams", "playlists", "podcasts"…
    let title: String    // como o YouTube o escreve, já na língua certa
    let params: String
    var id: String { name }
    var isShorts: Bool { name == "shorts" }
    var isHome: Bool { name == "featured" }
}

/// Ordenação do separador Vídeos ("Mais recentes", "Populares", "Mais antigos")
struct ChannelSort: Hashable, Sendable {
    let title: String
    let token: String
    let selected: Bool
}

/// Uma fila do separador Início do canal
struct ChannelSection: Identifiable, Sendable {
    let id: Int
    let title: String
    let videos: [Video]
    let shorts: Bool
}

/// O conteúdo de um separador
struct ChannelTabPage: Sendable {
    var sections: [ChannelSection] = []
    var videos: [Video] = []
    var sorts: [ChannelSort] = []
    var next: String?
}

extension HomeFeed {
    /// Separadores que o Lumen mostra (as publicações, a loja e as subscrições pagas ficam no site)
    nonisolated static let channelTabsShown: Set<String> = ["featured", "videos", "shorts", "streams", "podcasts",
                                                            "playlists", "releases", "courses", "shows"]

    /// O nome do separador vem dentro de `params` (protobuf em base64: campo 2 = texto, ex.: "videos")
    nonisolated static func tabName(params: String) -> String? {
        var b64 = (params.removingPercentEncoding ?? params)
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        guard let d = Data(base64Encoded: b64), d.count > 2, d[d.startIndex] == 0x12 else { return nil }
        let len = Int(d[d.startIndex + 1])
        guard len > 0, d.count >= 2 + len else { return nil }
        return String(data: d.subdata(in: (d.startIndex + 2)..<(d.startIndex + 2 + len)), encoding: .utf8)
    }

    /// Separadores da página, o id do canal, o `params` da pesquisa no canal e o separador aberto
    nonisolated static func parseChannelTabs(_ root: Any) -> (tabs: [ChannelTab], browseId: String?, search: String?, selected: Any?) {
        var tabs: [ChannelTab] = [], browseId: String?, search: String?, selected: Any?
        for case let t as [String: Any] in J.all("tabRenderer", in: root) {
            let be = (t["endpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
            if browseId == nil, let id = be?["browseId"] as? String, id.hasPrefix("UC") { browseId = id }
            if t["selected"] as? Bool == true { selected = t["content"] }
            guard let params = be?["params"] as? String, let name = tabName(params: params),
                  channelTabsShown.contains(name), !tabs.contains(where: { $0.name == name }) else { continue }
            let title = t["title"] as? String ?? ""
            guard !title.isEmpty else { continue }
            tabs.append(ChannelTab(name: name, title: title, params: params))
        }
        for case let t as [String: Any] in J.all("expandableTabRenderer", in: root) {
            let be = (t["endpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
            if let p = be?["params"] as? String, tabName(params: p) == "search" { search = p }
        }
        return (tabs, browseId, search, selected)
    }

    /// Conteúdo de um separador: filas (Início), vídeos ou Shorts, ordenações e o token para carregar mais
    nonisolated static func parseChannelTabPage(_ node: Any, shorts: Bool) -> ChannelTabPage {
        var page = ChannelTabPage()
        // Início: as filas, pela ordem do canal
        var n = 0
        for case let s as [String: Any] in J.all("itemSectionRenderer", in: node) {
            for case let c as [String: Any] in (s["contents"] as? [Any] ?? []) {
                if let shelf = c["shelfRenderer"] as? [String: Any] {
                    let vids = parse(shelf["content"] ?? [:])
                    let title = J.runs(shelf["title"])
                    if !vids.isEmpty { page.sections.append(ChannelSection(id: n, title: title, videos: vids, shorts: false)); n += 1 }
                } else if let reel = c["reelShelfRenderer"] as? [String: Any] {
                    let vids = parseShorts(reel).videos
                    if !vids.isEmpty { page.sections.append(ChannelSection(id: n, title: J.runs(reel["title"]), videos: vids, shorts: true)); n += 1 }
                }
            }
        }
        if page.sections.isEmpty {
            page.videos = shorts ? parseShorts(node).videos : parse(node)
        }
        for case let chip as [String: Any] in J.all("chipViewModel", in: node) {
            guard let title = chip["text"] as? String,
                  let token = J.first("token", in: J.first("continuationCommand", in: chip["tapCommand"] ?? [:]) ?? [:]) as? String
            else { continue }
            page.sorts.append(ChannelSort(title: title, token: token, selected: chip["selected"] as? Bool ?? false))
        }
        page.next = continuation(in: node)
        return page
    }

    /// Um separador, pedido à API com a sessão (para vir no estado certo)
    @MainActor
    static func channelTab(browseId: String, tab: ChannelTab, store: WKWebsiteDataStore) async -> ChannelTabPage? {
        guard let data = try? await signedPOST("browse", body: ["browseId": browseId, "params": tab.params], store: store) else { return nil }
        return await Task.detached(priority: .userInitiated) {
            (try? JSONSerialization.jsonObject(with: data)).map { parseChannelTabPage($0, shorts: tab.isShorts) }
        }.value
    }

    /// Mais vídeos (fim da lista) ou outra ordenação: o mesmo pedido com o token
    @MainActor
    static func channelMore(token: String, shorts: Bool, store: WKWebsiteDataStore) async -> ChannelTabPage? {
        guard let data = try? await signedPOST("browse", body: ["continuation": token], store: store) else { return nil }
        return await Task.detached(priority: .userInitiated) {
            (try? JSONSerialization.jsonObject(with: data)).map { parseChannelTabPage($0, shorts: shorts) }
        }.value
    }

    /// Pesquisa só nos vídeos do canal (a lupa dos separadores)
    @MainActor
    static func channelSearch(browseId: String, params: String, query: String, store: WKWebsiteDataStore) async -> [Video]? {
        guard let data = try? await signedPOST("browse", body: ["browseId": browseId, "params": params, "query": query], store: store) else { return nil }
        return await Task.detached(priority: .userInitiated) {
            (try? JSONSerialization.jsonObject(with: data)).map(parse)
        }.value
    }
}
