import SwiftUI

/// Tempo visto (Estatísticas) e o limite por dia.
extension Browser {
    func countTime(_ v: Video, playing: Bool) {
        guard WatchStats.shared.tick(v, playing: playing) else { return }
        TestMode.log("LIMITE atingido")
        if isCastingYouTube { if !tv.state.paused { castTogglePlay() } } else if !player.paused { playerCommand("pause") }
        cancelUpcoming()   // não passa ao seguinte sozinho
        AccessibilityNotification.Announcement(L("Chegaste ao limite de hoje")).post()
    }

    /// A TV só avisa quando algo muda: enquanto se vê lá, conta-se de 5 em 5 segundos
    func countTVTime(_ on: Bool) {
        tv.timeTask?.cancel(); tv.timeTask = nil
        guard on else { WatchStats.shared.flush(); return }
        tv.timeTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                TestMode.log("TEMPOTV \(self.tv.state.status) calada=\(self.tv.silent) vídeo=\(self.tv.video?.id ?? "-")")
                if let v = self.tv.video { self.countTime(v, playing: self.tv.state.status == .playing && !self.tv.silent) }
            }
        }
    }
}
