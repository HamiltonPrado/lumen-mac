import SwiftUI

/// Páginas de listas: tocar tudo (ou baralhado), tirar e mover vídeos.
extension Browser {
    /// Playlist (não Mix): abre a página nativa em vez de tocar logo
    func openPlaylistPage(_ v: Video) -> Bool {
        // RD… = Mix: toca. Sem título = link "watch?v=…&list=…" (um vídeo dentro da lista): toca esse vídeo.
        guard let id = v.playlistId, !id.hasPrefix("RD"), !v.title.isEmpty else { return false }
        show(.list(title: v.title, path: "/playlist?list=\(id)"))
        return true
    }

    /// Abre as Subscrições só com os canais deste grupo
    func openGroup(_ g: SubGroup) {
        if nativePage != .subscriptions || lightVideo != nil { show(.subscriptions) }
        pages.pickGroup(g, store: webView.configuration.websiteDataStore)
    }

    /// Toca a lista no ecrã, pela ordem ou baralhada (a fila do Mix guarda a ordem)
    func playList(_ videos: [Video], title: String, listId: String?, shuffle: Bool) {
        let list = shuffle ? videos.shuffled() : videos
        guard let first = list.first else { return }
        queue = list
        queueTitle = shuffle ? "\(title) · baralhada" : title
        queueListId = listId
        queueIsMix = false
        mixCursor = nil
        open(first)
    }

    /// Toca a partir deste vídeo; os seguintes da playlist ficam "A seguir". Continua onde o vídeo ficou.
    func playFromPlaylist(_ v: Video) {
        queue = pages.videos
        queueTitle = pages.playlist?.title ?? nativePage?.title ?? ""
        queueListId = nativePage?.playlistId
        queueIsMix = false
        mixCursor = nil
        open(v, resume: true)
    }

    /// Tira o vídeo da playlist no ecrã (só funciona nas playlists desta pessoa)
    func removeFromCurrentPlaylist(_ v: Video) {
        guard let list = nativePage?.playlistId else { return }
        let store = webView.configuration.websiteDataStore
        Task {
            if await AccountAPI.setInPlaylist(false, playlistId: list, videoId: v.id, store: store) {
                withAnimation(.smooth(duration: 0.25)) { pages.videos.removeAll { $0.id == v.id } }
                if let p = nativePage { pages.invalidate(p) }
                if list == "WL" { library.setWatchLater(v, false); watchLaterVersion += 1 }
                showToast(L("Removido da playlist"))
            } else {
                showToast(L("Não foi possível tirar o vídeo (a playlist é tua?)"))
            }
        }
    }

    /// Sobe (-1) ou desce (+1) uma posição na playlist
    func moveInCurrentPlaylist(_ v: Video, by d: Int) {
        guard let list = nativePage?.playlistId, let sid = v.setVideoId,
              let i = pages.videos.firstIndex(where: { $0.id == v.id }) else { return }
        let j = i + d
        guard pages.videos.indices.contains(j) else { return }
        var reordered = pages.videos
        reordered.swapAt(i, j)
        // depois de mover, o vídeo fica a seguir ao que estiver antes dele (nil = topo)
        let predecessor = j > 0 ? reordered[j - 1].setVideoId : nil
        let old = pages.videos
        withAnimation(.smooth(duration: 0.25)) { pages.videos = reordered }
        let store = webView.configuration.websiteDataStore
        Task {
            if await AccountAPI.moveInPlaylist(list, setVideoId: sid, after: predecessor, store: store) {
                if let p = nativePage { pages.invalidate(p) }
            } else {
                withAnimation(.smooth(duration: 0.25)) { pages.videos = old }
                showToast(L("Não foi possível mudar a ordem (a playlist é tua?)"))
            }
        }
    }
}
