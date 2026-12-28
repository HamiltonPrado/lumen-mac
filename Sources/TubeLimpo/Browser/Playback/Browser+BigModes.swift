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

    /// As filas do Início, com os vídeos do destaque à cabeça de "Para ti". Sem Shorts: são para ver ao alto.
    var couchRows: [CouchRow] {
        var rows = home.shownShelves.map { CouchRow(id: $0.kind.rawValue, title: $0.title, videos: $0.videos) }
        if !home.shownHero.isEmpty {
            let id = Shelf.Kind.forYou.rawValue
            if let i = rows.firstIndex(where: { $0.id == id }) {
                rows[i] = CouchRow(id: id, title: rows[i].title, videos: home.shownHero + rows[i].videos)
            } else {
                rows.insert(CouchRow(id: id, title: L("Para ti"), videos: home.shownHero), at: 0)
            }
        }
        return rows.map { r in
            var seen = Set<String>()
            return CouchRow(id: r.id, title: r.title, videos: r.videos.filter { !$0.isShort && seen.insert($0.id).inserted })
        }.filter { !$0.videos.isEmpty }
    }

    func enterCouch() {
        guard !couchMode else { return }
        releaseTextFocus()
        if selection != nil { endSelecting() }
        if shortsMode { exitShorts() }
        if miniPlayer, lightVideo != nil { expandMini() }   // o que está a tocar passa para o ecrã todo
        else if lightVideo == nil { showHome() }
        withAnimation(.smooth(duration: 0.35)) { couchMode = true }
        home.heroVisible = false   // o destaque do Início não precisa de rodar por trás
        guard !TestMode.isOn, let w = webView.window, !w.styleMask.contains(.fullScreen) else { return }
        couchOwnsFullscreen = true
        w.toggleFullScreen(nil)
    }

    func leaveCouch() {
        guard couchMode else { return }
        withAnimation(.smooth(duration: 0.35)) { couchMode = false }
        home.heroVisible = showingHome
        // só sai do ecrã inteiro se foi o modo sofá que o pôs
        if couchOwnsFullscreen, let w = webView.window, w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) }
        couchOwnsFullscreen = false
    }

    /// Um passo para trás: do vídeo para as filas, das filas para fora. O vídeo pára, como numa televisão.
    func couchBack() {
        guard !couchBrowsing else { leaveCouch(); return }
        countdownTask?.cancel(); upcoming = nil; countdown = nil
        shortsMode = false
        withAnimation(.smooth(duration: 0.3)) { lightVideo = nil; miniPlayer = false }
        showHome()
        home.heroVisible = false
    }

    func couchOpen(_ v: Video) { open(v) }

    /// Teclas do modo sofá; o que não é daqui (volume, avançar, legendas) segue para o leitor
    func handleCouchKey(_ code: UInt16) -> Bool {
        guard couchMode else { return false }
        if couchBrowsing {
            let rows = couchRows
            switch code {
            case 123: couchFocus.move(dx: -1, dy: 0, in: rows)
            case 124: couchFocus.move(dx: 1, dy: 0, in: rows)
            case 125: couchFocus.move(dx: 0, dy: 1, in: rows)
            case 126: couchFocus.move(dx: 0, dy: -1, in: rows)
            case 36, 76, 49: if let v = couchFocus.video(in: rows) { couchOpen(v) }
            case 53: leaveCouch()
            default: return false
            }
            return true
        }
        switch code {
        case 36, 76: controlsPing += 1; if upcoming != nil { playNext() } else { togglePlay() }
        case 53 where !musicShown: couchBack()
        default: return false
        }
        return true
    }
}
