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
        shorts.prepare()
        let run = shorts.listRun
        leaveNative()
        withAnimation(.smooth(duration: 0.3)) { shortsMode = true }
        let store = webView.configuration.websiteDataStore
        Task {
            let first = await shorts.load(store: store)
            guard shortsMode, run == shorts.listRun else { return }   // saiu (ou abriu outra lista) antes de esta chegar
            if first != nil { playCurrentShort() }
            else { showToast(L("Não foi possível carregar Shorts")); exitShorts() }
        }
    }

    func nextShort() { moveShort(by: 1) }
    func previousShort() { moveShort(by: -1) }

    func scrollShorts(_ dy: CGFloat, _ phase: ShortsScroll.Phase, at now: Double) {
        switch shortsScroll.step(dy, phase, at: now) {
        case 1: nextShort()
        case -1: previousShort()
        default: break
        }
    }

    func exitShorts() {
        withAnimation(.smooth(duration: 0.3)) { shortsMode = false }
        lightVideo = nil
        visit(backPlaces.popLast() ?? .home)
    }

    private func moveShort(by d: Int) {
        guard shortsMode else { return }
        let store = webView.configuration.websiteDataStore, run = shorts.listRun
        Task {
            let found = await shorts.move(by: d, store: store)
            guard shortsMode, run == shorts.listRun else { return }   // saiu enquanto se esperava: abria-os outra vez
            if found != nil { playCurrentShort() }
            else if d > 0 { showToast(L("Não há mais Shorts por agora")) }
        }
    }

    private func playCurrentShort() {
        guard let v = shorts.current else { return }
        shortsMode = true
        open(v)
        // a capa do seguinte já fica pronta: a mudança não mostra preto
        if shorts.items.indices.contains(shorts.index + 1), let u = shorts.items[shorts.index + 1].thumbnailURLs.first {
            Task { _ = await ImageLoader.shared.image(u, maxPixel: 900) }
        }
        pendingResume = nil; pendingResumeFraction = nil   // os Shorts começam sempre do início
    }
}
