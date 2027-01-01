import Foundation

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
        case "seekTo", "setVolume", "setPlaybackSpeed", "setSubtitlesTrack", "setAudioTrack": [action]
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
