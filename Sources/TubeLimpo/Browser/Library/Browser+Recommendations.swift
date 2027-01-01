import SwiftUI

/// Afinar as recomendações: esconder canais e "Sem interesse" (também avisam o YouTube).

// MARK: - Bloquear canais

extension Browser {
    func blockChannel(of v: Video) {
        let name = v.channel
        // também diz ao YouTube, para deixar de o recomendar no telemóvel e na TV
        if let t = v.dontRecommendChannelToken {
            let store = webView.configuration.websiteDataStore
            Task { _ = await AccountAPI.sendFeedback(t, store: store) }
        }
        ChannelBlocklist.shared.block(name: name, path: v.channelPath)
        home.applyBlocklist()
        pages.applyBlocklist(page: nativePage)
        userQueue.removeAll { ChannelBlocklist.shared.isBlocked($0) }
        if let s = selection { selection?.remove(Set(s.videos.filter { ChannelBlocklist.shared.isBlocked($0) }.map(\.id))) }
        showToast(name.isEmpty ? L("Canal escondido") : L("Não vais ver mais vídeos de %@", name))
    }
}

// MARK: - Esconder por palavras

extension Browser {
    /// Tira já do Início e da pesquisa; "A seguir" é calculado na altura
    func hideWords(_ text: String) -> Bool {
        guard ChannelBlocklist.shared.hide(words: text) else { return false }
        home.applyBlocklist()
        pages.applyBlocklist(page: nativePage)
        objectWillChange.send()
        return true
    }

    func showWord(_ w: String) {
        ChannelBlocklist.shared.show(word: w)
        pages.applyBlocklist(page: nil)      // a próxima pesquisa volta a pedir, já com esses vídeos
        objectWillChange.send()
    }
}

// MARK: - Não tenho interesse

extension Browser {
    /// Diz ao YouTube "Sem interesse" (deixa de o recomendar aqui e noutros aparelhos) e tira-o do Início
    func notInterested(_ v: Video) {
        HomeRecommender.dismiss(v.id)
        home.remove(v.id)
        guard let t = v.notInterestedToken else { showToast(L("Não vais ver mais este vídeo no Início")); return }
        let store = webView.configuration.websiteDataStore
        Task {
            let ok = await AccountAPI.sendFeedback(t, store: store)
            showToast(ok ? L("Obrigado. O YouTube vai recomendar menos vídeos assim") : L("Escondido no Lumen (o YouTube não confirmou)"))
        }
    }
}
