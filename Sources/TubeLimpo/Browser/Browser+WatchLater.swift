import SwiftUI

/// "Ver mais tarde": guardar e tirar vídeos da lista do YouTube.
extension Browser {
    func isInWatchLater(_ id: String) -> Bool {
        _ = watchLaterVersion   // as vistas voltam a desenhar quando a lista muda
        return library.isInWatchLater(id)
    }

    func toggleWatchLater(_ v: Video) {
        let on = !isInWatchLater(v.id)
        guard home.loggedIn else { showToast(L("Inicia sessão no YouTube para guardar vídeos")); return }
        library.setWatchLater(v, on)        // muda já no ecrã; volta atrás se o YouTube recusar
        watchLaterVersion += 1
        let store = webView.configuration.websiteDataStore
        Task {
            if await AccountAPI.setWatchLater(on, videoId: v.id, store: store) {
                showToast(on ? "Guardado em Ver mais tarde" : "Removido de Ver mais tarde")
                pages.invalidate(.list(title: L("Ver mais tarde"), path: "/playlist?list=WL"))
                if !on, case .list(_, "/playlist?list=WL")? = nativePage {   // a ver a própria lista: tira-o já
                    withAnimation(.smooth(duration: 0.25)) { pages.videos.removeAll { $0.id == v.id } }
                }
            } else {
                library.setWatchLater(v, !on)
                watchLaterVersion += 1
                showToast(L("Não foi possível mudar Ver mais tarde"))
            }
        }
    }
}

// MARK: - Playlists

extension Browser {
    func saveToPlaylist(_ v: Video) {
        guard home.loggedIn else { showToast(L("Inicia sessão no YouTube para guardar vídeos")); return }
        saveTarget = v
    }

    /// Depois de mudar uma playlist: Ver mais tarde e a lista de playlists voltam a ser lidas
    func playlistsChanged(_ id: String?) {
        if id == "WL", let v = saveTarget {
            library.setWatchLater(v, !library.isInWatchLater(v.id)); watchLaterVersion += 1
        }
        pages.invalidate(.list(title: L("Playlists"), path: "/feed/playlists"))
        pages.invalidate(.list(title: L("Ver mais tarde"), path: "/playlist?list=WL"))
    }
}
