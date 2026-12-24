import SwiftUI

/// Tempo visto (Estatísticas) e o limite por dia.
extension Browser {
    func countTime(_ v: Video, playing: Bool) {
        guard WatchStats.shared.tick(v, playing: playing) else { return }
        TestMode.log("LIMITE atingido")
        if isCastingYouTube { if !castState.paused { castTogglePlay() } } else if !player.paused { playerCommand("pause") }
        cancelUpcoming()   // não passa ao seguinte sozinho
        AccessibilityNotification.Announcement(L("Chegaste ao limite de hoje")).post()
    }

    /// A TV só avisa quando algo muda: enquanto se vê lá, conta-se de 5 em 5 segundos
    func countTVTime(_ on: Bool) {
        tvTimeTask?.cancel(); tvTimeTask = nil
        guard on else { WatchStats.shared.flush(); return }
        tvTimeTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                TestMode.log("TEMPOTV \(self.castState.status) calada=\(self.castSilent) vídeo=\(self.castVideo?.id ?? "-")")
                if let v = self.castVideo { self.countTime(v, playing: self.castState.status == .playing && !self.castSilent) }
            }
        }
    }
}

/// "Chegaste ao limite de hoje": o vídeo pára, mas continuar está a um clique
struct LimitNotice: View {
    @ObservedObject private var stats = WatchStats.shared
    @EnvironmentObject var browser: Browser

    var body: some View {
        ZStack {
            if stats.limitReached {
                HStack(spacing: 12) {
                    Image(systemName: "hourglass").font(.system(size: 20)).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Chegaste ao limite de hoje").font(.system(size: 13, weight: .semibold))
                        Text(L("Viste %@", WatchStats.text(stats.shown.seconds(on: Date()))))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Button("Mais 15 min") { resume(15 * 60) }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    Button("Ignorar hoje") { resume(nil) }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    Button { stats.dismissLimit() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                        .help("Fechar")
                        .accessibilityLabel("Fechar")
                }
                .fixedSize()
                .padding(10).padding(.horizontal, 6)
                .background(.thickMaterial, in: .capsule)
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityElement(children: .contain)
            }
        }
        .animation(.smooth(duration: 0.25), value: stats.limitReached)
    }

    private func resume(_ more: Double?) {
        stats.moreTime(more)
        if browser.isCastingYouTube ? browser.castState.paused : browser.lightVideo != nil && browser.player.paused { browser.togglePlay() }
    }
}
