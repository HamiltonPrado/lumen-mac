import Foundation

/// Vários vídeos marcados ao mesmo tempo, pela ordem em que foram escolhidos (é a ordem em que entram na fila).
struct VideoSelection: Equatable {
    private(set) var videos: [Video] = []
    /// Último vídeo clicado: o ⇧-clique marca tudo daqui até ao seguinte
    private(set) var anchor: String?

    func contains(_ id: String) -> Bool { videos.contains { $0.id == id } }

    /// Mixes, playlists e Shorts abrem-se de outra maneira: não entram na fila nem em listas
    static func accepts(_ v: Video) -> Bool { v.playlistId == nil && !v.isShort && v.id.count == 11 }

    mutating func toggle(_ v: Video) {
        guard Self.accepts(v) else { return }
        if contains(v.id) { videos.removeAll { $0.id == v.id } } else { videos.append(v) }
        anchor = v.id
    }

    /// Marca do último clicado até este, pela ordem que está no ecrã
    mutating func extend(to v: Video, in list: [Video]) {
        guard Self.accepts(v) else { return }
        guard let anchor, let a = list.firstIndex(where: { $0.id == anchor }), let b = list.firstIndex(where: { $0.id == v.id }) else {
            if !contains(v.id) { videos.append(v) }
            self.anchor = v.id
            return
        }
        // de baixo para cima também fica pela ordem do ecrã
        for x in list[min(a, b)...max(a, b)] where Self.accepts(x) && !contains(x.id) { videos.append(x) }
        self.anchor = v.id
    }
}

/// O que se está a guardar na janela "Guardar em…"
struct SaveTarget: Identifiable {
    let videos: [Video]
    var id: String { videos.map(\.id).joined(separator: ",") }
}
