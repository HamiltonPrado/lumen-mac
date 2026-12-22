import SwiftUI

/// Sem Internet: um aviso enquanto durar e, quando ela volta, tudo continua sozinho.
extension Browser {
    func connectionChanged(offline lost: Bool) {
        TestMode.log("REDE \(lost ? "caiu" : "voltou") t=\(player.time)")
        withAnimation(.smooth(duration: 0.3)) { offline = lost }
        if lost {
            playWhenOnline = lightVideo != nil && !player.paused && !player.ended
            timeWhenLost = player.time
            return
        }
        showToast(L("Ligação reposta"))
        if home.failed || pages.failed { retryNative() }
        recoverPlayer()
    }

    /// O que tinha falhado sem rede volta a carregar
    private func retryNative() {
        let store = webView.configuration.websiteDataStore
        if showingHome, home.failed { home.load(store: store) }
        else if let p = nativePage, pages.failed { pages.load(p, store: store, force: true) }
    }

    /// O leitor do YouTube às vezes continua sozinho; se passados 3 s não andou, abre-se outra vez no mesmo ponto
    private func recoverPlayer() {
        guard let v = lightVideo, !isCastingYouTube else { return }
        if comments.phase == .failed { comments.load(videoId: v.id, playlistId: queueListId) }
        if actions.state == nil { actions.load(videoId: v.id, store: webView.configuration.websiteDataStore) }
        let place = timeWhenLost, play = playWhenOnline
        let before = player.time
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !self.offline, self.lightVideo?.id == v.id, !self.isCastingYouTube, !self.player.ended else { return }
            let stuck = abs(self.player.time - before) < 0.5
            // sem rede, o YouTube às vezes recua para o último ponto que tinha carregado
            let elsewhere = !self.player.live && abs(self.player.time - place) > 8
            guard !self.player.started || play && (stuck || elsewhere) else { return }
            TestMode.log("REDE leitor parado em \(self.player.time): a abrir em \(place)")
            self.reloadPlayer(at: place)
        }
    }

    /// Sem rede, o que já estava carregado continua a tocar: o ponto a retomar acompanha-o, mas não segue os recuos do YouTube
    func trackTimeOffline() {
        guard offline, player.time > timeWhenLost, player.time - timeWhenLost < 2 else { return }
        timeWhenLost = player.time
    }

    /// Volta a abrir o vídeo atual no mesmo ponto
    func reloadPlayer(at t: Double) {
        guard let v = lightVideo else { return }
        if t > 5, !player.live { pendingResume = t }   // (sem posição, mantém a que ainda estivesse por aplicar)
        captionsApplied = false
        player.qualities = []   // a qualidade volta a ser confirmada
        loadLightPlayer(v.id)
    }
}

/// Aviso no topo da janela enquanto não há rede
struct OfflineBanner: View {
    let watching: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash").foregroundStyle(.orange)
            Text(watching ? "Sem Internet · o vídeo continua quando ela voltar" : "Sem ligação à Internet")
        }
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

extension HomeModel {
    var failed: Bool { if case .failed = phase { true } else { false } }
}

extension PageModel {
    var failed: Bool { if case .failed = phase { true } else { false } }
}
