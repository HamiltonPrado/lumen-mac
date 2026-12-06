import AppKit
import SwiftUI

/// Ver na TV: AirPlay (o vídeo vai do Mac para a TV) e, mais à frente, o YouTube da própria TV.
extension Browser {
    /// Abre a lista do macOS com as TVs e colunas AirPlay (tem de correr no frame do vídeo:
    /// o evaluateJavaScript conta como gesto do utilizador, um postMessage não).
    func showAirPlayPicker() {
        let js = "document.querySelector('video')?.webkitShowPlaybackTargetPicker()"
        if let frame = playerFrame { webView.evaluateJavaScript(js, in: frame, in: .page) }
        else { showToast(L("Abre um vídeo para o ver na TV")) }
    }
}

// MARK: - YouTube na TV

extension Browser {
    private static let savedTVsKey = "castScreens"

    /// TVs já usadas (associadas por código ou encontradas com a app aberta)
    var savedTVs: [CastScreen] {
        guard let d = UserDefaults.standard.data(forKey: Self.savedTVsKey),
              let l = try? JSONDecoder().decode([CastScreen].self, from: d) else { return [] }
        return l
    }

    private func remember(_ s: CastScreen) {
        guard s.screenId != nil else { return }
        var l = savedTVs.filter { $0.screenId != s.screenId }
        l.insert(s, at: 0)
        if let d = try? JSONEncoder().encode(Array(l.prefix(8))) { UserDefaults.standard.set(d, forKey: Self.savedTVsKey) }
    }

    /// Mudar o nome de uma TV guardada (o código dá nomes genéricos, como "YouTube on TV")
    func renameTV(_ s: CastScreen) {
        let alert = NSAlert()
        alert.messageText = L("Nome da TV")
        let field = NSTextField(string: s.name)
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: L("Guardar"))
        alert.addButton(withTitle: L("Cancelar"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var r = s; r.name = name
        var l = savedTVs.map { $0.id == s.id ? r : $0 }
        if !l.contains(where: { $0.id == s.id }) { l.insert(r, at: 0) }
        if let d = try? JSONEncoder().encode(l) { UserDefaults.standard.set(d, forKey: Self.savedTVsKey) }
        castTargets = castTargets.map { $0.id == s.id ? r : $0 }
        if castingTo?.id == s.id { castingTo = r }
    }

    func forgetTV(_ s: CastScreen) {
        let l = savedTVs.filter { $0.id != s.id }
        if let d = try? JSONEncoder().encode(l) { UserDefaults.standard.set(d, forKey: Self.savedTVsKey) }
        castTargets.removeAll { $0.id == s.id }
    }

    var isCastingYouTube: Bool { castingTo != nil }

    /// Procura TVs na rede (a primeira vez o macOS pede autorização para a rede local)
    func scanTVs(force: Bool = false) {
        if castTargets.isEmpty { castTargets = savedTVs }
        guard !scanningTV, force || lastTVScan.map({ Date().timeIntervalSince($0) > 30 }) ?? true else { return }
        scanningTV = true
        Task {
            let found = await DIALDiscovery.scan()
            lastTVScan = Date()
            var all = found
            for s in savedTVs where !all.contains(where: { $0.screenId != nil && $0.screenId == s.screenId }) { all.append(s) }
            withAnimation(.smooth(duration: 0.2)) { castTargets = all; scanningTV = false }
            TestMode.log("CAST procura: \(found.count) na rede, \(all.count) no total")
        }
    }

    /// "Associar com código de TV" (Definições do YouTube na TV → Associar com código de TV)
    func pairTV(code: String) async -> Bool {
        guard let (screen, token) = await LoungeAPI.pair(code: code), let id = screen.screenId else { return false }
        castTokens[id] = token
        remember(screen)
        if !castTargets.contains(where: { $0.screenId == id }) { castTargets.insert(screen, at: 0) }
        return true
    }

    /// Manda o vídeo atual para a TV e passa a comandá-la daqui
    func castTo(_ target: CastScreen) {
        guard let v = lightVideo else { showToast(L("Abre um vídeo para o ver na TV")); return }
        castConnecting = target.id
        Task {
            defer { castConnecting = nil }
            var screen = target
            // app do YouTube fechada na TV: abre-a (DIAL) e espera que fique pronta
            if screen.screenId == nil, let app = screen.appURL {
                _ = await DIALDiscovery.launchYouTube(app)
                for _ in 0..<12 {
                    try? await Task.sleep(for: .seconds(1))
                    if let id = await DIALDiscovery.youtubeApp(app)?.screenId { screen.screenId = id; break }
                }
            }
            guard let id = screen.screenId else {
                TVLog.write("enviar: \(screen.name) sem screenId depois de abrir a app")
                showToast(L("A TV não respondeu. Abre a app do YouTube na TV e tenta de novo.")); return
            }
            var token = castTokens[id]
            if token == nil { token = await LoungeAPI.loungeToken(screenId: id); castTokens[id] = token }
            guard let token else { showToast(L("O YouTube não deu acesso a esta TV. Tenta associar com o código.")); return }
            await castSession?.disconnect()
            let session = LoungeSession(screen: screen, token: token)
            let start = player.time > 3 && !player.ended ? player.time : 0
            guard await session.connect() else { showToast(L("%@ não aceitou a ligação. Confirma que a app do YouTube está aberta.", String(describing: screen.name))); return }
            guard await session.play(videoId: v.id, at: start) else { showToast(L("Ligado a %@, mas o vídeo não foi aceite", String(describing: screen.name))); return }
            TVLog.write("enviar: \(screen.name) a tocar \(v.id) desde \(Int(start)) s")
            castSession = session
            remember(screen)
            playerCommand("pause")
            castPosition = start; castClock = Date(); castPaused = false
            withAnimation(.smooth(duration: 0.3)) { castingTo = screen; showCastPanel = false }
            showToast(L("A ver em %@", String(describing: screen.name)))
        }
    }

    /// Posição estimada na TV (a TV não nos diz; conta-se o tempo desde o último comando)
    var castTime: Double { castPaused ? castPosition : castPosition + Date().timeIntervalSince(castClock) }

    func castTogglePlay() {
        guard let s = castSession else { return }
        castPosition = castTime; castClock = Date(); castPaused.toggle()
        let pause = castPaused
        Task { await s.send(pause ? "pause" : "play") }
    }

    func castSeek(by d: Double) {
        guard let s = castSession else { return }
        let t = max(0, castTime + d)
        castPosition = t; castClock = Date()
        Task { await s.send("seekTo", ["newTime": String(Int(t))]) }
    }

    /// Outro vídeo (Seguinte, fila, clicar num cartão) enquanto se vê na TV: vai para a TV
    func castCurrentVideo() {
        guard let s = castSession, let v = lightVideo else { return }
        castPosition = 0; castClock = Date(); castPaused = false
        Task { _ = await s.play(videoId: v.id, at: 0) }
    }

    /// Pára na TV e continua no Mac, no mesmo sítio
    func stopCasting(continueHere: Bool = true) {
        let t = castTime
        let s = castSession
        castSession = nil
        withAnimation(.smooth(duration: 0.3)) { castingTo = nil }
        Task { await s?.send("pause"); await s?.disconnect() }
        if continueHere, lightVideo != nil { seek(to: t); playerCommand("play") }
    }
}
