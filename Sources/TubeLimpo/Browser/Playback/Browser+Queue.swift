import SwiftUI

/// A fila desta pessoa ("Tocar a seguir" / "Adicionar à fila").
extension Browser {
    /// Põe o vídeo logo a seguir ao atual (sem vídeo a tocar, abre-o já).
    func playNextInQueue(_ v: Video) {
        guard lightVideo != nil || castVideo != nil else { open(v); return }
        guard v.id != lightVideo?.id else { return }
        withAnimation(.smooth(duration: 0.25)) {
            userQueue.removeAll { $0.id == v.id }
            userQueue.insert(v, at: 0)
        }
        showToast(L("Vai tocar a seguir"))
    }

    /// Junta o vídeo ao fim da fila (sem vídeo a tocar, abre-o já).
    func addToQueue(_ v: Video) {
        guard lightVideo != nil || castVideo != nil else { open(v); return }
        guard v.id != lightVideo?.id, !userQueue.contains(where: { $0.id == v.id }) else { showToast(L("Já está na fila")); return }
        withAnimation(.smooth(duration: 0.25)) { userQueue.append(v) }
        showToast(userQueue.count == 1 ? L("Adicionado à fila") : L("Adicionado à fila (%lld)", userQueue.count))
    }

    func removeFromQueue(_ v: Video) {
        withAnimation(.smooth(duration: 0.25)) { userQueue.removeAll { $0.id == v.id } }
    }

    /// Mudar a ordem da fila (arrastar na lista "A seguir")
    func moveInQueue(from: IndexSet, to: Int) {
        withAnimation(.smooth(duration: 0.25)) { userQueue.move(fromOffsets: from, toOffset: to) }
    }

    func clearQueue() {
        withAnimation(.smooth(duration: 0.25)) { userQueue = [] }
    }
}
