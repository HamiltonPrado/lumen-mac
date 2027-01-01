import AppKit

/// Ferramentas do leitor: saltar com os números, velocidade no teclado, imagem a imagem,
/// repetir um troço (A-B) e guardar a imagem que está no ecrã.
extension Browser {
    static let rates: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    /// 0–9: salta para 0 %, 10 % … 90 % do vídeo
    func seek(tenths n: Int) {
        if player.live, !isCastingYouTube, (0...9).contains(n) { seekLive(behind: player.liveWindow * (1 - Double(n) / 10)); return }
        let duration = isCastingYouTube ? tv.state.duration : player.duration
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
        if isCastingYouTube {
            if let r = d > 0 ? Self.rates.first(where: { $0 > tv.state.rate }) : Self.rates.last(where: { $0 < tv.state.rate }) { castRate(r) }
            return
        }
        guard !player.live else { return }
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
