import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Ferramentas do leitor: saltar com os números, velocidade no teclado, imagem a imagem,
/// repetir um troço (A-B) e guardar a imagem que está no ecrã.
extension Browser {
    static let rates: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    /// 0–9: salta para 0 %, 10 % … 90 % do vídeo
    func seek(tenths n: Int) {
        if player.live, !isCastingYouTube, (0...9).contains(n) { seekLive(behind: player.liveWindow * (1 - Double(n) / 10)); return }
        let duration = isCastingYouTube ? castState.duration : player.duration
        guard !player.live, duration > 0, (0...9).contains(n) else { return }
        let t = duration * Double(n) / 10
        if isCastingYouTube { castSeek(to: t) } else { seek(to: t) }
    }

    /// Salta para um momento, no Mac ou na TV (capítulos, tempos na descrição e nos comentários)
    func jump(to t: Double) {
        if isCastingYouTube { castSeek(to: t) } else if !player.live { seek(to: t); playerCommand("play") }
    }

    /// < e >: velocidade anterior / seguinte
    func stepRate(_ d: Int) {
        guard !player.live, !isCastingYouTube else { return }
        let now = Self.rates.enumerated().min { abs($0.element - player.rate) < abs($1.element - player.rate) }?.offset ?? 2
        let r = Self.rates[min(max(0, now + d), Self.rates.count - 1)]
        if r != player.rate { setRate(r) }
        showToast(L("Velocidade: %@×", r.formatted()))
    }

    /// , e . com o vídeo em pausa: uma imagem para trás / para a frente
    func stepFrame(_ d: Int) {
        guard player.paused, !player.live, !isCastingYouTube else { return }
        playerCommand("step", Double(d))
    }

    // MARK: - Repetir um troço (A-B)

    /// R: marca o início, depois o fim, e à terceira desliga
    func cycleLoopSection() {
        guard !player.live, !isCastingYouTube else { return }
        if player.loopStart == nil { markLoopStart() }
        else if player.loopEnd == nil { markLoopEnd() }
        else { clearLoopSection() }
    }

    func markLoopStart() {
        player.loopStart = player.time
        if let e = player.loopEnd, e < player.time + 1 { player.loopEnd = nil }
        showToast(player.loopEnd == nil ? L("Início em %@ · R no fim do troço", PlayerState.clock(player.time)) : loopLabel)
    }

    func markLoopEnd() {
        guard let a = player.loopStart else { return }
        guard player.time >= a + 1 else { showToast(L("O fim tem de ficar depois do início")); return }
        player.loopEnd = player.time
        showToast(loopLabel)
        seek(to: a)
    }

    func clearLoopSection() {
        player.loopStart = nil; player.loopEnd = nil
        showToast(L("Troço desligado"))
    }

    private var loopLabel: String { L("A repetir %@", player.loopRange ?? "") }

    /// Chamado a cada relatório do leitor (4×/s): no fim do troço volta ao início
    func repeatSectionIfNeeded() {
        guard let a = player.loopStart, let b = player.loopEnd, !player.scrubbing, !isCastingYouTube,
              player.time >= b || player.ended, Date() >= loopHeldUntil else { return }
        guard !player.paused || player.ended else { return }   // em pausa pode-se procurar fora do troço
        loopHeldUntil = Date().addingTimeInterval(0.8)         // os relatórios antigos ainda trazem o tempo do fim
        let wasEnded = player.ended
        player.ended = false
        seek(to: a)
        if wasEnded { playerCommand("play") }
    }

    // MARK: - Imagem deste momento

    /// Copia (ou guarda num ficheiro) a imagem do vídeo, na resolução em que está a tocar e sem os controlos
    func captureFrame(save: Bool) {
        guard let v = lightVideo, let frame = playerFrame else { return }
        let time = player.time
        let js = """
          (() => { const v = document.querySelector('video.html5-main-video') || document.querySelector('video');
            if (!v || !v.videoWidth) return '';
            const c = document.createElement('canvas'); c.width = v.videoWidth; c.height = v.videoHeight;
            try { c.getContext('2d').drawImage(v, 0, 0); return c.toDataURL('image/png'); } catch (_) { return ''; } })()
        """
        webView.evaluateJavaScript(js, in: frame, in: .page) { [weak self] result in
            guard let self else { return }
            guard case .success(let any) = result, let s = any as? String, s.hasPrefix("data:image/png;base64,"),
                  let png = Data(base64Encoded: String(s.dropFirst("data:image/png;base64,".count))),
                  let rep = NSBitmapImageRep(data: png) else {
                self.showToast(L("Não foi possível obter a imagem")); return
            }
            TestMode.log("FRAME \(rep.pixelsWide)x\(rep.pixelsHigh) \(png.count) bytes")
            if TestMode.isOn { self.testFrame = png; return }   // os testes não mexem na área de transferência
            if save { self.savePNG(png, title: v.title, time: time) } else {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setData(png, forType: .png)
                self.showToast(L("Imagem copiada"))
            }
        }
    }

    private func savePNG(_ png: Data, title: String, time: Double) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = Self.frameFileName(title: title, time: time)
        let done: (NSApplication.ModalResponse) -> Void = { [weak self] r in
            guard r == .OK, let url = panel.url else { return }
            do { try png.write(to: url); self?.showToast(L("Imagem guardada")) }
            catch { self?.showToast(L("Não foi possível guardar a imagem")) }
        }
        if let w = webView.window { panel.beginSheetModal(for: w, completionHandler: done) } else { done(panel.runModal()) }
    }

    /// "Título do vídeo 1.23.png", sem caracteres que o Finder não aceita
    nonisolated static func frameFileName(title: String, time: Double) -> String {
        let clean = title.components(separatedBy: CharacterSet(charactersIn: "/:\\\n\r\t").union(.controlCharacters)).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let t = Int(max(0, time)), clock = t >= 3600 ? String(format: "%d.%02d.%02d", t / 3600, t % 3600 / 60, t % 60) : String(format: "%d.%02d", t / 60, t % 60)
        return "\(clean.isEmpty ? "Lumen" : String(clean.prefix(80))) \(clock).png"
    }
}

// MARK: - Links largados ou colados

extension Browser {
    enum DroppedLink: Equatable {
        case video(id: String, list: String?, start: Double?)
        case short(id: String)
        case playlist(String)
        case channel(String)
    }

    /// O primeiro link do YouTube que houver num texto (nil se não houver nenhum)
    nonisolated static func youtubeLink(in text: String) -> DroppedLink? {
        let text = String(text.prefix(4000))
        guard let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for m in det.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let u = m.url, let l = youtubeLink(u) { return l }
        }
        return nil
    }

    nonisolated static func youtubeLink(_ u: URL) -> DroppedLink? {
        guard ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let h = u.host()?.lowercased(),
              h == "youtu.be" || h == "youtube.com" || h.hasSuffix(".youtube.com") else { return nil }
        let items = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let parts = Array(u.pathComponents.dropFirst())
        if case .watch(let id, let list)? = youtubeVideo(u) {
            if h != "youtu.be", parts.first == "shorts" { return .short(id: id) }
            let t = items.first { $0.name == "t" || $0.name == "start" }?.value
            return .video(id: id, list: list, start: t.flatMap(seconds))
        }
        guard h != "youtu.be" else { return nil }
        if parts.first == "playlist", let l = items.first(where: { $0.name == "list" })?.value, isPlaylistId(l) { return .playlist(l) }
        if NativePage.isChannelPath(u.path()), case .channel(let p, _)? = NativePage.forPath(u.path()) { return .channel(p) }
        return nil
    }

    /// "90", "90s", "1m30s", "1h2m3s" → segundos
    nonisolated static func seconds(_ s: String) -> Double? {
        if let n = Double(s) { return n >= 0 && n < PlayerState.maxTime ? n : nil }
        guard let m = s.lowercased().wholeMatch(of: #/(?:(\d{1,3})h)?(?:(\d{1,4})m)?(?:(\d{1,6})s)?/#), !s.isEmpty else { return nil }
        func n(_ x: Substring?) -> Double { x.flatMap { Double($0) } ?? 0 }
        let t = n(m.1) * 3600 + n(m.2) * 60 + n(m.3)
        return t < PlayerState.maxTime ? t : nil
    }

    /// Abre um link largado na janela ou colado com ⌘V
    @discardableResult
    func openDropped(_ text: String) -> Bool {
        guard let link = Self.youtubeLink(in: text) else {
            showToast(L("Isso não é um link do YouTube")); return false
        }
        TestMode.log("DROP \(link)")
        switch link {
        case .video(let id, let list, let start):
            openWatch(id: id, playlistId: list, startAt: start.flatMap { $0 > 0 ? $0 : nil })
        case .short(let id):
            openShorts([Video(id: id, playlistId: nil, title: "", channel: "", meta: "", badge: "Short",
                              thumbnail: URL(string: "https://i.ytimg.com/vi/\(id)/frame0.jpg"), avatar: nil, progress: nil)])
        case .playlist(let l): show(.list(title: L("Playlist"), path: "/playlist?list=" + l))
        case .channel(let p): openChannel(p)
        }
        return true
    }

    /// Largar na janela: aceita um link ou um texto que o contenha
    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        if let p = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) {
            _ = p.loadObject(ofClass: URL.self) { u, _ in
                guard let u else { return }
                Task { @MainActor in self.openDropped(u.absoluteString) }
            }
            return true
        }
        if let p = providers.first(where: { $0.canLoadObject(ofClass: String.self) }) {
            _ = p.loadObject(ofClass: String.self) { s, _ in
                guard let s else { return }
                Task { @MainActor in self.openDropped(s) }
            }
            return true
        }
        return false
    }
}
