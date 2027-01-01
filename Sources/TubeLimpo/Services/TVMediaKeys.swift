import MediaPlayer

/// Teclas ⏯ ⏮ ⏭ (e a Central de Controlo) enquanto se vê na TV. No resto do tempo quem trata delas é o WebKit, com o vídeo do Mac.
/// O macOS entrega-as a quem diz estar a tocar: por isso se anuncia o vídeo da TV.
@MainActor
final class TVMediaKeys {
    enum Key { case play, pause, toggle, next, previous }

    private weak var browser: Browser?
    private var targets: [(MPRemoteCommand, Any)] = []
    private var shown: (id: String, title: String, paused: Bool, duration: Double, rate: Double, at: Double, when: Date)?

    func start(_ b: Browser) {
        // nos testes não se tiram as teclas ao que a pessoa está a ouvir
        guard targets.isEmpty, !TestMode.isOn || TestMode.flag("MEDIAKEYS") else { return }
        browser = b
        let c = MPRemoteCommandCenter.shared()
        for (command, key) in [(c.playCommand, Key.play), (c.pauseCommand, .pause), (c.togglePlayPauseCommand, .toggle),
                               (c.nextTrackCommand, .next), (c.previousTrackCommand, .previous)] {
            targets.append((command, command.addTarget { [weak self] _ in
                Task { @MainActor in self?.browser?.tvMediaKey(key) }
                return .success
            }))
        }
    }

    func stop() {
        guard !targets.isEmpty else { return }
        for (command, target) in targets { command.removeTarget(target) }
        targets = []; shown = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    /// Só se escreve quando muda alguma coisa: entre avisos, o macOS conta o tempo sozinho
    func update(_ v: Video?, _ s: TVState) {
        guard !targets.isEmpty, let v else { return }
        let now = Date(), t = s.time(), paused = s.paused
        if let o = shown, o.id == v.id, o.title == v.title, o.paused == paused, o.duration == s.duration, o.rate == s.rate {
            let expected = o.at + (paused ? 0 : now.timeIntervalSince(o.when) * s.rate)
            if abs(expected - t) < 3 { return }
        }
        shown = (v.id, v.title, paused, s.duration, s.rate, t, now)
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle: v.title.isEmpty ? L("Vídeo na TV") : v.title,
            MPMediaItemPropertyArtist: v.channel,
            MPMediaItemPropertyPlaybackDuration: s.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: t,
            MPNowPlayingInfoPropertyPlaybackRate: paused ? 0 : s.rate,
        ]
        center.playbackState = paused ? .paused : .playing
    }
}

extension Browser {
    func tvMediaKey(_ k: TVMediaKeys.Key) {
        guard isCastingYouTube else { return }
        switch k {
        case .play: if tv.state.paused { castTogglePlay() }
        case .pause: if !tv.state.paused { castTogglePlay() }
        case .toggle: castTogglePlay()
        case .next: castNext()
        case .previous: castPrevious()
        }
    }
}
