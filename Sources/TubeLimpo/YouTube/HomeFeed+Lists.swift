import Foundation

/// Playlists e Histórico: o que estas listas trazem a mais do que os vídeos.
extension HomeFeed {
    enum ListKind: Sendable {
        case plain, playlist, history

        init(path: String) {
            self = path.hasPrefix("/playlist") ? .playlist : path == "/feed/history" ? .history : .plain
        }
    }

    /// Token da página seguinte de uma playlist. Só conta o que está na mesma lista dos vídeos: o outro
    /// (ao fundo da página) traz vídeos recomendados, que não são da playlist.
    nonisolated static func playlistContinuation(in root: Any) -> String? {
        if let d = root as? [String: Any] {
            for v in d.values { if let t = playlistContinuation(in: v) { return t } }
        } else if let a = root as? [Any] {
            let items = a.compactMap { $0 as? [String: Any] }
            if items.contains(where: { $0["lockupViewModel"] != nil || $0["playlistVideoRenderer"] != nil }) {
                // formato antigo (as tuas) ou novo (as outras e "Vídeos de que gostaste")
                return items.lazy.compactMap { $0["continuationItemViewModel"] ?? $0["continuationItemRenderer"] }
                    .compactMap { J.first("token", in: $0) as? String }.last
            }
            for v in a { if let t = playlistContinuation(in: v) { return t } }
        }
        return nil
    }

    /// Cabeçalho da playlist, no formato novo (pageHeader) ou no antigo ("Ver mais tarde", "Vídeos de que gostaste")
    nonisolated static func playlistInfo(in root: Any) -> PlaylistInfo? {
        guard let header = (root as? [String: Any])?["header"] else { return nil }
        var info = PlaylistInfo()
        if let h = J.first("pageHeaderViewModel", in: header) as? [String: Any] {
            info.title = content(J.first("text", in: h["title"] ?? [:]))
            info.about = content((J.first("descriptionPreviewViewModel", in: h) as? [String: Any])?["description"])
            // só a imagem: ao lado há ícones, que também têm "sources"
            info.cover = ((J.first("contentPreviewImageViewModel", in: h["heroImage"] ?? [:]) as? [String: Any])?["image"] as? [String: Any])?["sources"].flatMap(biggest)
            for case let row as [String: Any] in J.first("metadataRows", in: h["metadata"] ?? [:]) as? [Any] ?? [] {
                for part in row["metadataParts"] as? [[String: Any]] ?? [] {
                    if let s = (part["avatarStack"] as? [String: Any])?["avatarStackViewModel"] as? [String: Any] {
                        info.owner = content(s["text"])
                        info.ownerPath = channelPath(in: s)
                        info.ownerAvatar = J.photoURLs(in: s["avatars"] ?? []).first
                    } else if let t = metadataPartText(part), t != "Playlist" { info.facts.append(t) }
                }
            }
        } else if let h = J.first("playlistHeaderRenderer", in: header) as? [String: Any] {
            info.title = J.runs(h["title"])
            info.owner = J.runs(h["ownerText"])
            info.ownerPath = channelPath(in: h["ownerText"])
            info.about = J.runs(h["descriptionText"])
            info.cover = J.first("thumbnails", in: h["playlistHeaderBanner"] ?? [:]).flatMap(biggest)
            switch h["privacy"] as? String {
            case "PRIVATE": info.facts.append(L("Privada"))
            case "UNLISTED": info.facts.append(L("Não listada"))
            default: break
            }
            info.facts += [J.runs(h["numVideosText"]), J.runs(h["viewCountText"])].filter { !$0.isEmpty }
        } else { return nil }
        info.facts.removeAll { $0.hasPrefix("0 ") }   // "0 visualizações" nas privadas
        return info.title.isEmpty ? nil : info
    }

    private nonisolated static func content(_ any: Any?) -> String { (any as? [String: Any])?["content"] as? String ?? "" }

    private nonisolated static func biggest(_ any: Any) -> URL? {
        let best = (any as? [[String: Any]])?.max { ($0["width"] as? Int ?? 0) < ($1["width"] as? Int ?? 0) }
        return (best?["url"] as? String).flatMap { URL(string: $0) }.flatMap { $0.scheme == "https" ? $0 : nil }
    }

    /// videoId → código "Remover do histórico"
    nonisolated static func historyRemoveTokens(in root: Any) -> [String: String] {
        var tokens: [String: String] = [:]
        for case let f as [String: Any] in J.all("feedbackEndpoint", in: root) {
            if let id = f["contentId"] as? String, let t = f["feedbackToken"] as? String,
               ((f["uiActions"] as? [String: Any])?["hideEnclosingContainer"] as? Bool) == true { tokens[id] = t }
        }
        return tokens
    }

    /// Junta a cada vídeo do Histórico o dia em que o viste (o título da secção do YouTube) e o código para o remover
    nonisolated static func addHistoryDetails(_ videos: inout [Video], from root: Any) {
        var days: [String: String] = [:]
        for case let s as [String: Any] in J.all("itemSectionRenderer", in: root) {
            guard let h = s["header"] as? [String: Any], let t = J.first("title", in: h) else { continue }
            let title = J.runs(t).trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { continue }
            let day = title.prefix(1).uppercased() + title.dropFirst()   // "quinta-feira"
            for c in s["contents"] as? [[String: Any]] ?? [] {
                let item = c.values.first as? [String: Any]
                // o mesmo vídeo em dois dias: conta o mais recente, que vem primeiro
                if let id = (item?["contentId"] ?? item?["videoId"]) as? String, days[id] == nil { days[id] = day }
            }
        }
        let tokens = historyRemoveTokens(in: root)
        for i in videos.indices { videos[i].day = days[videos[i].id]; videos[i].removeToken = tokens[videos[i].id] }
    }
}
