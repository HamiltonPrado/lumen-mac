import SwiftUI

/// Shorts num ecrã próprio: o leitor fica vertical ao centro e ↑ ↓ (ou os botões ao lado) mudam de Short.
/// Usa o mesmo leitor leve dos outros vídeos; quando um Short acaba, passa ao seguinte.
extension Browser {
    /// Abre o ecrã dos Shorts. Sem lista, vai buscar uma (Início, Subscrições e a sequência do YouTube).
    func openShorts(_ list: [Video]? = nil, at i: Int = 0) {
        if !shortsMode { rememberBeforeWeb() }   // o Voltar dos Shorts regressa a este ecrã
        if let list, !list.isEmpty {
            shorts.start(with: list, at: i)
            playCurrentShort()
            return
        }
        leaveNative()
        withAnimation(.smooth(duration: 0.3)) { shortsMode = true }
        let store = webView.configuration.websiteDataStore
        Task {
            if await shorts.load(store: store) != nil { playCurrentShort() }
            else { showToast(L("Não foi possível carregar Shorts")); exitShorts() }
        }
    }

    func nextShort() { moveShort(by: 1) }
    func previousShort() { moveShort(by: -1) }

    func exitShorts() {
        withAnimation(.smooth(duration: 0.3)) { shortsMode = false }
        lightVideo = nil
        visit(backPlaces.popLast() ?? .home)
    }

    private func moveShort(by d: Int) {
        guard shortsMode else { return }
        let store = webView.configuration.websiteDataStore
        Task {
            if await shorts.move(by: d, store: store) != nil { playCurrentShort() }
            else if d > 0 { showToast(L("Não há mais Shorts por agora")) }
        }
    }

    private func playCurrentShort() {
        guard let v = shorts.current else { return }
        shortsMode = true
        open(v)
        pendingResume = nil; pendingResumeFraction = nil   // os Shorts começam sempre do início
    }
}
