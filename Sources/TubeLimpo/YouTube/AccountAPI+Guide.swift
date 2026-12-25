import Foundation
import SwiftUI
import WebKit

/// Um canal subscrito, como aparece na barra lateral do site
struct SubChannel: Identifiable, Hashable, Sendable {
    let id: String          // UC…
    let name: String
    let path: String        // "/@nome" (ou "/channel/UC…")
    let avatar: URL?
    var hasNew: Bool        // ponto azul: vídeos que ainda não viste
}

extension AccountAPI {
    /// Os canais subscritos, pela ordem do site, com a indicação de vídeos novos (API "guide", só leitura).
    /// nil sem sessão ou se não deu para ler.
    @MainActor
    static func subscribedChannels(store: WKWebsiteDataStore) async -> [SubChannel]? {
        let (_, loggedIn) = await HomeFeed.cookieHeader(from: store)
        guard loggedIn, let data = try? await HomeFeed.signedPOST("guide", body: [:], store: store),
              let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let list = parseGuide(root)
        // as fotos servem também aos cartões que não as trazem
        AvatarMemory.shared.remember(Dictionary(list.compactMap { c in c.avatar.map { (c.name, $0) } }) { a, _ in a })
        TestMode.log("GUIDE canais=\(list.count) novos=\(list.filter(\.hasNew).count)")
        return list
    }

    /// Lê as entradas da secção "Subscrições" do guia (incluindo as escondidas em "Mostrar mais")
    nonisolated static func parseGuide(_ root: Any) -> [SubChannel] {
        var out: [SubChannel] = [], seen = Set<String>()
        func walk(_ n: Any, inSubs: Bool) {
            if let d = n as? [String: Any] {
                for (k, v) in d {
                    if k == "guideEntryRenderer", inSubs, let e = v as? [String: Any], let c = channel(e), seen.insert(c.id).inserted {
                        out.append(c)
                    } else {
                        walk(v, inSubs: inSubs || k == "guideSubscriptionsSectionRenderer")
                    }
                }
            } else if let a = n as? [Any] {
                a.forEach { walk($0, inSubs: inSubs) }   // por ordem: os arrays mantêm a ordem do site
            }
        }
        walk(root, inSubs: false)
        return out
    }

    nonisolated private static func channel(_ e: [String: Any]) -> SubChannel? {
        let be = (e["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
        guard let id = be?["browseId"] as? String, id.hasPrefix("UC") else { return nil }
        let t = e["formattedTitle"] as? [String: Any]
        let name = (t?["simpleText"] as? String)
            ?? (t?["runs"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? ""
        guard !name.isEmpty else { return nil }
        var path = "/channel/" + id
        if let p = be?["canonicalBaseUrl"] as? String, p.hasPrefix("/") { path = p }
        var avatar: URL?
        if var s = ((e["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]])?.last?["url"] as? String {
            if s.hasPrefix("//") { s = "https:" + s }
            if let u = URL(string: s), u.scheme == "https" { avatar = u }
        }
        let style = e["presentationStyle"] as? String ?? ""
        return SubChannel(id: id, name: name, path: path, avatar: avatar, hasNew: style.hasSuffix("NEW_CONTENT"))
    }
}

/// Os canais subscritos, partilhados pela barra lateral e pela página Subscrições.
@MainActor
final class SubscribedChannels: ObservableObject {
    static let shared = SubscribedChannels()
    @Published private(set) var channels: [SubChannel] = []
    @Published private(set) var loaded = false
    /// Canais que tinham vídeos novos quando a lista chegou (para a ordem da fila não mudar ao abri-los)
    private(set) var newAtLoad: Set<String> = []
    /// Quem publicou há menos tempo (lido do feed das Subscrições, no Início ou na página)
    @Published var recency = ChannelRecency()
    private var last: Date?
    private var loading = false
    /// Canais abertos nesta sessão: o ponto azul não volta até o site dizer que há outro vídeo novo
    private var seen: Set<String> = []

    /// Pede a lista se nunca a pediu ou se já tem mais de 5 minutos
    func refresh(store: WKWebsiteDataStore, force: Bool = false) {
        guard !loading, force || last.map({ Date().timeIntervalSince($0) > 300 }) ?? true else { return }
        loading = true
        Task {
            let list = await AccountAPI.subscribedChannels(store: store)
            loading = false
            last = Date()
            withAnimation(.smooth(duration: 0.25)) {
                if let list {
                    channels = list.map { c in var c = c; if seen.contains(c.id) { c.hasNew = false }; return c }
                    newAtLoad = Set(channels.filter(\.hasNew).map(\.id))
                }
                loaded = true
            }
        }
    }

    /// A app não abriu no Início nem nas Subscrições: lê o feed só para saber a ordem
    func loadRecencyIfNeeded(store: WKWebsiteDataStore) async {
        try? await Task.sleep(for: .seconds(4))   // o Início, se estiver a carregar, traz o mesmo
        guard !Task.isCancelled, recency == ChannelRecency() else { return }
        let (cookie, loggedIn) = await HomeFeed.cookieHeader(from: store)
        guard loggedIn, let v = try? await HomeFeed.fetch(path: "/feed/subscriptions", cookie: cookie), !v.isEmpty, recency == ChannelRecency() else { return }
        withAnimation(.smooth(duration: 0.25)) { recency = ChannelRecency(SubscriptionFeed(v, complete: true).days(now: Date())) { !$0.watched } }
    }

    /// Abriu o canal: tira o ponto azul
    func markSeen(path: String) {
        guard let i = channels.firstIndex(where: { $0.path.lowercased() == path.lowercased() }) else { return }
        seen.insert(channels[i].id)
        channels[i].hasNew = false
    }

    /// Mudou de conta ou terminou a sessão
    func clear() { channels = []; loaded = false; last = nil; seen = []; newAtLoad = []; recency = ChannelRecency() }
}
