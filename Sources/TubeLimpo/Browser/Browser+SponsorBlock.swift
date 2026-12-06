import SwiftUI

/// Saltar patrocínios e outras partes marcadas no SponsorBlock.
extension Browser {
    func loadSegments(for id: String) {
        skippedSegments = []
        guard UserDefaults.standard.bool(forKey: Pref.sponsorBlock) else { return }
        Task {
            let segs = await SponsorBlock.segments(videoId: id)
            guard lightVideo?.id == id else { return }
            withAnimation(.smooth(duration: 0.3)) { player.segments = segs }
            TestMode.log("SB \(id): " + segs.map { "\($0.category.rawValue) \(Int($0.start))–\(Int($0.end))" }.joined(separator: ", "))
        }
    }

    /// Chamado a cada atualização do leitor (≈4×/s): dentro de uma parte ligada, salta para o fim dela.
    func skipSegmentIfNeeded() {
        guard !player.segments.isEmpty, !player.live, !player.scrubbing, !player.paused, player.duration > 0 else { return }
        let t = player.time
        guard let s = player.segments.first(where: {
            t >= $0.start && t < $0.end - 0.4 && !skippedSegments.contains($0.id) && $0.category.enabled
        }) else { return }
        skippedSegments.insert(s.id)
        seek(to: min(s.end, player.duration))
        showToast(L("%@ saltado", String(describing: s.category.short)))
        TestMode.log("SB saltei \(s.category.rawValue) \(Int(s.start))→\(Int(s.end))")
    }
}
