import CryptoKit
import Foundation
import WebKit

/// Um vídeo (ou mix) tal como aparece no Início nativo.
struct Video: Identifiable, Hashable, Sendable {
    let id: String          // videoId
    let playlistId: String?
    let title: String
    let channel: String
    let meta: String        // "1,2 M visualizações · há 3 dias"
    let badge: String?      // "15:49", "Mix", "EM DIRETO"
    let thumbnail: URL?
    let avatar: URL?
    let progress: Double?   // 0...1 já visto
    var channelPath: String? = nil  // "/@canal" ou "/channel/UC…"
    /// "Sem interesse" e "Não recomendar canal" do YouTube (só nas recomendações; dizem-lhe para não sugerir)
    var notInterestedToken: String? = nil
    var dontRecommendChannelToken: String? = nil
    /// Posição na playlist (só em páginas de playlist; serve para mover/tirar vídeos)
    var setVideoId: String? = nil

    var watchURL: URL {
        var s = "https://www.youtube.com/watch?v=\(id)"
        if let playlistId { s += "&list=\(playlistId)" }
        return URL(string: s)!
    }

    static func fallbackThumb(_ id: String) -> URL { URL(string: "https://i.ytimg.com/vi/\(id)/hq720.jpg")! }

    /// Imagem grande para o destaque (maxres nem sempre existe; a vista recua para hq).
    var heroImage: URL { URL(string: "https://i.ytimg.com/vi/\(id)/maxresdefault.jpg")! }
    var heroFallback: URL { URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")! }
}

/// Cabeçalho de um canal (página nativa).
struct ChannelInfo: Sendable {
    var title: String
    var avatar: URL?
    var banner: URL?
    var subtitle: String   // "@canal · 1,2 M subscritores · 300 vídeos"
    var about: String
}

struct Shelf: Identifiable, Sendable {
    enum Kind: String, Sendable { case forYou, continueWatching, subscriptions, watchLater, history, liked }
    let kind: Kind
    var title: String
    var videos: [Video]
    var id: Kind { kind }

    var seeAllPath: String {
        switch kind {
        case .forYou: "/"
        case .continueWatching: "/feed/history"
        case .subscriptions: "/feed/subscriptions"
        case .watchLater: "/playlist?list=WL"
        case .history: "/feed/history"
        case .liked: "/playlist?list=LL"
        }
    }
}

/// Lê os feeds do YouTube sem abrir o site: um pedido HTTP com os cookies da sessão
/// e extrai o `ytInitialData` que vem no HTML. Muito mais leve do que renderizar a página.
enum HomeFeed {
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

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
    static func fetchChannel(path: String, cookie: String) async throws -> (ChannelInfo?, [Video]) {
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
            return (info, videos)
        }.value
    }

    /// Versão do cliente web do YouTube (lida das páginas; usada nos pedidos à API interna)
    nonisolated(unsafe) static var clientVersion = "2.20261125.00.00"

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

    /// Mais uma página do Início (e o token da seguinte), assinada com a sessão
    @MainActor
    static func homePage(token: String, store: WKWebsiteDataStore) async -> (videos: [Video], next: String?) {
        guard let data = try? await signedPOST("browse", body: ["continuation": token], store: store) else { return ([], nil) }
        return await Task.detached(priority: .userInitiated) { () -> ([Video], String?) in
            guard let root = try? JSONSerialization.jsonObject(with: data) else { return ([], nil) }
            return (parse(root), continuation(in: root))
        }.value
    }

    /// Para onde vão os cookies que o YouTube devolve nos pedidos com sessão (o Browser liga isto
    /// ao WKWebsiteDataStore). Sem isto, os cookies renovados perdiam-se e a sessão acabava por expirar.
    nonisolated(unsafe) static var cookieSink: (@Sendable ([HTTPCookie]) -> Void)?

    nonisolated static func absorbCookies(_ resp: URLResponse?) {
        guard let http = resp as? HTTPURLResponse, let url = http.url, let sink = cookieSink else { return }
        let headers = http.allHeaderFields.reduce(into: [String: String]()) { d, kv in
            if let k = kv.key as? String, let v = kv.value as? String { d[k] = v }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
        if !cookies.isEmpty { sink(cookies) }
    }

    /// Página de uma categoria do Início: pedido à API interna, assinado com a sessão (para vir personalizado).
    @MainActor
    static func browse(token: String, store: WKWebsiteDataStore) async throws -> [Video] {
        let data = try await signedPOST("browse", body: ["continuation": token], store: store)
        return await Task.detached(priority: .userInitiated) {
            (try? JSONSerialization.jsonObject(with: data)).map(parse) ?? []
        }.value
    }

    /// Pedido à API interna do YouTube (youtubei/v1/<endpoint>) com a sessão desta pessoa,
    /// assinado com SAPISIDHASH como o próprio site faz. Usado para categorias, gostos e subscrições.
    @MainActor
    static func signedPOST(_ endpoint: String, body: [String: Any], store: WKWebsiteDataStore) async throws -> Data {
        let cookies = await store.httpCookieStore.allCookies().filter { $0.domain.hasSuffix("youtube.com") }
        let cookieHeader = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        var req = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/\(endpoint)?prettyPrint=false")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "X-Origin")
        req.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
        req.setValue("1", forHTTPHeaderField: "X-Youtube-Client-Name")
        req.setValue(clientVersion, forHTTPHeaderField: "X-Youtube-Client-Version")
        if let sapisid = cookies.first(where: { $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" })?.value {
            let ts = Int(Date().timeIntervalSince1970)
            let hash = Insecure.SHA1.hash(data: Data("\(ts) \(sapisid) https://www.youtube.com".utf8))
                .map { String(format: "%02x", $0) }.joined()
            req.setValue("SAPISIDHASH \(ts)_\(hash) SAPISID1PHASH \(ts)_\(hash) SAPISID3PHASH \(ts)_\(hash)",
                         forHTTPHeaderField: "Authorization")
        }
        req.httpShouldHandleCookies = false
        var full = body
        full["context"] = ["client": ["clientName": "WEB", "clientVersion": clientVersion, "hl": youtubeLanguage.hl, "gl": youtubeLanguage.gl]]
        req.httpBody = try JSONSerialization.data(withJSONObject: full)
        let (data, resp) = try await URLSession.shared.data(for: req)
        absorbCookies(resp)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw URLError(.badServerResponse, userInfo: ["status": h.statusCode])
        }
        return data
    }

    static func fetchRoot(path: String, cookie: String) async throws -> Any? {
        var req = URLRequest(url: URL(string: "https://www.youtube.com" + path)!)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(youtubeLanguage.accept, forHTTPHeaderField: "Accept-Language")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        req.httpShouldHandleCookies = false
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if !cookie.isEmpty { absorbCookies(resp) }   // só com a sessão (os pedidos anónimos não mexem nela)
        return await Task.detached(priority: .userInitiated) {
            guard let html = String(data: data, encoding: .utf8) else { return nil }
            if let r = html.range(of: #""INNERTUBE_CONTEXT_CLIENT_VERSION":"([^"]+)""#, options: .regularExpression) {
                let v = String(html[r]).components(separatedBy: "\"")[3]
                if !v.isEmpty { clientVersion = v }
            }
            return extractInitialData(html)
        }.value
    }

    static func parseChannel(_ root: Any) -> ChannelInfo? {
        let meta = first(key: "channelMetadataRenderer", in: root) as? [String: Any]
        let header = first(key: "pageHeaderViewModel", in: root)
        let c4 = first(key: "c4TabbedHeaderRenderer", in: root) as? [String: Any]
        var title = (meta?["title"] as? String) ?? ""
        if title.isEmpty, let c4 { title = c4["title"] as? String ?? "" }
        if title.isEmpty, let h = header as? [String: Any] {
            title = ((first(key: "dynamicTextViewModel", in: h["title"] ?? [:]) as? [String: Any]).flatMap {
                ($0["text"] as? [String: Any])?["content"] as? String
            }) ?? ""
        }
        guard !title.isEmpty else { return nil }
        let avatar = bestImage(in: meta?["avatar"] ?? c4?["avatar"] ?? [:], smallest: false)
        var banner: URL?
        if let header, let b = first(key: "imageBannerViewModel", in: header) { banner = bestImage(in: b) }
        if banner == nil, let c4 { banner = bestImage(in: c4["banner"] ?? [:]) }
        var parts: [String] = []
        if let header, let cm = first(key: "contentMetadataViewModel", in: header) as? [String: Any],
           let rows = cm["metadataRows"] as? [[String: Any]] {
            for r in rows {
                parts += (r["metadataParts"] as? [[String: Any]] ?? []).compactMap {
                    ($0["text"] as? [String: Any])?["content"] as? String
                }
            }
        }
        if parts.isEmpty, let c4 { parts = [text(c4["subscriberCountText"])].filter { !$0.isEmpty } }
        return ChannelInfo(title: title, avatar: avatar, banner: banner,
                           subtitle: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                           about: (meta?["description"] as? String) ?? "")
    }

    /// Caminho do canal a partir de um browseEndpoint
    private static func channelPath(in node: Any?) -> String? {
        guard let node, let be = first(key: "browseEndpoint", in: node) as? [String: Any] else { return nil }
        if let c = be["canonicalBaseUrl"] as? String, c.hasPrefix("/") { return c }
        if let id = be["browseId"] as? String, id.hasPrefix("UC") { return "/channel/" + id }
        return nil
    }

    // MARK: - Extração

    static func extractInitialData(_ html: String) -> Any? {
        for marker in ["var ytInitialData = ", "window[\"ytInitialData\"] = ", "ytInitialData = "] {
            guard let start = html.range(of: marker) else { continue }
            let rest = html[start.upperBound...]
            guard let end = rest.range(of: ";</script>") else { continue }
            let jsonText = rest[..<end.lowerBound]
            if let d = jsonText.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: d) { return obj }
        }
        return nil
    }

    /// Percorre a árvore e recolhe vídeos de todos os formatos que o YouTube usa.
    /// Não entra em anúncios nem em Shorts.
    static func parse(_ root: Any) -> [Video] {
        var out: [Video] = []
        var seen = Set<String>()
        let skip: Set<String> = ["adSlotRenderer", "reelItemRenderer", "shortsLockupViewModel",
                                 "reelShelfRenderer", "promotedSparklesWebRenderer", "statementBannerRenderer",
                                 "frameworkUpdates", "topbar", "header"]

        func walk(_ node: Any) {
            if let arr = node as? [Any] { arr.forEach(walk); return }
            guard let dict = node as? [String: Any] else { return }
            for (key, value) in dict {
                if skip.contains(key) { continue }
                var v: Video?
                switch key {
                case "lockupViewModel": v = fromLockup(value)
                case "videoRenderer", "gridVideoRenderer", "compactVideoRenderer", "playlistVideoRenderer",
                     "playlistPanelVideoRenderer":   // músicas de um Mix / playlist na página do vídeo
                    v = fromRenderer(value)
                default: walk(value); continue
                }
                if let v, !seen.contains(v.id) { seen.insert(v.id); out.append(v) }
            }
        }
        walk(root)
        return out
    }

    // MARK: - Formatos

    private static func fromLockup(_ any: Any) -> Video? {
        guard let l = any as? [String: Any] else { return nil }
        if first(key: "feedAdMetadataViewModel", in: l["metadata"] ?? [:]) != nil { return nil }   // anúncio
        let type = l["contentType"] as? String ?? ""
        guard type.contains("VIDEO") || type.contains("PLAYLIST") else { return nil }
        guard let watch = first(key: "watchEndpoint", in: l) as? [String: Any],
              let videoId = watch["videoId"] as? String else { return nil }
        let meta = (l["metadata"] as? [String: Any])?["lockupMetadataViewModel"] as? [String: Any]
        let title = ((meta?["title"] as? [String: Any])?["content"] as? String) ?? ""
        guard !title.isEmpty else { return nil }

        var parts: [String] = []
        if let cm = first(key: "contentMetadataViewModel", in: meta ?? [:]) as? [String: Any],
           let mrows = cm["metadataRows"] as? [[String: Any]] {
            for r in mrows {
                parts += (r["metadataParts"] as? [[String: Any]] ?? []).compactMap {
                    ($0["text"] as? [String: Any])?["content"] as? String
                }.filter { !$0.isEmpty }
            }
        }
        let badges = all(key: "thumbnailBadgeViewModel", in: l["contentImage"] ?? [:])
            .compactMap { ($0 as? [String: Any])?["text"] as? String }
        let progress = (first(key: "thumbnailOverlayProgressBarViewModel", in: l["contentImage"] ?? [:]) as? [String: Any])?["startPercent"] as? Double

        // opções do menu ⋮ do YouTube: ícone HIDE = "Sem interesse", REMOVE = "Não recomendar canal"
        var hideToken: String?, removeToken: String?
        for case let it as [String: Any] in all(key: "listItemViewModel", in: l["metadata"] ?? [:]) {
            guard let token = (first(key: "feedbackEndpoint", in: it) as? [String: Any])?["feedbackToken"] as? String else { continue }
            let icons = all(key: "imageName", in: it["leadingImage"] ?? [:]).compactMap { $0 as? String }
            if icons.contains("HIDE") { hideToken = token } else if icons.contains("REMOVE") { removeToken = token }
        }

        var video = Video(
            id: videoId,
            playlistId: type.contains("PLAYLIST") ? (watch["playlistId"] as? String) : nil,
            title: title,
            channel: lockupChannel(parts),
            meta: lockupStats(parts),
            badge: badges.first.map(normalizeBadge),
            thumbnail: bestImage(in: l["contentImage"] ?? [:]) ?? Video.fallbackThumb(videoId),
            avatar: bestImage(in: (meta?["image"]) ?? [:], smallest: true),
            progress: progress.map { $0 / 100 },
            channelPath: channelPath(in: meta?["image"]) ?? channelPath(in: meta?["metadata"])
        )
        video.notInterestedToken = hideToken
        video.dontRecommendChannelToken = removeToken
        return video
    }

    private static func fromRenderer(_ any: Any) -> Video? {
        guard let r = any as? [String: Any], let videoId = r["videoId"] as? String else { return nil }
        let title = text(r["title"])
        guard !title.isEmpty else { return nil }
        let channel = text(r["ownerText"] ?? r["shortBylineText"] ?? r["longBylineText"])
        let meta = [text(r["shortViewCountText"] ?? r["viewCountText"]), text(r["publishedTimeText"])]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        var badge = text(r["lengthText"])
        if badge.isEmpty, all(key: "thumbnailOverlayTimeStatusRenderer", in: r).contains(where: {
            (($0 as? [String: Any])?["style"] as? String) == "LIVE"
        }) { badge = "EM DIRETO" }
        let pct = (first(key: "thumbnailOverlayResumePlaybackRenderer", in: r) as? [String: Any])?["percentDurationWatched"] as? Double
        let thumbs = ((r["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]) ?? []
        let avatar = (first(key: "channelThumbnailWithLinkRenderer", in: r)).flatMap { bestImage(in: $0, smallest: true) }
        var v = Video(
            id: videoId, playlistId: nil, title: title, channel: channel, meta: meta,
            badge: badge.isEmpty ? nil : badge,
            thumbnail: largest(thumbs) ?? Video.fallbackThumb(videoId), avatar: avatar,
            progress: pct.map { $0 / 100 },
            channelPath: channelPath(in: r["ownerText"] ?? r["shortBylineText"] ?? r["longBylineText"])
        )
        v.setVideoId = r["setVideoId"] as? String
        return v
    }

    // MARK: - Partes dos metadados (cada uma reconhecida pelo aspeto, não pela posição:
    //         nos resultados de pesquisa o YouTube não põe o canal em primeiro)

    /// A etiqueta de direto vem na língua pedida ("EM DIRETO", "LIVE", "AO VIVO"): fica sempre "EM DIRETO"
    /// (é assim que a app a reconhece; no ecrã aparece traduzida com L("EM DIRETO"))
    static func normalizeBadge(_ b: String) -> String {
        ["LIVE", "AO VIVO", "EN DIRECTO", "EN VIVO", "DIRECT"].contains(b.uppercased()) ? "EM DIRETO" : b
    }

    /// Língua e país pedidos ao YouTube: os da app (português de Portugal, ou inglês noutras línguas)
    static var youtubeLanguage: (hl: String, gl: String, accept: String) {
        if (Bundle.main.preferredLocalizations.first ?? "pt").hasPrefix("pt") { return ("pt-PT", "PT", "pt-PT,pt;q=0.9,en;q=0.6") }
        let region = Locale.current.region?.identifier ?? "US"
        return ("en", region, "en-\(region),en;q=0.9")
    }

    /// "873 mil", "1,3 M", "2 mM visualizações", "há 3 dias", "Transmitido há 2 h", "1,2 mil a ver"
    private static func isStat(_ s: String) -> Bool {
        // (português e inglês: "1.2M views", "3 days ago", "Streamed 2 hours ago", "1.2K watching")
        s.range(of: #"^\d[\d.,\s]*(mil|M|mM|K|B)?(\s|$)|visualiza|views?$|^há |ago$|^Transmitid|^Streamed|a ver$|watching$|^\d{1,2}/\d{1,2}/\d{2,4}$"#,
                options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func lockupChannel(_ parts: [String]) -> String {
        parts.first { !isStat($0) && !$0.hasPrefix("e mais") && $0.count <= 60 } ?? ""
    }

    /// Visualizações · data (sem excertos da descrição, que vêm nos resultados de pesquisa)
    private static func lockupStats(_ parts: [String]) -> String {
        parts.filter(isStat).prefix(2).joined(separator: " · ")
    }

    // MARK: - Ajudantes

    private static func text(_ any: Any?) -> String {
        guard let d = any as? [String: Any] else { return "" }
        if let s = d["simpleText"] as? String { return s }
        if let s = d["content"] as? String { return s }
        if let runs = d["runs"] as? [[String: Any]] { return runs.compactMap { $0["text"] as? String }.joined() }
        return ""
    }

    private static func first(key: String, in node: Any) -> Any? {
        if let d = node as? [String: Any] {
            if let v = d[key] { return v }
            for v in d.values { if let f = first(key: key, in: v) { return f } }
        } else if let a = node as? [Any] {
            for v in a { if let f = first(key: key, in: v) { return f } }
        }
        return nil
    }

    private static func all(key: String, in node: Any) -> [Any] {
        var out: [Any] = []
        func go(_ n: Any) {
            if let d = n as? [String: Any] {
                if let v = d[key] { out.append(v) }
                d.values.forEach(go)
            } else if let a = n as? [Any] { a.forEach(go) }
        }
        go(node)
        return out
    }

    private static func bestImage(in node: Any, smallest: Bool = false) -> URL? {
        guard let sources = first(key: "sources", in: node) as? [[String: Any]] ?? first(key: "thumbnails", in: node) as? [[String: Any]]
        else { return nil }
        return smallest ? smallestImage(sources) : largest(sources)
    }

    private static func largest(_ list: [[String: Any]]) -> URL? {
        let best = list.max { ($0["width"] as? Int ?? 0) < ($1["width"] as? Int ?? 0) }
        return url(best?["url"] as? String)
    }

    private static func smallestImage(_ list: [[String: Any]]) -> URL? {
        // avatar: o mais próximo de 88px
        let best = list.min { abs(($0["width"] as? Int ?? 0) - 88) < abs(($1["width"] as? Int ?? 0) - 88) }
        return url(best?["url"] as? String)
    }

    private static func url(_ s: String?) -> URL? {
        guard var s else { return nil }
        if s.hasPrefix("//") { s = "https:" + s }
        return URL(string: s)
    }
}
