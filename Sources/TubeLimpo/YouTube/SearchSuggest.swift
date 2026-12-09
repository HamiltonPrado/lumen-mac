import Foundation
import SwiftUI

/// Canal encontrado numa pesquisa
struct ChannelResult: Identifiable, Hashable, Sendable {
    let path: String      // "/@LinusTechTips" ou "/channel/UC…"
    let name: String
    let handle: String    // "@LinusTechTips"
    let subscribers: String
    let avatar: URL?
    var channelId: String? = nil   // "UC…"
    var id: String { path }
}

enum SearchAPI {
    /// Sugestões de texto do YouTube enquanto se escreve (pedido pequeno, anónimo).
    static func suggestions(_ q: String) async -> [String] {
        var c = URLComponents(string: "https://suggestqueries-clients6.youtube.com/complete/search")!
        c.queryItems = [.init(name: "client", value: "youtube"), .init(name: "ds", value: "yt"),
                        .init(name: "hl", value: HomeFeed.youtubeLanguage.hl), .init(name: "gl", value: HomeFeed.youtubeLanguage.gl), .init(name: "q", value: q),
                        .init(name: "oe", value: "utf-8")]
        // às vezes a resposta vem em Latin-1 (acentos partidos em UTF-8): aceita os dois
        guard let url = c.url, let (data, _) = try? await URLSession.shared.data(from: url),
              var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return [] }
        // vem como JSONP: window.google.ac.h([...])
        if let a = text.firstIndex(of: "("), let b = text.lastIndex(of: ")") { text = String(text[text.index(after: a)..<b]) }
        guard let arr = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [Any],
              arr.count > 1, let items = arr[1] as? [Any] else { return [] }
        return items.compactMap { ($0 as? [Any])?.first as? String }.prefix(6).map { $0 }
    }

    /// Primeiros vídeos do YouTube para o texto (música incluída), para tocar logo a partir das sugestões.
    static func videos(_ q: String, limit: Int = 3) async -> [Video] {
        var req = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(HomeFeed.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie")
        req.httpShouldHandleCookies = false
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB", "clientVersion": HomeFeed.clientVersion, "hl": HomeFeed.youtubeLanguage.hl, "gl": HomeFeed.youtubeLanguage.gl]],
            "query": q,
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return [] }
        return await Task.detached(priority: .userInitiated) { () -> [Video] in
            guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
            return Array(HomeFeed.parse(root).filter { $0.playlistId == nil }.prefix(limit))
        }.value
    }

    /// Canais que correspondem à pesquisa (API interna do YouTube, filtro "só canais").
    static func channels(_ q: String, limit: Int = 3) async -> [ChannelResult] {
        var req = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(HomeFeed.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie")
        req.httpShouldHandleCookies = false
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB", "clientVersion": HomeFeed.clientVersion, "hl": HomeFeed.youtubeLanguage.hl, "gl": HomeFeed.youtubeLanguage.gl]],
            "query": q,
            "params": "EgIQAg==",   // filtro: só canais
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return [] }
        let found = await Task.detached(priority: .userInitiated) { () -> [ChannelResult] in
            guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
            return J.all("channelRenderer", in: root).compactMap { any -> ChannelResult? in
                guard let c = any as? [String: Any] else { return nil }
                let name = J.runs(c["title"])
                // o YouTube troca os campos: "subscriberCountText" traz o @nome e "videoCountText" os subscritores
                let a = J.runs(c["subscriberCountText"]), b = J.runs(c["videoCountText"])
                let handle = a.hasPrefix("@") ? a : (b.hasPrefix("@") ? b : "")
                let subs = a.hasPrefix("@") ? b : a
                let be = J.first("browseEndpoint", in: c["navigationEndpoint"] ?? [:]) as? [String: Any]
                let path = (be?["canonicalBaseUrl"] as? String)
                    ?? (handle.isEmpty ? nil : "/" + handle)
                    ?? (be?["browseId"] as? String).map { "/channel/" + $0 }
                guard !name.isEmpty, let path else { return nil }
                let thumbs = J.first("thumbnails", in: c["thumbnail"] ?? [:]) as? [[String: Any]] ?? []
                var avatar = (thumbs.last?["url"] as? String)
                if avatar?.hasPrefix("//") == true { avatar = "https:" + avatar! }
                return ChannelResult(path: path, name: name, handle: handle, subscribers: subs, avatar: avatar.flatMap(URL.init(string:)),
                                     channelId: c["channelId"] as? String)
            }.prefix(limit).map { $0 }
        }.value
        // os canais encontrados ensinam a foto (vídeos do histórico e de cartões vêm sem ela)
        AvatarMemory.shared.remember(Dictionary(found.compactMap { c in c.avatar.map { (c.name, $0) } }) { a, _ in a })
        return found
    }
}

/// Sugestões ao escrever, por esta ordem: o que a pessoa vê (histórico, gostos, mais vistos),
/// pesquisas recentes, vídeos do YouTube, sugestões de texto e, só se baterem certo, canais.
@MainActor
final class SearchSuggestModel: ObservableObject {
    @Published var personal: [Video] = []
    @Published var recents: [String] = []
    @Published var videos: [Video] = []
    @Published var texts: [String] = []
    @Published var channels: [ChannelResult] = []
    private var task: Task<Void, Never>?

    func update(_ raw: String, library: PersonalLibrary) {
        task?.cancel()
        let q = raw.trimmingCharacters(in: .whitespaces)
        // locais (instantâneos): o que vês e o que já pesquisaste
        personal = q.isEmpty ? [] : library.match(q, limit: 4)
        recents = library.recent(matching: q, limit: q.isEmpty ? 6 : 3)
        guard !q.isEmpty else { videos = []; texts = []; channels = []; return }
        task = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            async let t = SearchAPI.suggestions(q)
            async let v = q.count >= 2 ? SearchAPI.videos(q, limit: 4) : []
            async let c = q.count >= 3 ? SearchAPI.channels(q, limit: 6) : []
            let (texts, vids, chans) = await (t, v, c)
            guard !Task.isCancelled else { return }
            let mine = Set(self.personal.map(\.id))
            self.videos = Array(vids.filter { !mine.contains($0.id) }.prefix(3))
            let recentSet = Set(self.recents.map(PersonalLibrary.normalize))
            self.texts = Array(texts.filter { !recentSet.contains(PersonalLibrary.normalize($0)) }.prefix(4))
            // canais só quando o nome (ou o @) começa pelo que foi escrito — no máximo 2
            let nq = PersonalLibrary.normalize(q).replacingOccurrences(of: " ", with: "")
            self.channels = Array(chans.filter { c in
                let name = PersonalLibrary.normalize(c.name).replacingOccurrences(of: " ", with: "")
                let handle = PersonalLibrary.normalize(c.handle).replacingOccurrences(of: "@", with: "")
                return name.hasPrefix(nq) || handle.hasPrefix(nq)
            }.prefix(2))
        }
    }

    func clear() { task?.cancel(); personal = []; recents = []; videos = []; texts = []; channels = [] }
}
