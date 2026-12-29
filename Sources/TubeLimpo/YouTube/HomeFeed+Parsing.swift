import Foundation

/// Extração: do HTML/JSON do YouTube para `Video` e `ChannelInfo`.
/// O YouTube muda os formatos com frequência; cada formato tem a sua função.
extension HomeFeed {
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
                parts += (r["metadataParts"] as? [[String: Any]] ?? []).compactMap(metadataPartText)
            }
        }
        if parts.isEmpty, let c4 { parts = [text(c4["subscriberCountText"])].filter { !$0.isEmpty } }
        var info = ChannelInfo(title: title, avatar: avatar, banner: banner,
                               subtitle: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                               about: (meta?["description"] as? String) ?? "")
        readSubscription(root, into: &info)
        return info
    }

    /// Estado da subscrição do canal (a página vem com os cookies da sessão).
    /// Só conta o que for deste canal: a página também traz botões de canais em destaque.
    private static func readSubscription(_ root: Any, into info: inout ChannelInfo) {
        let button = first(key: "subscribeButtonRenderer", in: root) as? [String: Any]
        let meta = first(key: "channelMetadataRenderer", in: root) as? [String: Any]
        guard let id = (meta?["externalId"] as? String) ?? (button?["channelId"] as? String) else { return }
        info.channelId = id
        if let button, (button["channelId"] as? String) == id { info.subscribed = button["subscribed"] as? Bool }
        // o estado mais recente: há uma subscriptionStateEntity por canal da página (os em destaque também);
        // a chave é base64 de um protobuf que leva o id do canal lá dentro
        let states = all(key: "subscriptionStateEntity", in: root).compactMap { $0 as? [String: Any] }
        let mine = states.first { e in
            guard let k = e["key"] as? String else { return false }
            let b64 = k.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            let padded = b64 + String(repeating: "=", count: (4 - b64.count % 4) % 4)
            guard let d = Data(base64Encoded: padded) else { return false }
            return String(decoding: d, as: UTF8.self).contains(id)
        }
        if let on = mine?["subscribed"] as? Bool { info.subscribed = on }
        func params(_ key: String) -> String? {
            all(key: key, in: root).compactMap { $0 as? [String: Any] }
                .first { (($0["channelIds"] as? [String]) ?? []).contains(id) }?["params"] as? String
        }
        info.subscribeParams = params("subscribeEndpoint")
        info.unsubscribeParams = params("unsubscribeEndpoint")
        // sem estado (sessão terminada) não há botão
        if info.subscribeParams == nil && info.unsubscribeParams == nil && info.subscribed == nil { info.channelId = nil }
    }

    /// Caminho do canal a partir de um browseEndpoint
    nonisolated static func channelPath(in node: Any?) -> String? {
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

        // fotos de canal que aparecem fora dos vídeos (ex.: o cartão oficial de um artista na pesquisa,
        // cuja fila de vídeos não traz foto nenhuma)
        var cardAvatars: [String: URL] = [:]
        func walk(_ node: Any) {
            if let arr = node as? [Any] { arr.forEach(walk); return }
            guard let dict = node as? [String: Any] else { return }
            for (key, value) in dict {
                if skip.contains(key) { continue }
                var v: Video?
                switch key {
                case "officialCardViewModel":
                    let header = (value as? [String: Any])?["header"] ?? [:]
                    let name = (first(key: "content", in: first(key: "title", in: header) ?? [:]) as? String) ?? ""
                    if !name.isEmpty, let a = first(key: "avatarViewModel", in: header).flatMap({ bestImage(in: $0) }) {
                        cardAvatars[name] = a
                    }
                    walk(value); continue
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
        // vídeos sem foto: a do mesmo canal noutro vídeo desta página, a do cartão, ou uma já vista antes
        var byChannel = cardAvatars
        for v in out { if let a = v.avatar, !v.channel.isEmpty, byChannel[v.channel] == nil { byChannel[v.channel] = a } }
        AvatarMemory.shared.remember(byChannel)
        for i in out.indices where out[i].avatar == nil && !out[i].channel.isEmpty && out[i].playlistId == nil {
            out[i].avatar = byChannel[out[i].channel] ?? AvatarMemory.shared.avatar(for: out[i].channel)
        }
        TestMode.log("PARSE videos=\(out.count) semFoto=\(out.filter { $0.avatar == nil && !$0.channel.isEmpty }.count)")
        return out
    }

    // MARK: - Formatos

    private static func fromLockup(_ any: Any) -> Video? {
        guard let l = any as? [String: Any] else { return nil }
        if first(key: "feedAdMetadataViewModel", in: l["metadata"] ?? [:]) != nil { return nil }   // anúncio
        // vídeo pago promovido ("Em destaque no YouTube" · "Experimentar por 0 €"): também é publicidade,
        // e quase sempre é só para apoiantes do canal (não toca)
        let styles = all(key: "badgeStyle", in: l["metadata"] ?? [:]).compactMap { $0 as? String }
        if styles.contains("BADGE_PROMOTED") || styles.contains("BADGE_COMMERCE") { return nil }
        let type = l["contentType"] as? String ?? ""
        // programas e podcasts (separadores do canal) abrem-se como playlists
        let isList = type.contains("PLAYLIST") || type.contains("SHOW") || type.contains("PODCAST") || type.contains("ALBUM")
        guard type.contains("VIDEO") || isList else { return nil }
        guard let watch = first(key: "watchEndpoint", in: l) as? [String: Any],
              let videoId = watch["videoId"] as? String else { return nil }
        let meta = (l["metadata"] as? [String: Any])?["lockupMetadataViewModel"] as? [String: Any]
        let title = ((meta?["title"] as? [String: Any])?["content"] as? String) ?? ""
        guard !title.isEmpty else { return nil }

        var parts: [String] = []
        if let cm = first(key: "contentMetadataViewModel", in: meta ?? [:]) as? [String: Any],
           let mrows = cm["metadataRows"] as? [[String: Any]] {
            for r in mrows {
                parts += (r["metadataParts"] as? [[String: Any]] ?? []).compactMap { part in
                    // o canal pode vir junto da foto: metadataParts[].avatarStack.avatarStackViewModel.text
                    if part["text"] != nil { return metadataPartText(part) }   // números com ícones: ver metadataPartText
                    let stack = (part["avatarStack"] as? [String: Any])?["avatarStackViewModel"] as? [String: Any]
                    return (stack?["text"] as? [String: Any])?["content"] as? String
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
            playlistId: isList ? ((watch["playlistId"] as? String) ?? (l["contentId"] as? String)) : nil,
            title: title,
            channel: { let c = lockupChannel(parts); return c.isEmpty ? channelFromAvatarLabel(meta?["image"]) : c }(),
            meta: lockupStats(parts),
            badge: badges.first.map(normalizeBadge) ?? (watchingNow(lockupStats(parts)) ? "EM DIRETO" : nil),
            thumbnail: bestImage(in: l["contentImage"] ?? [:]) ?? Video.fallbackThumb(videoId),
            avatar: first(key: "avatarViewModel", in: meta?["image"] ?? [:]).flatMap { bestImage(in: ($0 as? [String: Any])?["image"] ?? $0) }
                ?? bestImage(in: (meta?["image"]) ?? [:]),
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
        var meta = [text(r["shortViewCountText"] ?? r["viewCountText"]), text(r["publishedTimeText"])]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        if meta.isEmpty { meta = text(r["videoInfo"]).replacingOccurrences(of: " • ", with: " · ") }   // nas playlists vêm juntos
        var badge = text(r["lengthText"])
        if badge.isEmpty, all(key: "thumbnailOverlayTimeStatusRenderer", in: r).contains(where: {
            (($0 as? [String: Any])?["style"] as? String) == "LIVE"
        }) { badge = "EM DIRETO" }
        // pesquisa: os diretos às vezes só trazem "200 a ver" (e a etiqueta LIVE_NOW), sem a sobreposição
        if badge.isEmpty, watchingNow(meta) || all(key: "style", in: r["badges"] ?? []).contains(where: {
            ($0 as? String) == "BADGE_STYLE_TYPE_LIVE_NOW"
        }) { badge = "EM DIRETO" }
        if badge.isEmpty, r["upcomingEventData"] != nil { badge = L("Brevemente") }
        let pct = (first(key: "thumbnailOverlayResumePlaybackRenderer", in: r) as? [String: Any])?["percentDurationWatched"] as? Double
        let thumbs = ((r["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]) ?? []
        // foto do canal: o formato antigo (channelThumbnailWithLinkRenderer) ou o novo ("avatar" →
        // decoratedAvatarViewModel → avatarViewModel); com a sessão iniciada o YouTube às vezes só manda o novo
        let avatar = first(key: "channelThumbnailWithLinkRenderer", in: r).flatMap { bestImage(in: $0) }
            ?? r["avatar"].flatMap { bestImage(in: $0) }
            ?? first(key: "avatarViewModel", in: r).flatMap { bestImage(in: $0) }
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

    /// A etiqueta de direto vem na língua pedida ("EM DIRETO", "LIVE", "EN DIRECTO", "EN DIRECT"): fica sempre "EM DIRETO"
    /// (é assim que a app a reconhece; no ecrã aparece traduzida com L("EM DIRETO"))
    static func normalizeBadge(_ b: String) -> String {
        ["LIVE", "AO VIVO", "EN DIRECTO", "EN VIVO", "EN DIRECT", "DIRECT"].contains(b.uppercased()) ? "EM DIRETO" : b
    }

    /// "200 a ver", "1.2K watching", "1,2 K usuarios", "9,2 k spectateurs": só os diretos a decorrer dizem isto
    static func watchingNow(_ meta: String) -> Bool {
        meta.range(of: #"(^|·\s*)\d[\d.,\s]*(mil|M|K|k)?\s*(a ver|watching|usuarios|spectateurs)(\s*·|$)"#, options: .regularExpression) != nil
    }

    /// "873 mil", "1,3 M", "2 mM visualizações", "há 3 dias", "Transmitido há 2 h", "1,2 mil a ver"
    static func isStat(_ s: String) -> Bool {
        // inglês: "1.2M views", "3 days ago", "Streamed 2 hours ago", "1.2K watching"
        // espanhol: "1,8 M", "hace 2 sem.", "Emitido hace 2 h", "1,2 K usuarios"
        // francês: "1,1 Md", "il y a 10 m.", "Diffusé il y a 2 j", "161 spectateurs"
        // (com o número à frente: "iReviews", "Santiago" e "Revues" são nomes de canais)
        s.range(of: #"^\d[\d.,\s]*(mil|M|mM|Md|K|B)?(\s|$)|^(\d.*|sem |sin )visualiza|^(\d.*|no )views?$|^\d.*vues$|^há |^hace |^il y a |^\d.* ago$|^Transmitid|^Streamed|^Emitid|^Diffusé|^\d.*(a ver|watching|usuarios|spectateurs)$|^\d{1,2}/\d{1,2}/\d{2,4}$"#,
                options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// "Agendado para 06/01/27, 17:00", "Estreia a …": nunca é o nome do canal, e a hora vem noutro fuso (não se mostra)
    static func isSchedule(_ s: String) -> Bool {
        s.range(of: #"^(Agendad|Estreia|Scheduled for|Premieres|Programad|Se estrena|Estreno|Planifié|Première).*\d"#, options: .regularExpression) != nil
    }

    /// "e mais 2", "and 2 more", "y 2 más", "et 2 autres": vários canais no mesmo vídeo
    private static func isMoreChannels(_ s: String) -> Bool {
        s.range(of: #"^(e mais|and \d+ more|y \d+ más|et \d+ autres?)"#, options: .regularExpression) != nil
    }

    /// Sem linha do canal (ex.: algumas prateleiras do Início e "Do teu histórico"): o nome vem na descrição
    /// de acessibilidade da foto, "Ir para o canal Ferrugem" / "Go to channel …"
    nonisolated static func channelFromAvatarLabel(_ node: Any?) -> String {
        let prefixes = ["Ir para o canal ", "Aceder ao canal ", "Ir al canal ", "Go to channel ", "Accéder à la chaîne ", "Aller sur la chaîne "]
        for case let label as String in all(key: "a11yLabel", in: node ?? [:]) + all(key: "accessibilityText", in: node ?? [:]) {
            if let p = prefixes.first(where: { label.hasPrefix($0) }) {
                let name = label.dropFirst(p.count).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty, name.count <= 60 { return name }
            }
        }
        return ""
    }

    private static func lockupChannel(_ parts: [String]) -> String {
        localizedMore(parts.first { !isStat($0) && !isSchedule($0) && !isMoreChannels($0) && $0.count <= 60 } ?? "")
    }

    /// Mixes: o YouTube manda "Ruck P and more" em inglês seja qual for a língua
    static func localizedMore(_ s: String) -> String {
        guard s.hasSuffix(" and more") else { return s }
        return L("%@ e mais", String(s.dropLast(9)))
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

    nonisolated private static func first(key: String, in node: Any) -> Any? {
        if let d = node as? [String: Any] {
            if let v = d[key] { return v }
            for v in d.values { if let f = first(key: key, in: v) { return f } }
        } else if let a = node as? [Any] {
            for v in a { if let f = first(key: key, in: v) { return f } }
        }
        return nil
    }

    nonisolated private static func all(key: String, in node: Any) -> [Any] {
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

    /// A primeira lista de imagens com endereço. Não basta a primeira lista "sources": ao lado da foto pode
    /// haver ícones sem endereço (ex.: a seta do menu de canais de um vídeo com vários canais), e a ordem
    /// das chaves num dicionário muda a cada arranque, por isso às vezes calhava o ícone e a foto ficava em branco.
    private static func bestImage(in node: Any, smallest: Bool = false) -> URL? {
        let lists = (all(key: "sources", in: node) + all(key: "thumbnails", in: node)).compactMap { $0 as? [[String: Any]] }
        guard let sources = lists.first(where: { $0.contains { ($0["url"] as? String)?.isEmpty == false } }) else { return nil }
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

    // MARK: - Shorts

    /// Shorts de uma página (Início, Subscrições, pesquisa, separador Shorts de um canal) e o
    /// `sequenceParams` do primeiro, que serve para pedir mais Shorts à sequência do YouTube.
    static func parseShorts(_ root: Any) -> (videos: [Video], sequence: String?) {
        var out: [Video] = [], seen = Set<String>(), sequence: String?
        for any in all(key: "shortsLockupViewModel", in: root) {
            guard let l = any as? [String: Any],
                  let ep = first(key: "reelWatchEndpoint", in: l["onTap"] ?? [:]) as? [String: Any],
                  let id = ep["videoId"] as? String, seen.insert(id).inserted else { continue }
            if sequence == nil { sequence = ep["sequenceParams"] as? String }
            let o = l["overlayMetadata"] as? [String: Any]
            let title = ((o?["primaryText"] as? [String: Any])?["content"] as? String) ?? ""
            var views = ((o?["secondaryText"] as? [String: Any])?["content"] as? String) ?? ""
            if views.isEmpty {   // formato de dezembro de 2026: "607 mil visualizações · há 3 meses"
                let parts = (o?["secondRow"] as? [String: Any])?["metadataParts"] as? [[String: Any]] ?? []
                views = shortViews(parts.compactMap(metadataPartText).joined(separator: " · "))
            }
            out.append(short(id: id, title: title, meta: views, endpoint: ep))
        }
        for any in all(key: "reelItemRenderer", in: root) {   // formato antigo
            guard let r = any as? [String: Any], let id = r["videoId"] as? String, seen.insert(id).inserted else { continue }
            out.append(short(id: id, title: text(r["headline"]), meta: text(r["viewCountText"]), endpoint: [:]))
        }
        return (out, sequence)
    }

    /// "607 mil visualizações · há 3 meses" → "607 mil · há 3 meses", como nos vídeos: no cartão estreito
    /// de um Short a data ficava cortada
    static func shortViews(_ s: String) -> String {
        guard s.first?.isNumber == true, s.contains(" · ") else { return s }
        return s.replacingOccurrences(of: #"\s+(de\s+)?(visualiza\p{L}+|views?|vues?)(?=\s+·)"#, with: "",
                                      options: [.regularExpression, .caseInsensitive])
    }

    /// Para os cartões: "1,9 milhões de visualizações · há 2 dias" → "1,9 M · há 2 dias" (a data ficava cortada)
    static func cardStats(_ s: String) -> String {
        let short = shortViews(s)
        guard short.contains(" · ") else { return short }
        // um número pequeno sozinho não se percebe ("12 · há 3 min"): leva a palavra, que aí cabe
        if let n = short.firstMatch(of: #/^(\d{1,3})(?= ·)/#)?.1 {
            return (n == "0" ? L("Sem visualizações") : n == "1" ? L("1 visualização") : L("%@ visualizações", String(n))) + short.dropFirst(n.count)
        }
        return short.replacingOccurrences(of: #"^(\d[\d.,]*)\s+(milh(ão|ões)|mill(ón|ones)|millions?)(?=\s+·)"#, with: "$1 M",
                                          options: [.regularExpression, .caseInsensitive])
    }

    /// Para listas estreitas ("A seguir"): também sem "Transmitido", que empurrava a data para fora
    static func rowStats(_ s: String) -> String {
        cardStats(s).replacingOccurrences(of: #"(?<=· )(Transmitid[oa]( em direto)?|Streamed|Emitido|Diffusé)\s+"#, with: "",
                                          options: [.regularExpression, .caseInsensitive])
    }

    /// Resposta de reel/reel_watch_sequence: só os ids (o título chega quando o Short abre) e o token seguinte
    static func parseShortsSequence(_ root: Any) -> (videos: [Video], next: String?) {
        let entries = (root as? [String: Any])?["entries"] as? [Any] ?? []
        let videos: [Video] = entries.compactMap { e in
            guard let ep = first(key: "reelWatchEndpoint", in: e) as? [String: Any], let id = ep["videoId"] as? String else { return nil }
            return short(id: id, title: "", meta: "", endpoint: ep)
        }
        let next = first(key: "continuationCommand", in: (root as? [String: Any])?["continuationEndpoint"] ?? [:])
            .flatMap { ($0 as? [String: Any])?["token"] as? String }
        return (videos, next)
    }

    private static func short(id: String, title: String, meta: String, endpoint: [String: Any]) -> Video {
        let thumb = ((endpoint["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]])?.first?["url"] as? String
        return Video(id: id, playlistId: nil, title: title, channel: "", meta: meta, badge: "Short",
                     thumbnail: url(thumb) ?? URL(string: "https://i.ytimg.com/vi/\(id)/frame0.jpg"), avatar: nil, progress: nil)
    }
}


/// Fotos de canal já vistas (nome → foto), para preencher vídeos que vêm sem foto (prateleiras de um só
/// canal, cartões de artista, "Do teu histórico"). Fica guardada na cache do Lumen, para as fotos aparecerem
/// logo ao abrir a app. Só fotos públicas de canais; o macOS pode apagar a cache quando precisar de espaço.
final class AvatarMemory: @unchecked Sendable {
    static let shared = AvatarMemory()
    private let lock = NSLock()
    private var map: [String: URL] = [:]
    private var saveScheduled = false
    private let file: URL? = {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.tubelimpo.mac", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(TestMode.isOn ? "fotos-canais-testes.json" : "fotos-canais.json")
    }()

    private init() {
        guard let file, let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        map = saved.compactMapValues { s in
            URL(string: s).flatMap { u in ["yt3.ggpht.com", "yt3.googleusercontent.com"].contains(u.host() ?? "") && u.scheme == "https" ? u : nil }
        }
    }

    func remember(_ new: [String: URL]) {
        guard !new.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        let before = map.count
        if map.count > 3000 { map.removeAll(keepingCapacity: true) }
        map.merge(new) { _, latest in latest }   // a foto mais recente (o canal pode tê-la mudado)
        if map.count != before || !saveScheduled { scheduleSave() }
    }

    func avatar(for channel: String) -> URL? {
        lock.lock(); defer { lock.unlock() }
        return map[channel]
    }

    /// Grava no máximo a cada 5 s (as páginas trazem dezenas de fotos de uma vez)
    private func scheduleSave() {
        guard !saveScheduled, file != nil else { return }
        saveScheduled = true
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) { [self] in
            lock.lock()
            let snapshot = map.mapValues(\.absoluteString)
            saveScheduled = false
            lock.unlock()
            if let file, let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: file, options: .atomic) }
        }
    }
}


extension HomeFeed {
    /// Texto de uma parte do cabeçalho do canal. O YouTube passou a trocar as palavras por ícones
    /// ("21,5 M" 👤 "1,8 mil" 🎬, que em texto ficava "21,5 M1,8 mil"): usa a versão por extenso
    /// para leitores de ecrã ou, sem ela, separa os números no sítio dos ícones.
    static func metadataPartText(_ part: [String: Any]) -> String? {
        guard let t = part["text"] as? [String: Any], let content = t["content"] as? String else { return nil }
        let runs = (t["attachmentRuns"] as? [[String: Any]] ?? []).compactMap { $0["startIndex"] as? Int }
        guard !runs.isEmpty || part["leadingIcon"] != nil else { return content }
        if let label = part["accessibilityLabel"] as? String, !label.isEmpty {
            return label.replacingOccurrences(of: ", ", with: " · ")
        }
        var pieces: [String] = [], from = 0
        let chars = Array(content)
        for i in runs.sorted() where i > from && i < chars.count {
            pieces.append(String(chars[from..<i])); from = i
        }
        pieces.append(String(chars[from...]))
        return pieces.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
