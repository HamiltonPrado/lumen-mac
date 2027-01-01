import Darwin
import Foundation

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
