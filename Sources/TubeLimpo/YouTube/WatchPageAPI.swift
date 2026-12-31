import Foundation
import SwiftUI

/// Um comentário (ou resposta) do YouTube.
struct Comment: Identifiable, Hashable, Sendable {
    let id: String
    let author: String
    let avatar: URL?
    let text: String
    let time: String
    let likes: String
    let replyCount: Int
    let replyToken: String?
    let verified: Bool
    let creator: Bool
}

/// Detalhes do vídeo lidos da mesma página que os comentários (sem pedidos extra).
struct WatchInfo: Sendable {
    struct Run: Sendable { let start: Int; let length: Int; let url: URL }
    struct Chapter: Sendable, Hashable { let title: String; let start: Double }
    var views = ""          // "865 000 visualizações"
    var date = ""           // "28/11/2026"
    var relative = ""       // "há 20 h"
    var description = ""
    var runs: [Run] = []    // links dentro da descrição (sites, tempos, canais)
    var chapters: [Chapter] = []
    var videoId = ""
    var title = ""                 // título real (num Mix, o cartão traz o título do Mix)
    var ownerName = ""             // dono do vídeo, com link para o canal
    var ownerPath: String?
    var ownerAvatar: URL?
    var ownerSubs = ""
    /// Colaborações: cada artista com o seu canal (o YouTube mostra-os numa janela "Canais")
    var collaborators: [Collaborator] = []
    var related: [Video] = []      // vídeos que o YouTube relaciona com este
    var playlistTitle = ""         // Mix / playlist (quando aberto com list=)
    var playlist: [Video] = []
    /// Miniaturas para a barra de tempo
    var storyboard: Storyboard?
    /// O YouTube não deixa ver este vídeo (só para apoiantes, privado, bloqueado no país…): o motivo
    var unplayableReason: String?
    /// Estreia ou direto marcado: a hora a que começa (só enquanto não começou)
    var startsAt: Date?
    /// Direto que já acabou e tem o chat gravado: o código para o abrir
    var chatReplay: String?

    /// "865 000 visualizações · há 20 h"
    var stats: String { [views, relative.isEmpty ? date : relative].filter { !$0.isEmpty }.joined(separator: " · ") }

    /// A primeira linha com texto (a descrição fechada só mostra isto)
    var descriptionStart: String {
        description.split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }.map { String($0.prefix(200)) } ?? ""
    }

    /// Descrição com links: sites abrem no navegador; tempos saltam no vídeo; canais abrem a página nativa.
    var attributedDescription: AttributedString {
        let ns = NSMutableAttributedString(string: description)
        let len = (description as NSString).length
        for r in runs where r.start >= 0 && r.start + r.length <= len {
            ns.addAttribute(.link, value: r.url, range: NSRange(location: r.start, length: r.length))
        }
        return (try? AttributedString(ns, including: \.foundation)) ?? AttributedString(description)
    }
}

/// Lê comentários pela API interna do YouTube (a mesma que o site usa), sem abrir a página.
/// Pedidos anónimos: não precisam da sessão e não a expõem.
enum CommentsAPI {
    struct Panel: Sendable {
        var count: String
        var sorts: [(title: String, token: String)]
        var clientVersion: String
    }

    static func panel(videoId: String) async throws -> Panel? { try await watchPage(videoId: videoId).panel }

    /// Página do vídeo: painel de comentários + detalhes (descrição, capítulos, visualizações, data).
    static func watchPage(videoId: String, playlistId: String? = nil) async throws -> (panel: Panel?, info: WatchInfo) {
        var req = URLRequest(url: URL(string: "https://www.youtube.com/watch?v=\(videoId)" + (playlistId.map { "&list=\($0)" } ?? ""))!)
        req.setValue(HomeFeed.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(HomeFeed.youtubeLanguage.accept, forHTTPHeaderField: "Accept-Language")
        req.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie") // aviso de cookies já respondido (só o essencial)
        req.httpShouldHandleCookies = false
        let (data, _) = try await URLSession.shared.data(for: req)
        return await Task.detached(priority: .userInitiated) {
            parseWatchPage(String(decoding: data, as: UTF8.self), videoId: videoId)
        }.value
    }

    /// Página sem comentários, sem dono e sem motivo: não chegou inteira (não quer dizer "comentários desativados")
    static func isIncomplete(_ p: Panel?, _ i: WatchInfo) -> Bool { p == nil && i.ownerName.isEmpty && i.unplayableReason == nil }

    /// Do HTML da página do vídeo para o painel de comentários e os detalhes (separado para os testes).
    static func parseWatchPage(_ html: String, videoId: String) -> (panel: Panel?, info: WatchInfo) {
        guard let root = HomeFeed.extractInitialData(html) else { return (nil, WatchInfo()) }
        var info = parseInfo(root, videoId: videoId)
        info.storyboard = Storyboard.from(html: html)
        info.unplayableReason = unplayableReason(html)
        info.startsAt = startsAt(html)
        let version = html.range(of: #""INNERTUBE_CONTEXT_CLIENT_VERSION":"([^"]+)""#, options: .regularExpression)
            .map { String(html[$0]).components(separatedBy: "\"")[3] } ?? "2.20261125.00.00"
        // painel "Comentários": contagem e opções de ordenação (cada uma com o seu token)
        guard let panels = (root as? [String: Any])?["engagementPanels"] as? [[String: Any]] else { return (nil, info) }
        for p in panels {
            guard let e = p["engagementPanelSectionListRenderer"] as? [String: Any],
                  (e["panelIdentifier"] as? String) == "engagement-panel-comments-section" else { continue }
            let hdr = J.first("engagementPanelTitleHeaderRenderer", in: e) as? [String: Any]
            let count = J.runs(hdr?["contextualInfo"])
            var sorts: [(String, String)] = []
            if let items = J.first("subMenuItems", in: hdr ?? [:]) as? [[String: Any]] {
                for it in items {
                    if let t = it["title"] as? String, let tok = J.first("token", in: it) as? String { sorts.append((t, tok)) }
                }
            }
            if sorts.isEmpty, let tok = J.first("token", in: e) as? String { sorts = [(L("Principais"), tok)] }
            return (Panel(count: count, sorts: sorts, clientVersion: version), info)
        }
        return (nil, info) // sem painel: comentários desativados
    }

    /// Estado do leitor na página ("playabilityStatus"): nil quando o vídeo se pode ver
    static func unplayableReason(_ html: String) -> String? {
        guard let r = html.range(of: #""playabilityStatus":\{"status":"([A-Z_]+)""#, options: .regularExpression) else { return nil }
        let status = String(html[r]).components(separatedBy: "\"").dropLast().last ?? "OK"
        guard status != "OK" else { return nil }
        // o motivo vem logo a seguir, como texto JSON (com \u00e7 e afins)
        let tail = html[r.upperBound...].prefix(600)
        if let m = tail.range(of: #""reason":"((?:[^"\\]|\\.)*)""#, options: .regularExpression) {
            let quoted = String(tail[m].dropFirst(#""reason":"#.count))
            if let s = try? JSONSerialization.jsonObject(with: Data(quoted.utf8), options: .fragmentsAllowed) as? String, !s.isEmpty {
                return s
            }
        }
        return L("O YouTube não deixa ver este vídeo aqui.")
    }

    /// "liveBroadcastDetails": {"isLiveNow":false,"startTimestamp":"2027-01-07T01:00:00+00:00"}, só em vídeos por começar
    static func startsAt(_ html: String) -> Date? {
        guard html.contains(#""isUpcoming":true"#),
              let m = html.firstMatch(of: #/"liveBroadcastDetails":\{[^}]*"startTimestamp":"([^"]+)"/#) else { return nil }
        return ISO8601DateFormatter().date(from: String(m.1))
    }

    static func parseInfo(_ root: Any, videoId: String) -> WatchInfo {
        var w = WatchInfo()
        w.videoId = videoId
        if let bar = J.first("conversationBar", in: root), let chat = J.first("liveChatRenderer", in: bar) as? [String: Any],
           chat["isReplay"] as? Bool == true {
            w.chatReplay = J.first("continuation", in: chat["continuations"] ?? [:]) as? String
        }
        // dono do vídeo (nome, avatar, subscritores, link)
        if let o = J.first("videoOwnerRenderer", in: root) as? [String: Any] {
            w.ownerName = J.runs(o["title"])
            w.ownerSubs = J.runs(o["subscriberCountText"])
            if let be = J.first("browseEndpoint", in: o["navigationEndpoint"] ?? o["title"] ?? [:]) as? [String: Any] {
                w.ownerPath = (be["canonicalBaseUrl"] as? String) ?? (be["browseId"] as? String).map { "/channel/" + $0 }
            }
            let thumbs = J.first("thumbnails", in: o["thumbnail"] ?? [:]) as? [[String: Any]] ?? []
            var a = thumbs.last?["url"] as? String
            if a?.hasPrefix("//") == true { a = "https:" + a! }
            // colaborações: não há "thumbnail", só uma pilha de fotos (uma por artista)
            w.ownerAvatar = a.flatMap(URL.init(string:)) ?? J.photoURLs(in: o["avatarStack"] ?? [:]).first
            for case let item as [String: Any] in J.all("listItemViewModel", in: o) {
                let name = ((item["title"] as? [String: Any])?["content"] as? String) ?? J.runs(item["title"])
                guard !name.isEmpty, let be = J.first("browseEndpoint", in: item) as? [String: Any],
                      let path = (be["canonicalBaseUrl"] as? String) ?? (be["browseId"] as? String).map({ "/channel/" + $0 })
                else { continue }
                // "@nome • 949 subscritores", sem os carateres invisíveis de direção do texto
                let sub = ((item["subtitle"] as? [String: Any])?["content"] as? String ?? "")
                    .unicodeScalars.filter { !(0x200E...0x200F).contains($0.value) && !(0x2066...0x2069).contains($0.value) }
                if !w.collaborators.contains(where: { $0.path == path }) {
                    w.collaborators.append(Collaborator(name: name, path: path,
                                                        avatar: J.photoURLs(in: item["leadingAccessory"] ?? [:]).first,
                                                        subtitle: String(String.UnicodeScalarView(sub)).replacingOccurrences(of: "•", with: "·")))
                }
            }
        }
        // relacionados (coluna "A seguir" do YouTube): só vídeos, sem o atual
        if let sec = J.first("secondaryResults", in: root) {
            w.related = HomeFeed.parse(sec).filter { $0.playlistId == nil && $0.id != videoId }
        }
        // Mix / playlist aberto com list=: as músicas por ordem
        if let two = J.first("twoColumnWatchNextResults", in: root) as? [String: Any],
           let plOuter = two["playlist"] as? [String: Any],
           let pl = plOuter["playlist"] as? [String: Any] {
            w.playlistTitle = (pl["title"] as? String) ?? J.runs(pl["title"])
            w.playlist = HomeFeed.parse(pl["contents"] ?? [])
        }
        if let pri = J.first("videoPrimaryInfoRenderer", in: root) as? [String: Any] {
            w.views = J.runs(J.first("viewCount", in: (J.first("videoViewCountRenderer", in: pri) ?? [:])))
            w.date = J.runs(pri["dateText"])
            w.title = J.runs(pri["title"])
            w.relative = J.runs(pri["relativeDateText"])
        }
        if let sec = J.first("videoSecondaryInfoRenderer", in: root) as? [String: Any],
           let ad = sec["attributedDescription"] as? [String: Any] {
            w.description = ad["content"] as? String ?? ""
            for r in ad["commandRuns"] as? [[String: Any]] ?? [] {
                guard let start = r["startIndex"] as? Int, let length = r["length"] as? Int,
                      let cmd = J.first("innertubeCommand", in: r["onTap"] ?? [:]) as? [String: Any] else { continue }
                var url: URL?
                if let we = cmd["watchEndpoint"] as? [String: Any] {
                    if (we["videoId"] as? String) == videoId, let t = we["startTimeSeconds"] as? Int {
                        url = URL(string: "lumen://seek/\(t)")                       // tempo neste vídeo
                    } else if let id = we["videoId"] as? String {
                        url = URL(string: "lumen://watch/\(id)")                     // outro vídeo
                    }
                } else if let be = cmd["browseEndpoint"] as? [String: Any] {
                    if let c = be["canonicalBaseUrl"] as? String { url = URL(string: "lumen://channel" + c) }
                    else if let id = be["browseId"] as? String, id.hasPrefix("UC") { url = URL(string: "lumen://channel/channel/" + id) }
                } else if let raw = (J.first("url", in: cmd["urlEndpoint"] ?? [:]) as? String)
                            ?? (J.first("url", in: cmd["commandMetadata"] ?? [:]) as? String) {
                    // links externos passam pelo redirecionador do YouTube: usa o destino real
                    if let c = URLComponents(string: raw), c.path == "/redirect",
                       let q = c.queryItems?.first(where: { $0.name == "q" })?.value { url = URL(string: q) }
                    else { url = URL(string: raw.hasPrefix("/") ? "https://www.youtube.com" + raw : raw) }
                    if let u = url, !TrustedSites.isWeb(u) { url = nil }   // escrito por quem publicou: só sites (nada de file:, smb:, outras apps)
                }
                if let url { w.runs.append(.init(start: start, length: length, url: url)) }
            }
        }
        // capítulos (só o primeiro conjunto: o YouTube repete-os noutros painéis)
        if let markers = J.first("chapters", in: J.first("decoratedPlayerBarRenderer", in: root) ?? [:]) as? [[String: Any]] {
            for m in markers {
                guard let c = m["chapterRenderer"] as? [String: Any] else { continue }
                let ms = (c["timeRangeStartMillis"] as? Double) ?? Double(c["timeRangeStartMillis"] as? Int ?? 0)
                w.chapters.append(.init(title: J.runs(c["title"]), start: ms / 1000))
            }
        }
        if w.chapters.isEmpty {
            var seen = Set<Double>()
            for case let c as [String: Any] in J.all("chapterRenderer", in: root) {
                let ms = (c["timeRangeStartMillis"] as? Double) ?? Double(c["timeRangeStartMillis"] as? Int ?? 0)
                if seen.insert(ms).inserted { w.chapters.append(.init(title: J.runs(c["title"]), start: ms / 1000)) }
            }
            w.chapters.sort { $0.start < $1.start }
        }
        return w
    }

    /// Uma página de comentários (ou de respostas) a partir de um token de continuação.
    static func page(token: String, clientVersion: String) async throws -> (comments: [Comment], next: String?) {
        var req = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/next?prettyPrint=false")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(HomeFeed.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie")
        req.httpShouldHandleCookies = false
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB", "clientVersion": clientVersion, "hl": HomeFeed.youtubeLanguage.hl, "gl": HomeFeed.youtubeLanguage.gl]],
            "continuation": token,
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        // um erro do YouTube não quer dizer "comentários desativados"
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return await Task.detached(priority: .userInitiated) { parse(data) }.value
    }

    private static func parse(_ data: Data) -> (comments: [Comment], next: String?) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ([], nil) }
        // dados de cada comentário (formato novo): frameworkUpdates → commentEntityPayload, por commentId
        var payloads: [String: [String: Any]] = [:]
        for p in J.all("commentEntityPayload", in: root["frameworkUpdates"] ?? [:]) {
            if let d = p as? [String: Any], let id = (d["properties"] as? [String: Any])?["commentId"] as? String { payloads[id] = d }
        }
        var out: [Comment] = []
        var next: String?
        let endpoints = root["onResponseReceivedEndpoints"] as? [[String: Any]] ?? []
        for ep in endpoints {
            for case let action as [String: Any] in ep.values {
                for item in action["continuationItems"] as? [[String: Any]] ?? [] {
                    if let cont = item["continuationItemRenderer"] {
                        next = J.first("token", in: cont) as? String
                        continue
                    }
                    let thread = item["commentThreadRenderer"] as? [String: Any]
                    let vm = (J.first("commentViewModel", in: thread ?? item) as? [String: Any]).flatMap {
                        ($0["commentViewModel"] as? [String: Any]) ?? $0
                    }
                    guard let id = vm?["commentId"] as? String, let p = payloads[id] else { continue }
                    let props = p["properties"] as? [String: Any] ?? [:]
                    let author = p["author"] as? [String: Any] ?? [:]
                    let toolbar = p["toolbar"] as? [String: Any] ?? [:]
                    let replies = Int((toolbar["replyCount"] as? String ?? "").filter(\.isNumber)) ?? 0
                    out.append(Comment(
                        id: id,
                        author: author["displayName"] as? String ?? "",
                        avatar: (author["avatarThumbnailUrl"] as? String).flatMap(URL.init(string:)),
                        text: (props["content"] as? [String: Any])?["content"] as? String ?? "",
                        time: props["publishedTime"] as? String ?? "",
                        likes: toolbar["likeCountNotliked"] as? String ?? "",
                        replyCount: replies,
                        replyToken: thread.flatMap { J.first("token", in: $0["replies"] ?? [:]) as? String },
                        verified: author["isVerified"] as? Bool ?? false,
                        creator: author["isCreator"] as? Bool ?? false
                    ))
                }
            }
        }
        return (out, next)
    }
}

/// Um artista de uma colaboração, com o seu canal e foto
struct Collaborator: Equatable {
    var name: String
    var path: String
    var avatar: URL?
    var subtitle = ""
}

/// Ajudantes para percorrer o JSON do YouTube.
enum J {
    /// Links de fotos de canal (yt3.ggpht.com / googleusercontent.com) dentro de um nó, por ordem
    static func photoURLs(in node: Any) -> [URL] {
        all("url", in: node).compactMap { $0 as? String }
            .filter { $0.contains("ggpht.com") || $0.contains("googleusercontent.com") }
            .compactMap { URL(string: $0.hasPrefix("//") ? "https:" + $0 : $0) }
    }
    static func first(_ key: String, in node: Any) -> Any? {
        if let d = node as? [String: Any] {
            if let v = d[key] { return v }
            for v in d.values { if let f = first(key, in: v) { return f } }
        } else if let a = node as? [Any] {
            for v in a { if let f = first(key, in: v) { return f } }
        }
        return nil
    }
    static func all(_ key: String, in node: Any) -> [Any] {
        var out: [Any] = []
        func go(_ n: Any) {
            if let d = n as? [String: Any] { if let v = d[key] { out.append(v) }; d.values.forEach(go) }
            else if let a = n as? [Any] { a.forEach(go) }
        }
        go(node)
        return out
    }
    static func runs(_ any: Any?) -> String {
        guard let d = any as? [String: Any] else { return "" }
        if let s = d["simpleText"] as? String { return s }
        return (d["runs"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined()
    }
}
