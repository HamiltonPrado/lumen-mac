import SwiftUI

/// Continuar onde ficou: o último vídeo e a sua lista, ao abrir a app.
extension Browser {
    func resumeLastSession() {
        guard let s = continueOffer else { return }
        withAnimation(.smooth(duration: 0.25)) { continueOffer = nil }
        open(s.video, startAt: s.time)   // também em vídeos curtos: foi onde a app fechou
        // a lista e a fila também voltam (antes só o vídeo: o resto do Mix perdia-se)
        if let l = s.list, l.items.contains(where: { $0.id == s.id }) {
            queue = l.items.map(\.video); queueTitle = l.title; queueListId = l.listId
            queueIsMix = l.isMix; mixCursor = s.id
        }
    }

    func dismissContinueOffer() {
        withAnimation(.smooth(duration: 0.25)) { continueOffer = nil }
        LastSession.clear()
    }

    /// A lista a guardar para a próxima sessão: até 200 vídeos à volta do atual (um Mix pode não ter fim)
    func savedList(around id: String) -> LastSession.SavedList? {
        guard !queue.isEmpty, let i = queue.firstIndex(where: { $0.id == id }) else { return nil }
        let from = max(0, i - 50), to = min(queue.count, from + 200)
        return LastSession.SavedList(listId: queueListId, title: queueTitle, isMix: queueIsMix,
                                     items: queue[from..<to].map(LastSession.Item.init))
    }
}
