import SwiftUI

/// Temporizador para dormir e velocidade lembrada por canal.
extension Browser {
    // MARK: - Temporizador

    /// Liga o temporizador: daqui a `minutes` minutos, ou no fim do vídeo (nil)
    func setSleepTimer(minutes: Int?) {
        if let minutes {
            sleepTimerEnd = Date().addingTimeInterval(Double(minutes * 60)); sleepAtEndOfVideo = false
            showToast(L("O vídeo pára daqui a %@ min", String(describing: minutes)))
        } else {
            sleepTimerEnd = nil; sleepAtEndOfVideo = true
            showToast(L("O vídeo pára no fim"))
        }
    }

    func cancelSleepTimer() {
        sleepTimerEnd = nil; sleepAtEndOfVideo = false
        showToast(L("Temporizador desligado"))
    }

    /// Texto curto para o menu ("23 min", "fim do vídeo")
    var sleepTimerLabel: String? {
        if sleepAtEndOfVideo { return L("Fim do vídeo") }
        guard let end = sleepTimerEnd else { return nil }
        return "\(max(1, Int(ceil(end.timeIntervalSinceNow / 60)))) min"
    }

    /// Chamado a cada atualização do leitor: chegou a hora → pausa
    func checkSleepTimer() {
        guard let end = sleepTimerEnd, Date() >= end else { return }
        sleepTimerEnd = nil
        dropUpcoming()   // entre dois vídeos: o seguinte começava depois do "Boa noite"
        if isCastingYouTube { if !tv.state.paused { castTogglePlay() } } else if !player.paused { playerCommand("pause") }
        showToast(L("Temporizador: vídeo em pausa. Boa noite"))
    }

    /// A hora passou sem nada aberto: o vídeo que se abre depois não é para parar logo ao começar
    /// (um minuto de folga: entre um vídeo e o seguinte o temporizador ainda conta)
    func dropStaleSleepTimer(now: Date = Date()) {
        guard let end = sleepTimerEnd, now.timeIntervalSince(end) > 60, !isCastingYouTube else { return }
        sleepTimerEnd = nil
    }

    /// No fim do vídeo com "parar no fim": não passa ao seguinte
    func sleepStopsAtEnd() -> Bool {
        guard sleepAtEndOfVideo else { return false }
        sleepAtEndOfVideo = false
        showToast(L("Temporizador: fim do vídeo. Boa noite"))
        return true
    }

    // MARK: - Velocidade por canal

    private static let ratesKey = "channelRates"
    private func channelKey(_ v: Video) -> String? {
        let k = v.channelPath ?? v.channel
        return k.isEmpty ? nil : k
    }

    /// A pessoa mudou a velocidade: fica guardada para este canal (1× apaga)
    func rememberRate(_ r: Double) {
        guard let v = lightVideo, let k = channelKey(v), !player.live else { return }
        var all = TestMode.defaults.dictionary(forKey: Self.ratesKey) as? [String: Double] ?? [:]
        all[k] = r == 1 ? nil : r
        TestMode.defaults.set(all, forKey: Self.ratesKey)
    }

    /// Vídeo novo de um canal com velocidade guardada: aplica-a (uma vez, quando já se sabe o canal)
    func applyChannelRateIfNeeded() {
        guard !channelRateApplied, let v = lightVideo, let k = channelKey(v), player.duration > 0, !player.live else { return }
        channelRateApplied = true
        guard let r = (TestMode.defaults.dictionary(forKey: Self.ratesKey) as? [String: Double])?[k], r != player.rate else { return }
        player.rate = r
        playerCommand("rate", r)
        showToast(L("Velocidade %@× (a deste canal)", String(describing: r.formatted())))
    }
}
