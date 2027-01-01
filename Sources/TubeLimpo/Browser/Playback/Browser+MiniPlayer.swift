import SwiftUI

/// Mini-leitor: o vídeo continua num canto enquanto se anda pela app.
extension Browser {
    /// Ao sair do ecrã de vídeo: se houver vídeo, passa para o mini-leitor (em vez de o parar).
    func enterMiniIfWatching() -> Bool {
        if isCastingYouTube {   // o vídeo está na TV: em vez de um mini-leitor parado, a barra "a ver na TV"
            if let v = lightVideo, v.id == tv.video?.id { tv.video = v }
            miniPlayer = false
            return false
        }
        guard lightVideo != nil, !player.ended, TestMode.defaults.bool(forKey: Pref.miniPlayer) else { return false }
        if !miniPlayer { withAnimation(.smooth(duration: 0.35)) { miniPlayer = true } }
        return true
    }

    /// Volta ao ecrã de vídeo a partir do mini-leitor.
    func expandMini() {
        guard let v = lightVideo else { return }
        let from = leavingPlace()
        defer { recordMove(from: from) }
        origin = nativePage
        withAnimation(.smooth(duration: 0.35)) { showingHome = false; nativePage = nil; miniPlayer = false }
        title = v.title
    }

    /// Fecha o mini-leitor: pára o vídeo e liberta a memória.
    func closeMini() {
        withAnimation(.smooth(duration: 0.25)) { lightVideo = nil; miniPlayer = false }
        webView.load(URLRequest(url: URL(string: "about:blank")!))
        releaseWebMemory()
    }
}
