import AppKit
import SwiftUI

/// A fila desta pessoa ("Tocar a seguir" / "Adicionar à fila"), gosto e subscrição.
extension Browser {
    // MARK: - Fila

    /// Põe o vídeo logo a seguir ao atual (sem vídeo a tocar, abre-o já).
    func playNextInQueue(_ v: Video) {
        guard lightVideo != nil else { open(v); return }
        guard v.id != lightVideo?.id else { return }
        withAnimation(.smooth(duration: 0.25)) {
            userQueue.removeAll { $0.id == v.id }
            userQueue.insert(v, at: 0)
        }
        showToast(L("Vai tocar a seguir"))
    }

    /// Junta o vídeo ao fim da fila (sem vídeo a tocar, abre-o já).
    func addToQueue(_ v: Video) {
        guard lightVideo != nil else { open(v); return }
        guard v.id != lightVideo?.id, !userQueue.contains(where: { $0.id == v.id }) else { showToast(L("Já está na fila")); return }
        withAnimation(.smooth(duration: 0.25)) { userQueue.append(v) }
        showToast(userQueue.count == 1 ? "Adicionado à fila" : "Adicionado à fila (\(userQueue.count))")
    }

    func removeFromQueue(_ v: Video) {
        withAnimation(.smooth(duration: 0.25)) { userQueue.removeAll { $0.id == v.id } }
    }

    func clearQueue() {
        withAnimation(.smooth(duration: 0.25)) { userQueue = [] }
    }

    // MARK: - Gosto e subscrição

    func toggleLike() {
        let store = webView.configuration.websiteDataStore
        Task {
            let wasLiked = actions.state?.liked == true
            if await actions.toggleLike(store: store) {
                showToast(wasLiked ? "Gosto removido" : "Adicionado a Vídeos de que gostei")
            } else {
                showToast(L("Não foi possível guardar o gosto"))
            }
        }
    }

    func toggleSubscribe() {
        guard let s = actions.state else { return }
        let channel = lightVideo?.channel ?? ""
        if s.subscribed {
            // como no YouTube: cancelar pede confirmação
            let alert = NSAlert()
            alert.messageText = channel.isEmpty ? "Cancelar a subscrição?" : "Cancelar a subscrição de \(channel)?"
            alert.addButton(withTitle: L("Cancelar subscrição"))
            alert.addButton(withTitle: L("Manter"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let store = webView.configuration.websiteDataStore
        Task {
            if await actions.setSubscribed(!s.subscribed, store: store) {
                showToast(s.subscribed ? "Subscrição cancelada" : "Subscrito")
                pages.invalidate(.subscriptions)
            } else {
                showToast(L("Não foi possível mudar a subscrição"))
            }
        }
    }
}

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
        showToast(name.isEmpty ? "Canal escondido" : "Não vais ver mais vídeos de \(name)")
    }
}

// MARK: - Continuar onde ficou

extension Browser {
    func resumeLastSession() {
        guard let s = continueOffer else { return }
        withAnimation(.smooth(duration: 0.25)) { continueOffer = nil }
        open(s.video)
        pendingResume = s.time   // também em vídeos curtos: foi onde a app fechou
    }

    func dismissContinueOffer() {
        withAnimation(.smooth(duration: 0.25)) { continueOffer = nil }
        LastSession.clear()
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
            showToast(ok ? "Obrigado. O YouTube vai recomendar menos vídeos assim" : "Escondido no Lumen (o YouTube não confirmou)")
        }
    }
}
