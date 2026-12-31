import AppKit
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
        queue = pages.listVideos   // pela ordem que está à vista
        queueTitle = pages.playlist?.title ?? nativePage?.title ?? ""
        queueListId = nativePage?.playlistId
        queueIsMix = false
        mixCursor = nil
        open(v, resume: true)
    }

    // MARK: Ver mais tarde: tirar os já vistos

    /// Lê a lista toda, diz quantos são e só tira depois de confirmar
    func askRemoveWatched() {
        let store = webView.configuration.websiteDataStore
        Task {
            let complete = await pages.loadAll(store: store)
            guard nativePage?.playlistId == "WL" else { return }   // saiu da página entretanto
            guard complete else { showToast(L("Não foi possível ler a playlist toda. Tenta outra vez.")); return }
            let watched = pages.videos.filter(\.watched)
            guard !watched.isEmpty else { showToast(L("Não há vídeos já vistos nesta lista")); return }
            let alert = Self.removeWatchedAlert(count: watched.count)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            await removeFromWatchLater(watched)
        }
    }

    static func removeWatchedAlert(count n: Int) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = n == 1 ? L("Tirar 1 vídeo já visto de «Ver mais tarde»?") : L("Tirar %@ vídeos já vistos de «Ver mais tarde»?", "\(n)")
        alert.informativeText = L("São os que viste pelo menos a 90%; os outros ficam. Saem da tua conta do YouTube, em todos os aparelhos, e não dá para desfazer.")
        let remove = alert.addButton(withTitle: L("Tirar da lista"))
        remove.hasDestructiveAction = true
        remove.keyEquivalent = ""   // o Return não tira nada: é preciso carregar no botão
        alert.addButton(withTitle: L("Cancelar"))
        return alert
    }

    private func removeFromWatchLater(_ list: [Video]) async {
        guard !TestMode.isOn else { TestMode.log("REMOVER \(list.count) (em teste não se envia)"); return }
        let store = webView.configuration.websiteDataStore, run = library.accountRun
        removingWatched = true
        defer { removingWatched = false }
        var removed = 0
        for part in list.chunked(50) {
            guard await AccountAPI.removeFromPlaylist("WL", videoIds: part.map(\.id), store: store) else { break }
            part.forEach { library.setWatchLater($0, false, run: run) }
            removed += part.count
        }
        watchLaterVersion += 1
        let page = NativePage.list(title: L("Ver mais tarde"), path: "/playlist?list=WL")
        pages.invalidate(page); pages.invalidate(.library)
        pages.invalidate(.list(title: L("Playlists"), path: "/feed/playlists"))
        // volta a ler do YouTube: a lista e o número de vídeos ficam os verdadeiros
        if nativePage?.playlistId == "WL" { pages.load(page, store: store, force: true) }
        showToast(removed == list.count ? L("Vídeos tirados de «Ver mais tarde»: %@", "\(removed)")
                                        : L("Só foram tirados %@ de %@. Tenta outra vez.", "\(removed)", "\(list.count)"))
    }

    /// Tira o vídeo da playlist no ecrã (só funciona nas playlists desta pessoa)
    func removeFromCurrentPlaylist(_ v: Video) {
        guard let page = nativePage, let list = page.playlistId else { return }
        let store = webView.configuration.websiteDataStore, run = library.accountRun
        Task {
            if await AccountAPI.setInPlaylist(false, playlistId: list, videoId: v.id, store: store) {
                // (pode-se ter mudado de página enquanto se esperava)
                if nativePage == page {
                    withAnimation(.smooth(duration: 0.25)) { pages.videos.removeAll { $0.id == v.id } }
                    selection?.remove([v.id])
                }
                if list == "WL" { library.setWatchLater(v, false, run: run) }
                playlistsChanged(list)
                showToast(L("Removido da playlist"))
            } else {
                showToast(L("Não foi possível tirar o vídeo (a playlist é tua?)"))
            }
        }
    }

    /// Sobe (-1) ou desce (+1) uma posição na playlist
    func moveInCurrentPlaylist(_ v: Video, by d: Int) {
        guard let page = nativePage, let list = page.playlistId, let sid = v.setVideoId,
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
                pages.invalidate(page)
            } else {
                if nativePage == page { withAnimation(.smooth(duration: 0.25)) { pages.videos = old } }
                showToast(L("Não foi possível mudar a ordem (a playlist é tua?)"))
            }
        }
    }
}
