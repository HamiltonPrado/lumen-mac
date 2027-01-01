import Foundation

/// Enquanto se vê na TV: saltar as partes do SponsorBlock e parar à hora do temporizador.
/// Ela só avisa quando algo muda, por isso é o Mac que segue o tempo.
extension Browser {
    func watchTV(_ on: Bool) {
        tv.watchTask?.cancel(); tv.watchTask = nil
        tv.keys.stop()
        guard on else { tv.activity = nil; return }
        tv.keys.start(self)
        tv.watchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled else { return }
                self.watchTVStep()
            }
        }
    }

    private func watchTVStep() {
        keepAwakeForTV()
        loadTVSegments()
        skipTVSegmentIfNeeded()
        checkSleepTimer()
        stopTVAtEndIfAsked()
        if tv.sleepLabel != sleepTimerLabel { tv.sleepLabel = sleepTimerLabel }
        tv.keys.update(tv.video, tv.state)
    }

    /// Sem isto o macOS abranda a app em segundo plano, e um Mac adormecido não parava a TV à hora marcada
    private func keepAwakeForTV() {
        let timer = sleepTimerEnd != nil || sleepAtEndOfVideo
        guard tv.activity?.timer != timer else { return }
        tv.activity = TVActivity(timer: timer)
    }

    // MARK: Patrocínios

    private func loadTVSegments() {
        guard let id = tv.video?.id, tv.segmentsFor != id, Self.isVideoId(id),
              TestMode.defaults.bool(forKey: Pref.sponsorBlock) else { return }
        tv.segmentsFor = id
        Task {
            let found = await SponsorBlock.segments(videoId: id)
            if tv.video?.id == id { tv.segments = found }
        }
    }

    private func skipTVSegmentIfNeeded() {
        guard tv.state.status == .playing, tv.expected == nil, tv.state.videoId == tv.video?.id, tv.state.duration > 0,
              let s = SponsorBlock.toSkip(at: castTime, in: tv.segments, skipped: tv.skipped) else { return }
        tv.skipped.insert(s.id)
        castSeek(to: s.end)
        showToast(L("%@ saltado", s.category.short))
        TVLog.write("TV: saltei \(s.category.rawValue) \(Int(s.start))→\(Int(s.end)) s")
    }

    // MARK: Temporizador

    /// Com uma lista, a TV passa sozinha ao seguinte e nunca diz que o vídeo acabou: pára-se um instante antes
    private func stopTVAtEndIfAsked() {
        guard sleepAtEndOfVideo, tv.state.status == .playing, tv.expected == nil, tv.state.duration > 0,
              castTime >= tv.state.duration - 2 * max(1, tv.state.rate), sleepStopsAtEnd() else { return }
        tv.endedId = tv.video?.id   // se ela ainda disser que acabou, não se passa ao seguinte
        castTogglePlay()
    }
}

/// Mantém o Mac atento enquanto existe; com o temporizador ligado, também não o deixa adormecer sozinho
final class TVActivity {
    let timer: Bool
    private let token: NSObjectProtocol
    init(timer: Bool) {
        self.timer = timer
        token = ProcessInfo.processInfo.beginActivity(options: timer ? .userInitiated : .userInitiatedAllowingIdleSystemSleep,
                                                      reason: "A comandar a TV")
    }
    deinit { ProcessInfo.processInfo.endActivity(token) }
}
