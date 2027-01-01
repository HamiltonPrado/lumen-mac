import Foundation
import WebKit

/// Canais com o sininho em "Todas" (lidos de "Gerir subscrições", /feed/channels). Só leitura.
struct BellChannels: Equatable {
    var paths: Set<String> = []   // "/@nome" e "/channel/UC…", em minúsculas
    var names: Set<String> = []   // nome do canal, para os vídeos que não trazem o endereço
    var count = 0

    func contains(_ v: Video) -> Bool {
        if let p = v.channelPath?.lowercased(), paths.contains(p) { return true }
        return !v.channel.isEmpty && names.contains(v.channel)
    }
}

extension AccountAPI {
    /// Todas as páginas de "Gerir subscrições" (vêm aos ~100 canais). nil se não deu para ler.
    @MainActor
    static func bellChannels(store: WKWebsiteDataStore) async -> BellChannels? {
        let (cookie, loggedIn) = await HomeFeed.cookieHeader(from: store)
        guard loggedIn, let root = try? await HomeFeed.fetchRoot(path: "/feed/channels", cookie: cookie) else { return nil }
        var page = parseBellChannels(root)
        var result = page.bell
        var seen = page.total, tokens = Set<String>()
        for _ in 0..<30 {   // limite de segurança: 3000 subscrições
            guard let token = page.next, tokens.insert(token).inserted,
                  let data = try? await HomeFeed.signedPOST("browse", body: ["continuation": token], store: store),
                  let next = try? JSONSerialization.jsonObject(with: data) else { break }
            page = parseBellChannels(next)
            result.paths.formUnion(page.bell.paths)
            result.names.formUnion(page.bell.names)
            result.count += page.bell.count
            seen += page.total
        }
        TestMode.log("BELL subscrições=\(seen) com-sininho=\(result.count)")
        return result
    }

    /// Uma página: os canais com o sininho em "Todas", quantos canais tinha e o token da seguinte
    nonisolated static func parseBellChannels(_ root: Any) -> (bell: BellChannels, total: Int, next: String?) {
        var bell = BellChannels(), total = 0, next: String?
        func walk(_ n: Any) {
            if let d = n as? [String: Any] {
                if let c = d["channelRenderer"] as? [String: Any] {
                    total += 1
                    if bellIsAll(c) { add(c) }
                    return
                }
                if let cmd = d["continuationCommand"] as? [String: Any], let t = cmd["token"] as? String { next = t }
                d.values.forEach(walk)
            } else if let a = n as? [Any] { a.forEach(walk) }
        }
        func add(_ c: [String: Any]) {
            bell.count += 1
            if let id = c["channelId"] as? String { bell.paths.insert("/channel/\(id)".lowercased()) }
            let be = (c["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
            if let p = be?["canonicalBaseUrl"] as? String, p.hasPrefix("/") { bell.paths.insert(p.lowercased()) }
            let title = c["title"] as? [String: Any]
            if let name = (title?["simpleText"] as? String)
                ?? (title?["runs"] as? [[String: Any]])?.compactMap({ $0["text"] as? String }).joined() {
                bell.names.insert(name)
            }
        }
        walk(root)
        return (bell, total, next)
    }

    /// O estado atual do botão do sininho tem o ícone NOTIFICATIONS_ACTIVE ("Todas");
    /// NOTIFICATIONS_NONE é "Personalizadas" e NOTIFICATIONS_OFF é "Nenhuma"
    nonisolated private static func bellIsAll(_ c: [String: Any]) -> Bool {
        let sub = (c["subscribeButton"] as? [String: Any])?["subscribeButtonRenderer"] as? [String: Any]
        guard let toggle = (sub?["notificationPreferenceButton"] as? [String: Any])?["subscriptionNotificationToggleButtonRenderer"] as? [String: Any],
              let current = toggle["currentStateId"] as? Int else { return false }
        let state = (toggle["states"] as? [[String: Any]])?.first { $0["stateId"] as? Int == current }
        let icon = (((state?["state"] as? [String: Any])?["buttonRenderer"] as? [String: Any])?["icon"] as? [String: Any])?["iconType"] as? String
        return icon == "NOTIFICATIONS_ACTIVE"
    }
}
