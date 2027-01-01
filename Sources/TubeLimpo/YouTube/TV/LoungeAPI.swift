import Foundation

// MARK: - "Lounge": a ligação do YouTube entre o comando (Lumen) e a TV

/// API do YouTube usada pelo telemóvel para comandar a app da TV (não oficial: pode mudar).
enum LoungeAPI {
    /// Nos testes pode apontar para uma TV simulada
    static let base = TestMode.value("LOUNGE") ?? "https://www.youtube.com/api/lounge"

    /// A TV está ligada e com o YouTube aberto? (só pergunta; nil = não se sabe)
    static func isOnline(token: String) async -> Bool? {
        guard let o = await postForm(base + "/pairing/get_screen_availability", ["lounge_token": token]) else { return nil }
        // desligada: a resposta vem vazia, sem "screens"
        return ((o["screens"] as? [[String: Any]])?.first?["status"] as? String) == "online"
    }

    /// "Associar com código de TV": o código de 12 dígitos que a TV mostra → a TV
    static func pair(code: String) async -> (screen: CastScreen, token: String)? {
        let digits = code.filter(\.isNumber)
        guard digits.count >= 12 else { TVLog.write("código: tem \(digits.count) dígitos (precisa de 12)"); return nil }
        let o = await postForm(base + "/pairing/get_screen", ["pairing_code": digits])
        guard let s = o?["screen"] as? [String: Any], let id = s["screenId"] as? String,
              let token = s["loungeToken"] as? String else {
            TVLog.write("código: recusado pelo YouTube (resposta: \(o.map { Array($0.keys).joined(separator: ",") } ?? "nenhuma"))"); return nil
        }
        TVLog.write("código: aceite · TV \(s["name"] as? String ?? "?")")
        return (CastScreen(name: s["name"] as? String ?? "TV", screenId: id, appURL: nil), token)
    }

    /// Senha temporária para falar com a TV (dura cerca de duas semanas)
    static func loungeToken(screenId: String) async -> String? {
        let o = await postForm(base + "/pairing/get_lounge_token_batch", ["screen_ids": screenId])
        let t = ((o?["screens"] as? [[String: Any]])?.first)?["loungeToken"] as? String
        TVLog.write("senha da TV: \(t != nil ? "obtida" : "falhou")")
        return t
    }

    static func postForm(_ url: String, _ fields: [String: String]) async -> [String: Any]? {
        guard let u = URL(string: url) else { return nil }
        var req = URLRequest(url: u, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = form(fields).data(using: .utf8)
        guard let (data, _) = try? await SessionRequests.data(for: req) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func form(_ fields: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.value)" }
            .joined(separator: "&")
    }
}
