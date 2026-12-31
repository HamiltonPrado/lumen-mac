import AppKit
import SwiftUI

/// Escolher vários vídeos de uma vez: "Selecionar" (menu do cartão ou botão da página), ⌘-clique e ⇧-clique.
extension Browser {
    /// Só nas páginas com listas; no ecrã do vídeo os cartões servem para mudar de vídeo
    var canSelectVideos: Bool { nativeVisible }

    func startSelecting(_ v: Video? = nil) {
        var s = selection ?? VideoSelection()
        if let v { s.toggle(v) }
        withAnimation(.smooth(duration: 0.25)) { selection = s }
    }

    func endSelecting() {
        guard selection != nil else { return }
        withAnimation(.smooth(duration: 0.25)) { selection = nil }
    }

    /// Clique num cartão: marca-o se se estiver a escolher (ou com ⌘ ou ⇧); senão faz o normal
    func cardClicked(_ v: Video, open: () -> Void) {
        let keys = NSApp.currentEvent?.modifierFlags ?? []
        let range = keys.contains(.shift)
        guard canSelectVideos, selection != nil || ((keys.contains(.command) || range) && VideoSelection.accepts(v)) else { open(); return }
        var s = selection ?? VideoSelection()
        if range { s.extend(to: v, in: navigationRows().flatMap { $0 }) } else { s.toggle(v) }
        withAnimation(.smooth(duration: 0.2)) { selection = s }
    }

    // MARK: Ações da barra

    /// Sem nada a tocar nem fila à espera, "Tocar" abre o primeiro e os outros vêm a seguir
    var selectionPlaysNow: Bool { lightVideo == nil && castVideo == nil && userQueue.isEmpty }

    func queueSelection() {
        guard let list = selection?.videos, !list.isEmpty else { return }
        let playNow = selectionPlaysNow
        let known = Set(userQueue.map(\.id))
        let fresh = list.filter { !known.contains($0.id) && $0.id != lightVideo?.id }
        endSelecting()
        guard let first = fresh.first else { showToast(L("Já está na fila")); return }
        withAnimation(.smooth(duration: 0.25)) { userQueue.append(contentsOf: fresh) }
        if playNow { open(first) }   // sai da fila ao abrir
        else { showToast(fresh.count == 1 ? L("Adicionado à fila") : L("%@ vídeos adicionados à fila", "\(fresh.count)")) }
    }

    func saveSelectionToPlaylist() {
        guard let list = selection?.videos, !list.isEmpty else { return }
        guard home.loggedIn else { showToast(L("Inicia sessão no YouTube para guardar vídeos")); return }
        saveTarget = SaveTarget(videos: list)
    }

    /// Todos já guardados: o botão passa a tirá-los
    var selectionInWatchLater: Bool {
        guard let list = selection?.videos, !list.isEmpty else { return false }
        return nativePage?.playlistId == "WL" || list.allSatisfy { isInWatchLater($0.id) }
    }

    func addSelectionToWatchLater() {
        guard home.loggedIn else { showToast(L("Inicia sessão no YouTube para guardar vídeos")); return }
        guard let list = selection?.videos.filter({ !isInWatchLater($0.id) }), !list.isEmpty else { return }
        let store = webView.configuration.websiteDataStore, run = library.accountRun
        runOnSelection(list) { await AccountAPI.addToPlaylist("WL", videoIds: $0, store: store) } done: { [self] saved in
            saved.forEach { library.setWatchLater($0, true, run: run) }
            playlistsChanged("WL")
            showToast(saved.count == 1 ? L("Guardado em Ver mais tarde") : L("%@ vídeos guardados em Ver mais tarde", "\(saved.count)"))
        }
    }

    /// Tira os marcados de uma playlist desta pessoa ("WL" = Ver mais tarde)
    func removeSelection(from listId: String) {
        guard let list = selection?.videos, !list.isEmpty else { return }
        let title = listId == "WL" ? L("Ver mais tarde") : (pages.playlist?.title ?? nativePage?.title ?? "")
        guard Self.removeSelectionAlert(count: list.count, title: title).runModal() == .alertFirstButtonReturn else { return }
        let page = nativePage, store = webView.configuration.websiteDataStore, run = library.accountRun
        runOnSelection(list) { await AccountAPI.removeFromPlaylist(listId, videoIds: $0, store: store) } done: { [self] removed in
            let ids = Set(removed.map(\.id))
            if listId == "WL" { removed.forEach { library.setWatchLater($0, false, run: run) } }
            // (pode-se ter mudado de página enquanto se esperava)
            if let page, nativePage == page, page.playlistId == listId {
                withAnimation(.smooth(duration: 0.25)) { pages.videos.removeAll { ids.contains($0.id) } }
            }
            if let page { pages.invalidate(page) }
            playlistsChanged(listId)
            showToast(removed.count == 1 ? L("Removido da playlist") : L("%@ vídeos tirados de «%@»", "\(removed.count)", title))
        }
    }

    static func removeSelectionAlert(count n: Int, title: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = n == 1 ? L("Tirar 1 vídeo de «%@»?", title) : L("Tirar %@ vídeos de «%@»?", "\(n)", title)
        alert.informativeText = L("Saem da tua conta do YouTube, em todos os aparelhos, e não dá para desfazer.")
        let remove = alert.addButton(withTitle: L("Tirar da lista"))
        remove.hasDestructiveAction = true
        remove.keyEquivalent = ""   // o Return não tira nada: é preciso carregar no botão
        alert.addButton(withTitle: L("Cancelar"))
        return alert
    }

    /// Envia aos poucos. O que correu bem deixa de estar marcado; o que falhou fica, para tentar outra vez.
    private func runOnSelection(_ list: [Video], send: @escaping ([String]) async -> Bool, done: @escaping ([Video]) -> Void) {
        guard !selectionBusy else { return }
        guard !TestMode.isOn else { TestMode.log("SELEÇÃO \(list.count) (em teste não se envia)"); return }
        selectionBusy = true
        let account = activeAccountId
        Task {
            defer { selectionBusy = false }
            var sent: [Video] = []
            for part in list.chunked(50) {
                guard await send(part.map(\.id)) else { break }
                sent += part
            }
            guard account == activeAccountId else { return }   // mudou de conta: a lista no ecrã já é outra
            if !sent.isEmpty { done(sent) }
            if sent.count == list.count { endSelecting(); return }
            // acabou-se a seleção entretanto: não volta a abrir
            selection?.remove(Set(sent.map(\.id)))
            showToast(sent.isEmpty ? L("Não foi possível mudar a playlist. Tenta outra vez.")
                                   : L("Só foram mudados %@ de %@. Tenta outra vez.", "\(sent.count)", "\(list.count)"))
        }
    }
}
