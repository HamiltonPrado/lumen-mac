import SwiftUI

// MARK: - Só áudio

/// Modo só áudio: a imagem fica tapada pela capa do vídeo e o YouTube manda a qualidade mais baixa,
/// para gastar menos rede e bateria a ouvir música ou podcasts.
extension Browser {
    /// Qualidade mais baixa disponível (a lista vem da melhor para a pior)
    var lowestQuality: String? { player.qualities.last }

    func toggleAudioOnly() {
        withAnimation(.smooth(duration: 0.3)) { audioOnly.toggle() }
        if audioOnly {
            qualityBeforeAudio = player.quality
            if let low = lowestQuality { setQuality(low) }
            showToast(L("Só áudio: imagem desligada"))
        } else {
            let pref = UserDefaults.standard.string(forKey: Pref.preferredQuality) ?? "auto"
            if let q = qualityBeforeAudio, !q.isEmpty, q != lowestQuality, player.qualities.contains(q) { setQuality(q) }
            else if let best = player.qualities.first(where: { pref == "auto" || $0 == pref }) ?? player.qualities.first { setQuality(best) }
            qualityBeforeAudio = nil
            showToast(L("Imagem ligada"))
        }
    }
}

// MARK: - Chat dos diretos

extension Browser {
    /// O vídeo aberto é um direto (pelo leitor ou pela etiqueta "EM DIRETO" do cartão)
    var isLiveNow: Bool {
        guard let v = lightVideo else { return false }
        return liveVideoId == v.id || v.badge == "EM DIRETO"
    }

    func setLiveChatVisible(_ on: Bool) {
        withAnimation(.smooth(duration: 0.25)) { showLiveChat = on }
        UserDefaults.standard.set(on, forKey: Pref.showLiveChat)
    }
}
