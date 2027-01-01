import AppKit
import SwiftUI

// MARK: - Modo música

extension Browser {
    /// Só com um Mix ou uma playlist a tocar neste Mac (a lista é metade do ecrã)
    var musicAvailable: Bool {
        queueListId != nil && lightVideo != nil && !shortsMode && !miniPlayer && !nativeVisible && !isCastingYouTube
    }

    var musicShown: Bool { musicMode && musicAvailable }

    func setMusicMode(_ on: Bool) {
        guard !on || musicAvailable else { return }
        // o cartão "A seguir em 5 s" ficava escondido por baixo da capa
        if on, upcoming != nil { countdownTask?.cancel(); upcoming = nil; countdown = nil; playNext() }
        withAnimation(.smooth(duration: 0.35)) { musicMode = on }
    }
}

// MARK: - Modo sofá

extension Browser {
    /// As filas à vista: fora disso está um vídeo aberto a partir delas
    var couchBrowsing: Bool { couchMode && (lightVideo == nil || miniPlayer) }

    /// "Continuar a ver" numa fila e, por baixo, todos os outros vídeos do Início numa só grelha.
    /// Sem Shorts: são para ver ao alto.
    var couchRows: [CouchRow] {
        let shelves = home.shownShelves
        let resume = shelves.first { $0.kind == .continueWatching }.map { s in s.videos.filter { !$0.isShort } } ?? []
        // sem destaque nas Definições, os vídeos dele já vêm em "Para ti"
        let main = home.shownHero + (shelves.first { $0.kind == .forYou }?.videos ?? [])
        let others = shelves.filter { $0.kind != .continueWatching && $0.kind != .forYou }.map(\.videos)
        let all = CouchGrid.mix(main, with: others, then: home.more, without: Set(resume.map(\.id)))
        let first = resume.isEmpty ? [] : [CouchRow(id: "resume", title: L("Continuar a ver"), videos: resume)]
        return first + CouchGrid.rows(all, columns: couchColumns, title: resume.isEmpty ? "" : L("Para ti"))
    }

    /// Perto do fim da grelha: vai buscar mais
    func couchLoadMore(from row: Int, of count: Int) {
        if couchMode, row >= count - 4 { home.loadMore(store: webView.configuration.websiteDataStore) }
    }

    func enterCouch() {
        guard !couchMode else { return }
        releaseTextFocus()
        if selection != nil { endSelecting() }
        if shortsMode { exitShorts() }
        if miniPlayer, lightVideo != nil { expandMini() }   // o que está a tocar passa para o ecrã todo
        else if lightVideo == nil { showHome() }
        couchFocus = CouchFocus()   // do princípio: a lista pode já ser outra
        withAnimation(.smooth(duration: 0.35)) { couchMode = true }
        home.heroVisible = false   // o destaque do Início não precisa de rodar por trás
        guard !TestMode.isOn, let w = webView.window, !w.styleMask.contains(.fullScreen) else { return }
        couchOwnsFullscreen = true
        w.toggleFullScreen(nil)
    }

    func leaveCouch() {
        guard couchMode else { return }
        withAnimation(.smooth(duration: 0.35)) { couchMode = false; trayChoice = nil }
        home.heroVisible = showingHome
        // só sai do ecrã inteiro se foi o modo sofá que o pôs
        if couchOwnsFullscreen, let w = webView.window, w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) }
        couchOwnsFullscreen = false
    }

    /// Um passo para trás: do vídeo para as filas, das filas para fora. O vídeo pára, como numa televisão.
    func couchBack() {
        guard !couchBrowsing else { leaveCouch(); return }
        countdownTask?.cancel(); upcoming = nil; countdown = nil; trayChoice = nil
        shortsMode = false
        withAnimation(.smooth(duration: 0.3)) { lightVideo = nil; miniPlayer = false }
        showHome()
        home.heroVisible = false
    }

    func couchOpen(_ v: Video) { open(v) }

    /// Teclas do modo sofá; o que não é daqui (pausa, legendas, silenciar) segue para o leitor
    func handleCouchKey(_ code: UInt16) -> Bool {
        guard couchMode else { return false }
        if couchBrowsing {
            let rows = couchRows
            switch code {
            case 123: couchFocus.move(dx: -1, dy: 0, in: rows)
            case 124: couchFocus.move(dx: 1, dy: 0, in: rows)
            case 125: couchFocus.move(dx: 0, dy: 1, in: rows); couchLoadMore(from: couchFocus.row(in: rows), of: rows.count)
            case 126: couchFocus.move(dx: 0, dy: -1, in: rows)
            case 36, 76, 49:
                if let v = couchFocus.video(in: rows) { couchOpen(v) }
                else if home.failed { showHome(forceRefresh: true); home.heroVisible = false }   // "Tentar novamente", sem rato
            case 53: leaveCouch()
            default: return false
            }
            return true
        }
        guard !musicShown, !isCastingYouTube else { return couchPlayerKey(code) }
        if handleTrayKey(code) { return true }
        switch code {
        case 123: controlsPing += 1; seek(by: -10)
        case 124: controlsPing += 1; seek(by: 10)
        case 125: controlsPing += 1; if trayChoice == nil, trayAvailable { toggleTray() }   // ↓ "A seguir", como numa televisão
        case 126: controlsPing += 1; if trayChoice != nil { toggleTray() }   // ↑ fecha-a; sem ela só mostra os controlos
        default: return couchPlayerKey(code)
        }
        return true
    }

    private func couchPlayerKey(_ code: UInt16) -> Bool {
        switch code {
        case 36, 76: controlsPing += 1; if upcoming != nil { playNext() } else { togglePlay() }
        case 53 where !musicShown: couchBack()
        default: return false
        }
        return true
    }
}
