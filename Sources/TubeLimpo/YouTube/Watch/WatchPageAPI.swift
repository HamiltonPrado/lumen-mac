import Foundation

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
        let html = try await watchHTML(videoId: videoId, playlistId: playlistId)
        return await Task.detached(priority: .userInitiated) { parseWatchPage(html, videoId: videoId) }.value
    }

    static func watchHTML(videoId: String, playlistId: String? = nil) async throws -> String {
        var req = URLRequest(url: URL(string: "https://www.youtube.com/watch?v=\(videoId)" + (playlistId.map { "&list=\($0)" } ?? ""))!)
        req.setValue(HomeFeed.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(HomeFeed.youtubeLanguage.accept, forHTTPHeaderField: "Accept-Language")
        req.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie") // aviso de cookies já respondido (só o essencial)
        req.httpShouldHandleCookies = false
        let (data, _) = try await URLSession.shared.data(for: req)
        return String(decoding: data, as: UTF8.self)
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
        let req = HomeFeed.anonymousPOST("next", body: ["continuation": token], clientVersion: clientVersion)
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
