import AppKit
import SwiftUI

/// Histórico do YouTube: remover um vídeo e pausar/retomar o histórico.
extension Browser {
    var onHistoryPage: Bool {
        if case .list(_, "/feed/history")? = nativePage { return true }
        return false
    }

    func removeFromHistory(_ v: Video) {
        let store = webView.configuration.websiteDataStore
        Task {
            // o código vem com cada vídeo; sem ele, procura-o na primeira página do histórico
            var found = v.removeToken
            if found == nil { found = await AccountAPI.historyControls(store: store)?.removeTokens[v.id] }
            guard let token = found else {
                showToast(L("Não foi possível encontrar este vídeo no histórico")); return
            }
            if await AccountAPI.sendFeedback(token, store: store) {
                withAnimation(.smooth(duration: 0.25)) { pages.videos.removeAll { $0.id == v.id } }
                selection?.remove([v.id])
                pages.invalidate(.list(title: L("Histórico"), path: "/feed/history"))
                pages.invalidate(.library)
                showToast(L("Removido do histórico"))
            } else {
                showToast(L("Não foi possível remover do histórico"))
            }
        }
    }

    /// Lê se o histórico está pausado (para o botão da página Histórico)
    func refreshHistoryState() {
        let store = webView.configuration.websiteDataStore
        Task { historyPaused = await AccountAPI.historyControls(store: store)?.paused }
    }

    func toggleHistoryPaused() {
        guard let paused = historyPaused else { return }
        let alert = NSAlert()
        if paused {
            alert.messageText = L("Retomar o histórico de visualizações?")
            alert.informativeText = L("O YouTube volta a guardar o que vês e a usá-lo nas recomendações.")
            alert.addButton(withTitle: L("Retomar"))
        } else {
            alert.messageText = L("Pausar o histórico de visualizações?")
            alert.informativeText = L("O YouTube deixa de guardar o que vês. As recomendações e «Continuar a ver» ficam menos úteis. Podes retomar quando quiseres.")
            alert.addButton(withTitle: L("Pausar"))
        }
        alert.addButton(withTitle: L("Cancelar"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let store = webView.configuration.websiteDataStore
        Task {
            guard let c = await AccountAPI.historyControls(store: store), !c.toggleToken.isEmpty,
                  await AccountAPI.sendFeedback(c.toggleToken, store: store) else {
                showToast(L("Não foi possível mudar o histórico")); return
            }
            withAnimation(.smooth(duration: 0.2)) { historyPaused = !c.paused }
            showToast(c.paused ? L("Histórico retomado") : L("Histórico pausado"))
        }
    }
}
