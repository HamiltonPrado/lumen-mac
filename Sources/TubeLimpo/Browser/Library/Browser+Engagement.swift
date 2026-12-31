import AppKit
import SwiftUI

/// O que a pessoa faz a um vídeo na sua conta: gosto, subscrição, "Ver mais tarde" e playlists.
/// Os pedidos vão por `AccountAPI`; o estado do vídeo aberto vive em `VideoActionsModel`.

// MARK: - Gosto e subscrição

extension Browser {
    func toggleLike() {
        guard !actions.busy else { return }   // o anterior ainda vai a caminho: dizia "Gosto removido" sem o tirar
        let store = webView.configuration.websiteDataStore
        Task {
            let wasLiked = actions.state?.liked == true
            if await actions.toggleLike(store: store) {
                showToast(wasLiked ? L("Gosto removido") : L("Adicionado a Vídeos de que gostei"))
            } else {
                showToast(L("Não foi possível guardar o gosto"))
            }
        }
    }

    func toggleSubscribe() {
        guard let s = actions.state, !actions.busy else { return }
        let channel = lightVideo?.channel ?? ""
        if s.subscribed {
            // como no YouTube: cancelar pede confirmação
            let alert = NSAlert()
            alert.messageText = channel.isEmpty ? L("Cancelar a subscrição?") : L("Cancelar a subscrição de %@?", channel)
            alert.addButton(withTitle: L("Cancelar subscrição"))
            alert.addButton(withTitle: L("Manter"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let store = webView.configuration.websiteDataStore
        Task {
            if await actions.setSubscribed(!s.subscribed, store: store) {
                showToast(s.subscribed ? "Subscrição cancelada" : "Subscrito")
                pages.invalidate(.subscriptions)
            } else {
                showToast(L("Não foi possível mudar a subscrição"))
            }
        }
    }
}

// MARK: - Ver mais tarde

extension Browser {
    func isInWatchLater(_ id: String) -> Bool {
        _ = watchLaterVersion   // as vistas voltam a desenhar quando a lista muda
        return library.isInWatchLater(id)
    }

    func toggleWatchLater(_ v: Video) {
        let on = !isInWatchLater(v.id)
        guard home.loggedIn else { showToast(L("Inicia sessão no YouTube para guardar vídeos")); return }
        let run = library.accountRun
        library.setWatchLater(v, on)        // muda já no ecrã; volta atrás se o YouTube recusar
        watchLaterVersion += 1
        let store = webView.configuration.websiteDataStore
        Task {
            if await AccountAPI.setWatchLater(on, videoId: v.id, store: store) {
                showToast(on ? L("Guardado em Ver mais tarde") : L("Removido de Ver mais tarde"))
                playlistsChanged("WL")
                if !on, case .list(_, "/playlist?list=WL")? = nativePage {   // a ver a própria lista: tira-o já
                    withAnimation(.smooth(duration: 0.25)) { pages.videos.removeAll { $0.id == v.id } }
                    selection?.remove([v.id])
                }
            } else {
                library.setWatchLater(v, !on, run: run)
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
        saveTarget = SaveTarget(videos: [v])
    }

    /// Depois de mudar uma playlist: Ver mais tarde e a lista de playlists voltam a ser lidas
    func playlistsChanged(_ id: String?) {
        if id == "WL" { watchLaterVersion += 1 }
        if let id { pages.invalidate(.list(title: "", path: "/playlist?list=" + id)) }   // aberta há pouco: mostrava a lista antiga
        pages.invalidate(.list(title: L("Playlists"), path: "/feed/playlists"))
        pages.invalidate(.library)
        pages.invalidate(.list(title: L("Ver mais tarde"), path: "/playlist?list=WL"))
    }
}
