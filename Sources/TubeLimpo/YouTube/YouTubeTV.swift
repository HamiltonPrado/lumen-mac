import Darwin
import Foundation

/// Uma TV (ou outro aparelho) com a app do YouTube, para onde se pode mandar um vídeo.
struct CastScreen: Codable, Hashable, Identifiable, Sendable {
    var id: String { screenId ?? appURL ?? name }
    var name: String
    /// Identificador do YouTube na TV (só existe com a app do YouTube aberta ou já associada)
    var screenId: String?
    /// Endereço DIAL da app do YouTube na TV (descoberta na rede; permite abrir a app)
    var appURL: String?
}

// MARK: - Registo (para perceber onde falha a ligação à TV)

/// ~/Library/Logs/Lumen/tv.log: cada passo da ligação à TV (sem tokens nem dados da conta).
enum TVLog {
    private static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Lumen")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("tv.log")
    }()
    private static let queue = DispatchQueue(label: "lumen.tvlog")

    static func write(_ s: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(s)\n"
        queue.async {
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
            else { try? Data(line.utf8).write(to: url) }
            // não deixa crescer: mantém os últimos ~200 KB
            if let a = try? FileManager.default.attributesOfItem(atPath: url.path), (a[.size] as? Int ?? 0) > 400_000,
               let d = try? Data(contentsOf: url) { try? d.suffix(200_000).write(to: url) }
        }
    }
}

// MARK: - Descoberta na rede (DIAL, o mesmo que o telemóvel usa)

/// Procura na rede local aparelhos com DIAL (Smart TVs, Android TV, Fire TV, consolas…)
/// e pergunta a cada um pela app do YouTube.
enum DIALDiscovery {
    /// Último erro ao procurar (errno), para explicar à pessoa porque não aparece nada
    nonisolated(unsafe) static var lastError: Int32 = 0

    static func scan(seconds: Double = 3) async -> [CastScreen] {
        let locations = await Task.detached(priority: .userInitiated) { ssdpSearch(seconds: seconds) }.value
        TVLog.write("procura: \(locations.count) aparelho(s) DIAL responderam\(lastError != 0 ? " · erro de rede \(lastError)" : "")")
        return await withTaskGroup(of: CastScreen?.self) { group in
            for loc in locations { group.addTask { await describe(location: loc) } }
            var out: [CastScreen] = []
            for await s in group { if let s, !out.contains(where: { $0.id == s.id }) { out.append(s) } }
            return out.sorted { $0.name < $1.name }
        }
    }

    /// M-SEARCH por UDP multicast; devolve os endereços (LOCATION) de quem responde
    /// Em testes: o que responde a uma procura geral (ST: ssdp:all), com o cabeçalho SERVER
    static func debugSearchAll(seconds: Double = 4) -> [String] { ssdpSearch(seconds: seconds, st: "ssdp:all", keepRaw: true) }

    private static func ssdpSearch(seconds: Double, st: String = "urn:dial-multiscreen-org:service:dial:1", keepRaw: Bool = false) -> [String] {
        lastError = 0
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { close(fd) }
        var tv = timeval(tv_sec: 0, tv_usec: 300_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var ttl: UInt8 = 2
        setsockopt(fd, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(1900).bigEndian
        addr.sin_addr.s_addr = inet_addr("239.255.255.250")
        let msg = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\n" +
                  "ST: \(st)\r\nUSER-AGENT: Lumen/1.0 DIAL/1.0\r\n\r\n"
        for _ in 0..<2 {   // duas vezes: o UDP pode perder-se
            let sent = msg.withCString { p in
                withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, p, strlen(p), 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
            if sent < 0 { lastError = errno }   // 65 = "No route to host": o macOS bloqueou a rede local
        }
        var found: [String] = []
        let end = Date().addingTimeInterval(seconds)
        var buf = [UInt8](repeating: 0, count: 4096)
        while Date() < end {
            let n = recv(fd, &buf, buf.count, 0)
            guard n > 0, let text = String(bytes: buf[0..<n], encoding: .utf8) else { continue }
            if keepRaw {
                let pick = text.components(separatedBy: "\r\n").filter { l in ["server:", "st:", "location:"].contains { l.lowercased().hasPrefix($0) } }
                found.append(pick.joined(separator: " ¦ "))
                continue
            }
            for line in text.components(separatedBy: "\r\n") where line.lowercased().hasPrefix("location:") {
                let loc = line.dropFirst("location:".count).trimmingCharacters(in: .whitespaces)
                if !found.contains(loc) { found.append(loc) }
            }
        }
        return found
    }

    /// Descrição do aparelho → nome + endereço da app do YouTube (+ screenId, se a app estiver aberta)
    private static func describe(location: String) async -> CastScreen? {
        guard let url = URL(string: location) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 3)
        req.setValue("Lumen/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              let appBase = http.value(forHTTPHeaderField: "Application-URL") else { return nil }
        let xml = String(data: data, encoding: .utf8) ?? ""
        let name = tag("friendlyName", in: xml) ?? url.host() ?? "TV"
        let appURL = (appBase.hasSuffix("/") ? appBase : appBase + "/") + "YouTube"
        guard let app = await youtubeApp(appURL) else {   // sem app do YouTube: não interessa
            TVLog.write("procura: \(name) não tem a app do YouTube por DIAL"); return nil
        }
        TVLog.write("procura: \(name) · YouTube \(app.running ? "aberto" : "fechado") · screenId \(app.screenId != nil ? "sim" : "não")")
        return CastScreen(name: name, screenId: app.screenId, appURL: appURL)
    }

    /// Em testes: descreve cada aparelho DIAL (cabeçalhos, nome e como responde a vários nomes da app)
    static func debugDescribeAll() async -> [String] {
        let locations = ssdpSearch(seconds: 3)
        var out: [String] = []
        for loc in locations {
            guard let url = URL(string: loc),
                  let (data, resp) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 3)),
                  let http = resp as? HTTPURLResponse else { out.append("\(loc) sem resposta"); continue }
            let xml = String(data: data, encoding: .utf8) ?? ""
            let app = http.value(forHTTPHeaderField: "Application-URL") ?? "-"
            out.append("\(loc) · Application-URL=\(app) · friendlyName=\(tag("friendlyName", in: xml) ?? "-") · fabricante=\(tag("manufacturer", in: xml) ?? "-") · modelo=\(tag("modelName", in: xml) ?? "-")")
            guard app != "-" else { continue }
            let base = app.hasSuffix("/") ? app : app + "/"
            for name in ["YouTube", "youtube", "YouTubeTV", "YouTube.leanback.v4", "Netflix"] {
                guard let u = URL(string: base + name),
                      let (d, r) = try? await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 3)) else {
                    out.append("   \(name): sem resposta"); continue
                }
                let body = String(data: d, encoding: .utf8) ?? ""
                out.append("   \(name): HTTP \((r as? HTTPURLResponse)?.statusCode ?? 0) · estado=\(tag("state", in: body) ?? "-") · screenId=\(tag("screenId", in: body) != nil) · \(body.replacingOccurrences(of: "\n", with: " ").prefix(160))")
            }
        }
        return out
    }

    /// Estado da app do YouTube na TV (404 = não tem a app)
    static func youtubeApp(_ appURL: String) async -> (running: Bool, screenId: String?)? {
        guard let u = URL(string: appURL),
              let (data, resp) = try? await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 3)),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let xml = String(data: data, encoding: .utf8) ?? ""
        return (tag("state", in: xml) == "running", tag("screenId", in: xml))
    }

    /// Abre a app do YouTube na TV (DIAL "launch"); depois de abrir, a TV passa a ter screenId
    static func launchYouTube(_ appURL: String) async -> Bool {
        guard let u = URL(string: appURL) else { return false }
        var req = URLRequest(url: u, timeoutInterval: 5)
        req.httpMethod = "POST"
        req.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data()
        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              let code = (resp as? HTTPURLResponse)?.statusCode else { return false }
        return code == 201 || code == 200
    }

    private static func tag(_ name: String, in xml: String) -> String? {
        guard let r = xml.range(of: "<\(name)[^>]*>([^<]*)</\(name)>", options: .regularExpression) else { return nil }
        let inner = xml[r].replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let s = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}

// MARK: - "Lounge": a ligação do YouTube entre o comando (Lumen) e a TV

/// API do YouTube usada pelo telemóvel para comandar a app da TV (não oficial: pode mudar).
enum LoungeAPI {
    /// "Associar com código de TV": o código de 12 dígitos que a TV mostra → a TV
    static func pair(code: String) async -> (screen: CastScreen, token: String)? {
        let digits = code.filter(\.isNumber)
        guard digits.count >= 12 else { TVLog.write("código: tem \(digits.count) dígitos (precisa de 12)"); return nil }
        let o = await postForm("https://www.youtube.com/api/lounge/pairing/get_screen", ["pairing_code": digits])
        guard let s = o?["screen"] as? [String: Any], let id = s["screenId"] as? String,
              let token = s["loungeToken"] as? String else {
            TVLog.write("código: recusado pelo YouTube (resposta: \(o.map { Array($0.keys).joined(separator: ",") } ?? "nenhuma"))"); return nil
        }
        TVLog.write("código: aceite · TV \(s["name"] as? String ?? "?")")
        return (CastScreen(name: s["name"] as? String ?? "TV", screenId: id, appURL: nil), token)
    }

    /// Senha temporária para falar com a TV (dura cerca de duas semanas)
    static func loungeToken(screenId: String) async -> String? {
        let o = await postForm("https://www.youtube.com/api/lounge/pairing/get_lounge_token_batch", ["screen_ids": screenId])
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
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func form(_ fields: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.value)" }
            .joined(separator: "&")
    }
}

/// Uma sessão de comando com uma TV: liga-se, manda o vídeo e depois play/pausa/saltos.
actor LoungeSession {
    let screen: CastScreen
    private let token: String
    private let deviceId = UUID().uuidString
    private var sid: String?
    private var gsession: String?
    private var rid = Int.random(in: 10_000...80_000)
    private var ofs = 0
    private let bind = "https://www.youtube.com/api/lounge/bc/bind"

    init(screen: CastScreen, token: String) {
        self.screen = screen
        self.token = token
    }

    var connected: Bool { sid != nil }

    /// Liga como "comando" (a TV pode mostrar que um aparelho se ligou)
    func connect() async -> Bool {
        let params = ["RID": String(nextRID()), "VER": "8", "CVER": "1", "loungeIdToken": token]
        let body = ["device": "REMOTE_CONTROL", "id": deviceId, "name": "Lumen (Mac)", "mdx-version": "3",
                    "pairing_type": "cast", "app": "android-phone-13.14.55", "count": "0"]
        guard let text = await post(params: params, body: body) else { TVLog.write("ligar: o YouTube recusou a ligação"); return false }
        sid = match(#""c","([^"]+)""#, in: text)
        gsession = match(#""S","([^"]+)""#, in: text)
        TVLog.write("ligar: sessão \(sid != nil ? "aberta" : "sem SID") · gsession \(gsession != nil ? "sim" : "não") · \(text.count) bytes")
        return sid != nil
    }

    /// Manda um comando (setPlaylist, play, pause, seekTo, setVolume…)
    @discardableResult
    func send(_ action: String, _ args: [String: String] = [:]) async -> Bool {
        if sid == nil, !(await connect()) { return false }
        var body = ["count": "1", "ofs": String(ofs), "req0__sc": action]
        for (k, v) in args { body["req0_" + k] = v }
        ofs += 1
        var params = ["RID": String(nextRID()), "VER": "8", "CVER": "1", "loungeIdToken": token]
        params["SID"] = sid
        params["gsessionid"] = gsession
        if await post(params: params, body: body) != nil { TVLog.write("comando \(action): ok"); return true }
        TVLog.write("comando \(action): falhou, a ligar de novo")
        // a sessão pode ter expirado: liga de novo e tenta uma vez
        sid = nil
        guard await connect() else { return false }
        params["SID"] = sid; params["gsessionid"] = gsession; params["RID"] = String(nextRID())
        return await post(params: params, body: body) != nil
    }

    /// Toca este vídeo na TV, a partir deste tempo
    func play(videoId: String, at seconds: Double) async -> Bool {
        await send("setPlaylist", ["videoId": videoId, "videoIds": videoId, "currentIndex": "0",
                                   "currentTime": String(Int(seconds)), "listId": "", "audioOnly": "false",
                                   "params": "", "playerParams": ""])
    }

    func disconnect() async {
        guard sid != nil else { return }
        var params = ["RID": String(nextRID()), "VER": "8", "CVER": "1", "loungeIdToken": token, "TYPE": "terminate"]
        params["SID"] = sid
        params["gsessionid"] = gsession
        _ = await post(params: params, body: ["ui": ""])
        sid = nil
    }

    private func nextRID() -> Int { rid += 1; return rid }

    private func post(params: [String: String], body: [String: String]) async -> String? {
        var c = URLComponents(string: bind)!
        c.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let u = c.url else { return nil }
        var req = URLRequest(url: u, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(token, forHTTPHeaderField: "X-YouTube-LoungeId-Token")
        req.httpBody = LoungeAPI.form(body).data(using: .utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let code = (resp as? HTTPURLResponse)?.statusCode else { TVLog.write("rede: sem resposta do YouTube"); return nil }
        guard (200..<300).contains(code) else {
            TVLog.write("rede: HTTP \(code) · \(String(data: data.prefix(160), encoding: .utf8) ?? "")"); return nil
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func match(_ pattern: String, in text: String) -> String? {
        guard let r = text.range(of: pattern, options: .regularExpression) else { return nil }
        return String(text[r]).components(separatedBy: "\"").dropLast().last
    }
}
