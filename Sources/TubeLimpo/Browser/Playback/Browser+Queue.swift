import SwiftUI

/// A fila desta pessoa ("Tocar a seguir" / "Adicionar à fila").
extension Browser {
    /// Põe o vídeo logo a seguir ao atual (sem vídeo a tocar, abre-o já).
    func playNextInQueue(_ v: Video) {
        guard lightVideo != nil || tv.video != nil else { open(v); return }
        guard v.id != lightVideo?.id else { return }
        withAnimation(.smooth(duration: 0.25)) {
            userQueue.removeAll { $0.id == v.id }
            userQueue.insert(v, at: 0)
        }
        showToast(L("Vai tocar a seguir"))
    }

    /// Junta o vídeo ao fim da fila (sem vídeo a tocar nem fila à espera, abre-o já).
    func addToQueue(_ v: Video) {
        guard lightVideo != nil || tv.video != nil || !userQueue.isEmpty else { open(v); return }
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

    /// Começa a fila que ficou guardada
    func playQueue() {
        guard let v = userQueue.first else { return }
        open(v)   // sai da fila ao abrir; os outros vêm a seguir
    }

    func clearQueue() {
        withAnimation(.smooth(duration: 0.25)) { userQueue = [] }
    }
}

// MARK: - Mix e playlists

extension Browser {
    /// Um Mix do YouTube não acaba: a página de cada música traz as 25 seguintes a partir dela.
    /// As que ainda não estão na lista entram no fim (antes, depois da 25.ª passava aos relacionados).
    func extendMix(with window: [Video]) {
        var known = Set(queue.map(\.id))
        let fresh = ChannelBlocklist.shared.filter(window).filter { $0.playlistId == nil && known.insert($0.id).inserted }
        guard !fresh.isEmpty else { return }
        withAnimation(.smooth(duration: 0.25)) { queue += fresh }
        TestMode.log("MIX +\(fresh.count) músicas (total \(queue.count))")
    }

    /// Baralha as músicas que faltam no Mix / playlist (a que toca e as já ouvidas ficam no sítio)
    func shuffleQueueRest() {
        guard let i = queue.firstIndex(where: { $0.id == lightVideo?.id }), i + 2 < queue.count else { return }
        withAnimation(.smooth(duration: 0.3)) { queue = Array(queue[...i]) + queue[(i + 1)...].shuffled() }
        showToast(L("A seguir baralhado"))
    }

    /// "Música 3 de 25" e, num Mix, que continua sem fim
    var mixSubtitle: String {
        let n = queue.count
        guard let i = queue.firstIndex(where: { $0.id == lightVideo?.id }) else {
            return L("%lld músicas · tocam por ordem", n)
        }
        return queueIsMix ? L("Música %lld de %lld · o Mix continua sem fim", i + 1, n)
                          : L("Música %lld de %lld", i + 1, n)
    }
}
