import Foundation
import WebKit

/// Guarda no histórico do YouTube os vídeos vistos no leitor leve.
/// O leitor leve é um embed dentro de uma página da app; para o WebKit é um contexto de terceiros, por isso
/// não leva os cookies da sessão e o YouTube não regista nada. Aqui faz-se o que o site faz: depois de
/// alguns segundos a tocar, pede o leitor com a sessão e chama o endereço de registo que ele indica
/// (playbackTracking.videostatsPlaybackUrl). Se o histórico estiver pausado na conta, o YouTube ignora.
@MainActor
final class WatchHistory {
    static let shared = WatchHistory()
    private var done: Set<String> = []
    static let minimumSeconds = 3.0

    /// Chamado a cada atualização do leitor
    func observe(videoId: String, time: Double, paused: Bool, store: WKWebsiteDataStore) {
        guard !paused, time >= Self.minimumSeconds, !done.contains(videoId) else { return }
        done.insert(videoId)
        Task { await mark(videoId, store: store) }
    }

    private func mark(_ id: String, store: WKWebsiteDataStore) async {
        let cookies = await store.httpCookieStore.allCookies().filter { $0.domain.hasSuffix("youtube.com") }
        guard cookies.contains(where: { $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" }) else { return } // sem sessão
        guard let data = try? await HomeFeed.signedPOST("player", body: ["videoId": id], store: store),
              let root = try? JSONSerialization.jsonObject(with: data),
              let base = Self.playbackURL(in: root), let url = Self.markURL(base) else {
            TestMode.log("HISTORICO sem endereço de registo"); return
        }
        if TestMode.isOn && TestMode.value("MARKWATCHED") != "1" {
            TestMode.log("HISTORICO pronto (teste: não enviado) \(url.host() ?? "")"); return   // a conta dos testes é só de leitura
        }
        var req = URLRequest(url: url)
        req.setValue(HomeFeed.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; "), forHTTPHeaderField: "Cookie")
        req.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")
        req.httpShouldHandleCookies = false
        let code = ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode ?? 0
        TestMode.log("HISTORICO enviado \(code)")
    }

    nonisolated static func playbackURL(in root: Any) -> String? {
        let tracking = (root as? [String: Any])?["playbackTracking"] as? [String: Any]
        return (tracking?["videostatsPlaybackUrl"] as? [String: Any])?["baseUrl"] as? String
    }

    /// O endereço de registo com os parâmetros que o site junta (ver=2 e um identificador da reprodução).
    /// Só endereços https do YouTube: os cookies da sessão nunca vão para outro sítio.
    nonisolated static func markURL(_ base: String) -> URL? {
        guard var c = URLComponents(string: base), c.scheme == "https",
              let h = c.host?.lowercased(), h == "youtube.com" || h.hasSuffix(".youtube.com") else { return nil }
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let cpn = String((0..<16).map { _ in chars.randomElement()! })
        var items = (c.queryItems ?? []).filter { $0.name != "ver" && $0.name != "cpn" }
        items += [URLQueryItem(name: "ver", value: "2"), URLQueryItem(name: "cpn", value: cpn)]
        c.queryItems = items
        return c.url
    }
}
