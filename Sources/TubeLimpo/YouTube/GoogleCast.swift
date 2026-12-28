import Foundation
import Network

/// Android TV, Google TV e Chromecast: não respondem à procura das outras TVs (DIAL). Anunciam-se na rede como
/// "googlecast", e é por aí que se abre o YouTube e se sabe o screenId. Depois comanda-se como qualquer outra TV.
enum GoogleCast {
    static let bonjourType = "_googlecast._tcp"
    static let youtubeApp = "233637DE"

    /// Aparelhos Google Cast com ecrã na rede (as colunas e os grupos de som ficam de fora). Só ouve, não se liga a nenhum.
    static func scan(seconds: Double = 4) async -> [CastScreen] {
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: bonjourType, domain: nil), using: NWParameters())
        browser.stateUpdateHandler = { if case .waiting(let e) = $0 { TVLog.write("procura Google Cast: à espera (\(e))") } }
        browser.start(queue: .global(qos: .userInitiated))
        try? await Task.sleep(for: .seconds(seconds))
        let results = browser.browseResults
        browser.cancel()
        var out: [CastScreen] = []
        for r in results {
            guard case .service(let service, _, _, _) = r.endpoint, case .bonjour(let txt) = r.metadata,
                  let s = screen(service: service, txt: txt.dictionary), !out.contains(where: { $0.id == s.id }) else { continue }
            out.append(s)
        }
        TVLog.write("procura: \(results.count) aparelho(s) Google Cast, \(out.count) com ecrã")
        return out.sorted { $0.name < $1.name }
    }

    /// Do anúncio na rede: "fn" é o nome dado pela pessoa, "ca" o que o aparelho sabe fazer (bit 0 = vídeo)
    static func screen(service: String, txt: [String: String]) -> CastScreen? {
        if let ca = txt["ca"].flatMap({ Int($0) }), ca & 1 == 0 { return nil }
        let name = [txt["fn"], txt["md"]].compactMap { $0 }.first { !$0.isEmpty } ?? "TV"
        return CastScreen(name: name, screenId: nil, appURL: nil, castService: service)
    }

    /// Abre o YouTube no aparelho (se ainda não estiver) e devolve o screenId. A ligação vem junta:
    /// fecha-se só depois de o vídeo seguir, para a app não ficar sem ninguém a meio.
    static func openYouTube(service: String, timeout: Double = 25) async -> (screenId: String, channel: CastChannel)? {
        let channel = CastChannel(service: service)
        let limit = Task { try await Task.sleep(for: .seconds(timeout)); channel.close() }
        defer { limit.cancel() }
        guard let id = await channel.youtubeScreenId() else { channel.close(); return nil }
        return (id, channel)
    }
}

/// Mensagem do Google Cast (protobuf com 6 campos, escrito à mão para não trazer uma biblioteca)
struct CastMessage: Equatable {
    var source = "sender-0"
    var destination = "receiver-0"
    var namespace: String
    var payload: String

    static let maxSize = 1 << 20

    /// Com o tamanho à frente (4 bytes), como vai na rede
    var framed: Data {
        var body = Data([0x08, 0])   // 1: versão do protocolo
        for (field, text) in [(2, source), (3, destination), (4, namespace)] { Self.put(field, text, in: &body) }
        body.append(contentsOf: [0x28, 0])   // 5: o conteúdo é texto
        Self.put(6, payload, in: &body)
        return withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body
    }

    init(source: String = "sender-0", destination: String = "receiver-0", namespace: String, payload: String) {
        self.source = source; self.destination = destination; self.namespace = namespace; self.payload = payload
    }

    /// Lê uma mensagem (sem o tamanho). Vem da rede: tudo o que não bata certo dá nil.
    init?(body: Data) {
        let b = [UInt8](body)
        var i = 0, text: [Int: String] = [:]
        while i < b.count {
            guard let key = Self.varint(b, &i) else { return nil }
            switch key & 7 {
            case 0: guard Self.varint(b, &i) != nil else { return nil }
            case 1: i += 8
            case 5: i += 4
            case 2:
                guard let n = Self.varint(b, &i), n <= UInt64(b.count - i) else { return nil }
                text[Int(truncatingIfNeeded: key >> 3)] = String(bytes: b[i..<(i + Int(n))], encoding: .utf8)
                i += Int(n)
            default: return nil
            }
            guard i <= b.count else { return nil }
        }
        guard let ns = text[4] else { return nil }
        self.init(source: text[2] ?? "", destination: text[3] ?? "", namespace: ns, payload: text[6] ?? "")
    }

    private static func put(_ field: Int, _ text: String, in d: inout Data) {
        d.append(UInt8(field << 3 | 2))
        var n = text.utf8.count
        while n > 127 { d.append(UInt8(n & 127 | 128)); n >>= 7 }
        d.append(UInt8(n))
        d.append(contentsOf: text.utf8)
    }

    private static func varint(_ b: [UInt8], _ i: inout Int) -> UInt64? {
        var v: UInt64 = 0, shift: UInt64 = 0
        while i < b.count, shift < 64 {
            let c = b[i]; i += 1
            v |= UInt64(c & 127) << shift
            if c < 128 { return v }
            shift += 7
        }
        return nil
    }
}

/// Ligação a um aparelho Google Cast, só para abrir o YouTube e perguntar o screenId.
actor CastChannel {
    private static let connectionNS = "urn:x-cast:com.google.cast.tp.connection"
    private static let heartbeatNS = "urn:x-cast:com.google.cast.tp.heartbeat"
    private static let receiverNS = "urn:x-cast:com.google.cast.receiver"
    private static let youtubeNS = "urn:x-cast:com.google.youtube.mdx"

    private nonisolated let conn: NWConnection
    private nonisolated let queue = DispatchQueue(label: "lumen.googlecast")
    private var transport: String?   // a app do YouTube já aberta no aparelho

    init(service: String) {
        let tls = NWProtocolTLS.Options()
        // os aparelhos usam um certificado feito por eles, que nenhuma autoridade assina: aceita-se
        // (como todos os comandos Google Cast). Por aqui não passa nada da conta.
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, done in done(true) }, queue)
        conn = NWConnection(to: .service(name: service, type: GoogleCast.bonjourType, domain: "local.", interface: nil),
                            using: NWParameters(tls: tls))
    }

    nonisolated func close() { conn.cancel() }

    func youtubeScreenId() async -> String? {
        guard await ready() else { TVLog.write("Google Cast: o aparelho não respondeu"); return nil }
        send(Self.connectionNS, ["type": "CONNECT", "origin": [String: Any]()])
        send(Self.receiverNS, ["type": "GET_STATUS", "requestId": 1])
        // logo a seguir a abrir, o YouTube pode ainda não responder: insiste-se
        let asking = Task { while !Task.isCancelled { try await Task.sleep(for: .seconds(2)); askScreen() } }
        defer { asking.cancel() }
        var launched = false
        while let m = await next() {
            guard let o = try? JSONSerialization.jsonObject(with: Data(m.payload.utf8)) as? [String: Any] else { continue }
            switch (m.namespace, o["type"] as? String) {
            case (Self.heartbeatNS, "PING"):
                send(Self.heartbeatNS, ["type": "PONG"], to: m.source)
            case (Self.receiverNS, "RECEIVER_STATUS"):
                let apps = (o["status"] as? [String: Any])?["applications"] as? [[String: Any]] ?? []
                if let id = apps.first(where: { $0["appId"] as? String == GoogleCast.youtubeApp })?["transportId"] as? String {
                    guard id != transport else { continue }
                    transport = id
                    send(Self.connectionNS, ["type": "CONNECT", "origin": [String: Any]()], to: id)
                    askScreen()
                } else if !launched {
                    launched = true
                    TVLog.write("Google Cast: a abrir o YouTube")
                    send(Self.receiverNS, ["type": "LAUNCH", "requestId": 2, "appId": GoogleCast.youtubeApp])
                }
            case (Self.receiverNS, "LAUNCH_ERROR"):
                TVLog.write("Google Cast: o aparelho não abriu o YouTube"); return nil
            case (Self.youtubeNS, "mdxSessionStatus"):
                if let id = (o["data"] as? [String: Any])?["screenId"] as? String, !id.isEmpty {
                    TVLog.write("Google Cast: YouTube pronto"); return id
                }
            default: break
            }
        }
        TVLog.write("Google Cast: a ligação fechou-se sem resposta do YouTube")
        return nil
    }

    private func askScreen() {
        if let transport { send(Self.youtubeNS, ["type": "getMdxSessionStatus"], to: transport) }
    }

    // MARK: Rede

    /// Uma TV guardada que está desligada não chega a responder: 6 s chegam
    private func ready() async -> Bool {
        let c = conn
        let limit = Task { try await Task.sleep(for: .seconds(6)); c.cancel() }
        defer { limit.cancel() }
        return await withCheckedContinuation { done in
            // corre sempre na mesma fila: só se responde uma vez
            c.stateUpdateHandler = { s in
                switch s {
                case .ready: c.stateUpdateHandler = nil; done.resume(returning: true)
                case .failed, .cancelled: c.stateUpdateHandler = nil; done.resume(returning: false)
                default: break
                }
            }
            c.start(queue: queue)
        }
    }

    private func send(_ namespace: String, _ payload: [String: Any], to destination: String = "receiver-0") {
        guard let d = try? JSONSerialization.data(withJSONObject: payload) else { return }
        let m = CastMessage(destination: destination, namespace: namespace, payload: String(decoding: d, as: UTF8.self))
        conn.send(content: m.framed, completion: .contentProcessed { _ in })
    }

    /// A mensagem seguinte com texto (nil = a ligação acabou)
    private func next() async -> CastMessage? {
        while let head = await read(4) {
            let n = head.reduce(0) { $0 << 8 | Int($1) }
            guard n > 0, n <= CastMessage.maxSize, let body = await read(n) else { return nil }
            if let m = CastMessage(body: body) { return m }
        }
        return nil
    }

    private func read(_ n: Int) async -> Data? {
        await withCheckedContinuation { done in
            conn.receive(minimumIncompleteLength: n, maximumLength: n) { d, _, _, _ in
                done.resume(returning: d?.count == n ? d : nil)
            }
        }
    }
}
