import Darwin
import Foundation

/// Uma TV (ou outro aparelho) com a app do YouTube, para onde se pode mandar um vídeo.
struct CastScreen: Codable, Hashable, Identifiable, Sendable {
    var id: String { screenId ?? appURL ?? castService ?? name }
    var name: String
    /// Identificador do YouTube na TV (só existe com a app do YouTube aberta ou já associada)
    var screenId: String?
    /// Endereço DIAL da app do YouTube na TV (descoberta na rede; permite abrir a app)
    var appURL: String?
    /// Nome na rede de uma Android TV / Chromecast (Google Cast; também permite abrir a app)
    var castService: String? = nil

    /// Está (ou esteve) na rede: o Lumen consegue abrir lá o YouTube
    var canOpenYouTube: Bool { appURL != nil || castService != nil }

    /// O mesmo aparelho, por qualquer uma das formas de o reconhecer
    func isSame(as o: CastScreen) -> Bool {
        screenId != nil && screenId == o.screenId || appURL != nil && appURL == o.appURL
            || castService != nil && castService == o.castService
    }

    private var host: String? { appURL.flatMap { URL(string: $0)?.host() } }

    /// O que se encontrou na rede + as TVs guardadas, sem repetir. Com a app do YouTube fechada a TV não diz
    /// o screenId: reconhece-se pelo endereço (senão a mesma TV aparecia duas vezes). Fica o nome que a pessoa deu.
    static func merge(found: [CastScreen], saved: [CastScreen]) -> [CastScreen] {
        var out: [CastScreen] = []
        for var f in joined(found) {
            if let s = saved.first(where: { $0.isSame(as: f) })
                // algumas (LG) mudam de porta ao ligar: com a app fechada, reconhece-se pelo endereço na rede
                ?? (f.screenId == nil ? saved.first { $0.host != nil && $0.host == f.host } : nil) {
                f.name = s.name
                f.screenId = f.screenId ?? s.screenId
                f.appURL = f.appURL ?? s.appURL
                f.castService = f.castService ?? s.castService
            }
            if !out.contains(where: { $0.id == f.id }) { out.append(f) }
        }
        // as já usadas primeiro, pela ordem em que foram usadas
        let known = saved.map { s in out.first { $0.id == s.id || $0.isSame(as: s) } ?? s }
        return known + out.filter { o in !known.contains { $0.id == o.id } }
    }

    /// Algumas Android TV respondem às duas procuras (DIAL e Google Cast), com o mesmo nome: ficam numa só.
    /// Com nomes repetidos não se adivinha qual é qual.
    private static func joined(_ found: [CastScreen]) -> [CastScreen] {
        var out = found
        for c in found where c.castService != nil && c.appURL == nil {
            let twins = found.filter { $0.name.lowercased() == c.name.lowercased() && $0 != c }
            guard twins.count == 1, twins[0].castService == nil, let i = out.firstIndex(of: twins[0]) else { continue }
            out[i].castService = c.castService
            out.removeAll { $0 == c }
        }
        return out
    }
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
        if TestMode.value("LOUNGE") != nil { TestMode.log("TV \(s)"); return }   // TV simulada: não entra no registo da pessoa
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

    static func scan(seconds: Double = 4) async -> [CastScreen] {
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
        var failed: Int32 = 0, reached = false
        let networks = localNetworks()
        /// Uma vez por cada rede do Mac: com uma VPN ligada, o pedido ia só para ela e nenhuma TV o recebia
        func ask() {
            if networks.isEmpty { send(counts: true) }
            for n in networks {
                var a = n.address
                setsockopt(fd, IPPROTO_IP, IP_MULTICAST_IF, &a, socklen_t(MemoryLayout<in_addr>.size))
                send(counts: n.name.hasPrefix("en"))   // Wi-Fi ou cabo; as redes das máquinas virtuais não contam
            }
        }
        func send(counts: Bool) {
            let sent = msg.withCString { p in
                withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, p, strlen(p), 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
            if sent < 0 { failed = errno } else if counts { reached = true }   // 65 = "No route to host": o macOS bloqueou a rede local
        }
        var found: [String] = []
        let start = Date()
        // espalhados: o Wi-Fi perde pedidos, e logo a seguir a abrir a app o macOS ainda pode estar a bloquear
        var asks = [0, 0.1, 0.8, 1.6]
        defer { lastError = reached ? 0 : failed }
        var buf = [UInt8](repeating: 0, count: 4096)
        while Date().timeIntervalSince(start) < seconds {
            while let next = asks.first, Date().timeIntervalSince(start) >= next { asks.removeFirst(); ask() }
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

    /// Redes locais do Mac (Wi-Fi, cabo), sem VPN nem a interna
    private static func localNetworks() -> [(name: String, address: in_addr)] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var out: [(name: String, address: in_addr)] = []
        var p = list
        while let i = p?.pointee {
            p = i.ifa_next
            let flags = Int32(i.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_MULTICAST != 0, flags & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
                  let a = i.ifa_addr, a.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let address = a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            out.append((String(cString: i.ifa_name), address))
        }
        return out
    }

    /// Descrição do aparelho → nome + endereço da app do YouTube (+ screenId, se a app estiver aberta)
    private static func describe(location: String) async -> CastScreen? {
        guard let url = URL(string: location), LocalDevice.isAllowed(url) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 3)
        req.setValue("Lumen/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await LocalDevice.data(for: req),
              let http = resp as? HTTPURLResponse,
              let appBase = http.value(forHTTPHeaderField: "Application-URL") else { return nil }
        let xml = String(data: data, encoding: .utf8) ?? ""
        let name = tag("friendlyName", in: xml) ?? url.host() ?? "TV"
        let appURL = (appBase.hasSuffix("/") ? appBase : appBase + "/") + "YouTube"
        guard let app = await youtubeApp(appURL) else {   // sem app do YouTube: não interessa
            TVLog.write("procura: \(name) não deu acesso à app do YouTube"); return nil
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
                      let (d, r) = try? await URLSession.shared.data(for: appRequest(u, timeout: 3)) else {
                    out.append("   \(name): sem resposta"); continue
                }
                let body = String(data: d, encoding: .utf8) ?? ""
                out.append("   \(name): HTTP \((r as? HTTPURLResponse)?.statusCode ?? 0) · estado=\(tag("state", in: body) ?? "-") · screenId=\(tag("screenId", in: body) != nil) · \(body.replacingOccurrences(of: "\n", with: " ").prefix(160))")
            }
        }
        return out
    }

    /// Pedido à app do YouTube na TV. O Origin é obrigatório em algumas (LG webOS): sem ele respondem 403,
    /// como se não tivessem a app.
    static func appRequest(_ url: URL, timeout: TimeInterval) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        return req
    }

    /// Estado da app do YouTube na TV (404 = não tem a app)
    static func youtubeApp(_ appURL: String) async -> (running: Bool, screenId: String?)? {
        guard let u = URL(string: appURL),
              let (data, resp) = try? await LocalDevice.data(for: appRequest(u, timeout: 3)),
              let code = (resp as? HTTPURLResponse)?.statusCode else { return nil }
        guard code == 200 else { TVLog.write("app do YouTube na TV: HTTP \(code)"); return nil }
        let xml = String(data: data, encoding: .utf8) ?? ""
        return (tag("state", in: xml) == "running", tag("screenId", in: xml))
    }

    /// Abre a app do YouTube na TV (DIAL "launch"); depois de abrir, a TV passa a ter screenId
    static func launchYouTube(_ appURL: String) async -> Bool {
        guard let u = URL(string: appURL) else { return false }
        var req = appRequest(u, timeout: 5)
        req.httpMethod = "POST"
        req.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data()
        guard let (_, resp) = try? await LocalDevice.data(for: req),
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

/// Uma sessão de comando com uma TV: liga-se, manda comandos e ouve o que a TV diz.
/// Ouvir é também o que mantém a ligação viva: sem isso o YouTube fechava-a ao fim de ~2 minutos.
actor LoungeSession {
    let screen: CastScreen
    private var token: String
    private let deviceId = UUID().uuidString
    private var sid: String?
    private var gsession: String?
    private var rid = Int.random(in: 10_000...80_000)
    private var ofs = 0
    private var lastId = 0
    private var closed = false
    private var waiting: [Command] = []
    private var sending = false
    private var connecting: Task<Bool, Never>?
    private var listener: Task<Void, Never>?
    private var stream: URLSessionTask?   // a resposta que se está a ouvir
    private let onMessages: @Sendable ([LoungeMessage]) async -> Void
    private let onLost: @Sendable () async -> Void
    private let bind = LoungeAPI.base + "/bc/bind"

    init(screen: CastScreen, token: String, onMessages: @escaping @Sendable ([LoungeMessage]) async -> Void,
         onLost: @escaping @Sendable () async -> Void) {
        self.screen = screen
        self.token = token
        self.onMessages = onMessages
        self.onLost = onLost
    }

    // MARK: Ligar

    /// Uma ligação de cada vez (um comando e a escuta podem dar pela quebra ao mesmo tempo)
    func connect() async -> Bool {
        if let c = connecting { return await c.value }
        let t = Task { await open() }
        connecting = t
        defer { connecting = nil }
        return await t.value
    }

    /// Liga como "comando" (a TV pode mostrar que um aparelho se ligou)
    private func open() async -> Bool {
        sid = nil; gsession = nil; ofs = 0; lastId = 0
        let body = ["device": "REMOTE_CONTROL", "id": deviceId, "name": "Lumen (Mac)", "mdx-version": "3",
                    "pairing_type": "cast", "app": "android-phone-13.14.55", "count": "0"]
        var (code, text) = await post(params: postParams(), body: body)
        if code == 401 || code == 403, let id = screen.screenId, let fresh = await LoungeAPI.loungeToken(screenId: id) {
            token = fresh   // a senha da TV dura cerca de duas semanas
            (code, text) = await post(params: postParams(), body: body)
        }
        guard !closed, let text else { TVLog.write("ligar: o YouTube recusou a ligação"); return false }
        let first = LoungeStream.parse(text)
        sid = first.first { $0.name == "c" }?.args.first as? String
        gsession = first.first { $0.name == "S" }?.args.first as? String
        lastId = first.map(\.id).max() ?? 0
        TVLog.write("ligar: sessão \(sid != nil ? "aberta" : "sem SID")")
        if sid != nil { await onMessages(first) }
        return sid != nil
    }

    // MARK: Ouvir a TV

    func listen() {
        guard listener == nil, !closed else { return }
        listener = Task { await listenLoop() }
    }

    private func listenLoop() async {
        var failures = 0
        while !closed, !Task.isCancelled {
            if failures > 0 {
                if failures > 7 { TVLog.write("ouvir: desisti"); if !closed { await onLost() }; return }
                try? await Task.sleep(for: .seconds(min(15, 1 << (failures - 1))))
                if closed || Task.isCancelled { return }
            }
            if sid == nil, !(await connect()) { failures += 1; continue }
            let current = sid, began = Date()
            var params = baseParams()   // sem gastar um número: ver postParams
            params["RID"] = "rpc"; params["SID"] = current; params["gsessionid"] = gsession
            params["AID"] = String(lastId); params["CI"] = "0"; params["TYPE"] = "xmlhttp"
            guard let u = url(params) else { return }
            var req = URLRequest(url: u, timeoutInterval: 90)   // sem nada durante 90 s: volta a perguntar
            req.setValue(token, forHTTPHeaderField: "X-YouTube-LoungeId-Token")
            do {
                let (bytes, resp) = try await SessionRequests.session.bytes(for: req)
                stream = bytes.task
                if sid != current { bytes.task.cancel(); continue }
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                    TVLog.write("ouvir: HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0), a ligar de novo")
                    if sid == current { sid = nil }
                    failures += 1; continue
                }
                var stream = LoungeStream()
                for try await b in bytes {
                    let news = stream.feed(b).filter { $0.id > lastId }
                    if stream.tooLong { bytes.task.cancel(); throw URLError(.dataLengthExceedsMaximum) }
                    guard sid == current, let last = news.last else { continue }
                    lastId = last.id; failures = 0
                    await onMessages(news)
                }
                // o YouTube fecha a resposta de vez em quando: é normal, volta-se a pedir
                failures = Date().timeIntervalSince(began) < 1 ? failures + 1 : 0
            } catch {
                if closed || Task.isCancelled { return }
                if sid != current { continue }   // um comando ligou de novo: ouve-se já a sessão nova
                if (error as? URLError)?.code != .timedOut { failures += 1 }
            }
        }
    }

    // MARK: Comandos

    private struct Command {
        let action: String, args: [String: String]
        let done: CheckedContinuation<Bool, Never>
    }

    /// Comandos à espera que um destes torna inúteis: ao carregar cinco vezes em avançar, só interessa o destino.
    static func replaced(by action: String) -> Set<String> {
        switch action {
        case "play", "pause": ["play", "pause"]
        case "seekTo", "setVolume": [action]
        case "setPlaylist": ["setPlaylist", "seekTo", "play", "pause", "skipAd"]
        default: []
        }
    }

    /// Manda um comando (setPlaylist, play, pause, seekTo, setVolume…). Segue um pedido de cada vez;
    /// o que se carregar entretanto vai todo junto no seguinte.
    @discardableResult
    func send(_ action: String, _ args: [String: String] = [:]) async -> Bool {
        guard !closed else { return false }
        return await withCheckedContinuation { done in
            let old = Self.replaced(by: action)
            for c in waiting where old.contains(c.action) { c.done.resume(returning: true) }
            waiting.removeAll { old.contains($0.action) }
            waiting.append(Command(action: action, args: args, done: done))
            guard !sending else { return }
            sending = true
            Task { await flush() }
        }
    }

    private func flush() async {
        while !waiting.isEmpty {
            let batch = waiting
            waiting = []
            let ok = closed ? false : await deliver(batch)
            for c in batch { c.done.resume(returning: ok) }
        }
        sending = false
    }

    private func deliver(_ batch: [Command]) async -> Bool {
        let names = batch.map(\.action).joined(separator: "+"), began = Date()
        for attempt in 0..<2 {
            if sid == nil, !(await connect()) { return false }
            let current = sid
            var body = ["count": String(batch.count), "ofs": String(ofs)]
            for (i, c) in batch.enumerated() {
                body["req\(i)__sc"] = c.action
                for (k, v) in c.args { body["req\(i)_" + k] = v }
            }
            ofs += batch.count
            var params = postParams()
            params["SID"] = current; params["gsessionid"] = gsession; params["AID"] = String(lastId)
            if await post(params: params, body: body).text != nil {
                TVLog.write("comando \(names): ok em \(Int(Date().timeIntervalSince(began) * 1000)) ms"); return true
            }
            TVLog.write("comando \(names): falhou\(attempt == 0 ? ", a ligar de novo" : "")")
            if closed { return false }
            if sid == current {   // a sessão pode ter expirado: liga de novo e tenta uma vez
                sid = nil
                stream?.cancel()   // senão ficava-se até 90 s a ouvir a sessão morta, sem saber da TV
            }
        }
        return false
    }

    /// Toca o primeiro vídeo a partir deste tempo; os outros ficam a seguir, na própria TV
    func play(_ ids: [String], at seconds: Double) async -> Bool {
        await send("setPlaylist", ["videoId": ids.first ?? "", "videoIds": ids.joined(separator: ","), "currentIndex": "0",
                                   "currentTime": String(Int(seconds)), "listId": "", "audioOnly": "false",
                                   "params": "", "playerParams": ""])
    }

    func disconnect() async {
        guard !closed else { return }
        closed = true
        listener?.cancel(); listener = nil
        guard sid != nil else { return }
        var params = postParams()
        params["TYPE"] = "terminate"; params["SID"] = sid; params["gsessionid"] = gsession
        _ = await post(params: params, body: ["ui": ""])
        sid = nil
    }

    // MARK: Rede

    private func baseParams() -> [String: String] { ["VER": "8", "CVER": "1", "loungeIdToken": token] }

    /// Os pedidos que mandam alguma coisa são numerados e não pode faltar nenhum: com um salto, o YouTube guarda
    /// o comando à espera do que falta e a seguir fecha a sessão (RID_OUTSIDE_WINDOW).
    private func postParams() -> [String: String] {
        rid += 1
        return baseParams().merging(["RID": String(rid)]) { $1 }
    }

    private func url(_ params: [String: String]) -> URL? {
        var c = URLComponents(string: bind)
        c?.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c?.url
    }

    private func post(params: [String: String], body: [String: String]) async -> (code: Int, text: String?) {
        guard let u = url(params) else { return (0, nil) }
        var req = URLRequest(url: u, timeoutInterval: 10)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(token, forHTTPHeaderField: "X-YouTube-LoungeId-Token")
        req.httpBody = LoungeAPI.form(body).data(using: .utf8)
        guard let (data, resp) = try? await SessionRequests.data(for: req),
              let code = (resp as? HTTPURLResponse)?.statusCode else { TVLog.write("rede: sem resposta do YouTube"); return (0, nil) }
        guard (200..<300).contains(code) else { TVLog.write("rede: HTTP \(code)"); return (code, nil) }
        return (code, String(data: data, encoding: .utf8) ?? "")
    }
}
