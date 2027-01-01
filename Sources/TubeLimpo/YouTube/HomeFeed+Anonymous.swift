import Foundation

extension HomeFeed {
    /// Pedido à API interna do YouTube sem sessão: não leva os cookies da conta nem fica no histórico dela.
    static func anonymousPOST(_ endpoint: String, body: [String: Any], clientVersion: String = HomeFeed.clientVersion) -> URLRequest {
        var req = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/\(endpoint)?prettyPrint=false")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie")
        req.httpShouldHandleCookies = false
        var full = body
        full["context"] = ["client": ["clientName": "WEB", "clientVersion": clientVersion, "hl": youtubeLanguage.hl, "gl": youtubeLanguage.gl]]
        req.httpBody = try? JSONSerialization.data(withJSONObject: full)
        return req
    }
}
