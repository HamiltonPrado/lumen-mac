import CryptoKit
import Foundation
import WebKit

/// Pedidos ao YouTube: cabeçalhos (identidade, língua), cookies da sessão e a API interna assinada.
extension HomeFeed {
    /// Identidade de Safari nos pedidos HTTP
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    /// Língua e país pedidos ao YouTube: os da app (português de Portugal, espanhol, francês, ou inglês nas outras)
    static var youtubeLanguage: (hl: String, gl: String, accept: String) {
        let app = Bundle.main.preferredLocalizations.first ?? "pt"
        if app.hasPrefix("pt") { return ("pt-PT", "PT", "pt-PT,pt;q=0.9,en;q=0.6") }
        let region = Locale.current.region?.identifier ?? "US"
        for lang in ["es", "fr"] where app.hasPrefix(lang) { return (lang, region, "\(lang)-\(region),\(lang);q=0.9,en;q=0.6") }
        return ("en", region, "en-\(region),en;q=0.9")
    }

    /// Para onde vão os cookies que o YouTube devolve nos pedidos com sessão (o Browser liga isto
    /// ao WKWebsiteDataStore). Sem isto, os cookies renovados perdiam-se e a sessão acabava por expirar.
    static var cookieSink: (@Sendable ([HTTPCookie]) -> Void)? {
        get { shared.withLock { $0.cookieSink } }
        set { shared.withLock { $0.cookieSink = newValue } }
    }

    /// Os cookies que vieram numa resposta
    nonisolated static func cookies(in resp: URLResponse?) -> [HTTPCookie] {
        guard let http = resp as? HTTPURLResponse, let url = http.url else { return [] }
        let headers = http.allHeaderFields.reduce(into: [String: String]()) { d, kv in
            if let k = kv.key as? String, let v = kv.value as? String { d[k] = v }
        }
        return HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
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
        // para o cofre desta conta, que pode não ser a que está em uso (os nomes e fotos das outras também se atualizam)
        for c in Self.cookies(in: resp) { await store.httpCookieStore.setCookie(c) }
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw URLError(.badServerResponse, userInfo: ["status": h.statusCode])
        }
        return data
    }

    /// Endereço no www.youtube.com a partir de um caminho ("/@canal", "/feed/history"). nil se o caminho
    /// pudesse levar a outro servidor ("@outro.com", "//outro.com"): os cookies da sessão nunca saem do YouTube.
    nonisolated static func youtubeURL(_ path: String) -> URL? {
        guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains("\\"),
              let u = URL(string: "https://www.youtube.com" + path), u.host() == "www.youtube.com" else { return nil }
        return u
    }

    static func fetchRoot(path: String, cookie: String) async throws -> Any? {
        guard let url = youtubeURL(path) else { throw URLError(.badURL) }
        let sink = cookieSink   // o da conta de agora: a resposta pode chegar já com outra conta em uso
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(youtubeLanguage.accept, forHTTPHeaderField: "Accept-Language")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        req.httpShouldHandleCookies = false
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if !cookie.isEmpty { let new = cookies(in: resp); if !new.isEmpty { sink?(new) } }   // só com a sessão (os pedidos anónimos não mexem nela)
        return await Task.detached(priority: .userInitiated) {
            guard let html = String(data: data, encoding: .utf8) else { return nil }
            if let r = html.range(of: #""INNERTUBE_CONTEXT_CLIENT_VERSION":"([^"]+)""#, options: .regularExpression) {
                let v = String(html[r]).components(separatedBy: "\"")[3]
                if !v.isEmpty { clientVersion = v }
            }
            return extractInitialData(html)
        }.value
    }
}
