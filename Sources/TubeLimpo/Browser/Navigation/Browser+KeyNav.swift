import SwiftUI

/// Andar pelos cartões com o teclado (setas, Enter, Esc), fora do ecrã do vídeo.
/// Início: 1.ª linha = destaque (← → muda o destaque), depois cada fila. Páginas: a grelha.
extension Browser {
    /// Linhas de vídeos do ecrã atual, pela ordem em que aparecem
    func navigationRows() -> [[Video]] {
        if showingHome {
            if home.chipIndex > 0 { return home.chipVideos.chunked(gridColumns) }
            return ([home.shownHero] + home.shownShelves.map(\.videos)).filter { !$0.isEmpty }
        }
        guard let page = nativePage else { return [] }
        if case .search(let q) = page { return searchLayout(q, columns: gridColumns).rows(columns: gridColumns, shortColumns: shortColumns) }
        // em lista há um vídeo por linha
        let columns = page.hasListLayout && TestMode.defaults.bool(forKey: Pref.listLayout) ? 1 : gridColumns
        if let rows = pages.navigationRows(columns: columns, shortColumns: shortColumns) { return rows.filter { !$0.isEmpty } }
        if !pages.shelves.isEmpty { return pages.shelves.map(\.videos).filter { !$0.isEmpty } }
        return pages.videos.chunked(columns)
    }

    /// Setas: dx = coluna, dy = linha
    func moveSelection(dx: Int, dy: Int) {
        let rows = navigationRows()
        guard !rows.isEmpty else { return }
        var r = 0, c = 0
        if let pos = currentKeyPosition(in: rows) {
            r = min(max(0, pos.row + dy), rows.count - 1)
            c = dy != 0 ? min(pos.col, rows[r].count - 1) : min(max(0, pos.col + dx), rows[r].count - 1)
        }
        let v = rows[r][c]
        keySelection = v.id
        keyPosition = KeyPosition(row: r, col: c)
        if showingHome, home.chipIndex == 0, r == 0, home.shownHero.contains(where: { $0.id == v.id }) { home.showHero(c) }
    }

    /// Onde está o cartão escolhido: a posição guardada se ainda for esse vídeo; senão procura-o
    func currentKeyPosition(in rows: [[Video]]) -> (row: Int, col: Int)? {
        guard let id = keySelection else { return nil }
        if let p = keyPosition, p.row < rows.count, p.col < rows[p.row].count, rows[p.row][p.col].id == id { return (p.row, p.col) }
        return rows.position(of: id)
    }

    func openSelection() {
        let rows = navigationRows()
        guard let p = currentKeyPosition(in: rows) else { return }
        let row = rows[p.row], v = row[p.col]
        if selection != nil { startSelecting(v); return }   // a escolher vários: marca ou desmarca
        keySelection = nil
        // um Short abre no ecrã dos Shorts, com os vizinhos nas setas ↑ ↓ (como ao clicar)
        guard v.isShort else {
            if nativePage?.playlistId != nil { playFromPlaylist(v) } else { open(v) }
            return
        }
        // no Início do canal cada fila é uma lista; nas grelhas são os Shorts todos
        let sectioned = !(pages.tabPages[pages.tab]?.sections.isEmpty ?? true)
        let list = sectioned ? row : rows.flatMap { $0 }.filter(\.isShort)
        openShorts(list, at: list.firstIndex { $0.id == v.id } ?? 0)
    }

    /// Como a página da pesquisa está arrumada (o ecrã e as setas usam o mesmo)
    func searchLayout(_ q: String, columns: Int) -> SearchLayout {
        let f = pages.filter
        if f.kind == .shorts { return SearchLayout(grid: pages.shorts, gridIsShorts: true) }
        return SearchLayout(results: pages.videos, mine: f.isDefault ? library.match(q, limit: 10) : [], shorts: pages.shorts, columns: columns)
    }

    /// Muda o tamanho dos cartões um passo (⌘+ e ⌘−)
    func stepCardSize(_ d: Int) {
        guard let next = CardSize.current.stepped(d) else { return }
        withAnimation(.smooth(duration: 0.3)) { TestMode.defaults.set(next.rawValue, forKey: Pref.cardSize) }
        showToast(L("Cartões: %@", next.title.lowercased()))
    }

    /// Trata as teclas de navegação; devolve true se a tecla foi usada
    func handleNavigationKey(_ e: NSEvent) -> Bool {
        guard nativeVisible, lightVideo == nil || miniPlayer else { return false }
        switch e.keyCode {
        case 123: moveSelection(dx: -1, dy: 0)
        case 124: moveSelection(dx: 1, dy: 0)
        case 125: moveSelection(dx: 0, dy: 1)
        case 126: moveSelection(dx: 0, dy: -1)
        case 36, 76: guard keySelection != nil else { return false }; openSelection()
        case 53 where selection != nil: endSelecting()
        case 53: guard keySelection != nil else { return false }; keySelection = nil
        default: return false
        }
        return true
    }
}

/// Pesquisa: primeiro duas linhas de resultados, depois "Do teu histórico", os Shorts e o resto
struct SearchLayout {
    var top: [Video] = []       // resultados antes das filas
    var mine: [Video] = []      // "Do teu histórico"
    var shorts: [Video] = []    // a fila de Shorts
    var grid: [Video]           // o resto (ou a grelha inteira)
    var gridIsShorts = false

    func rows(columns: Int, shortColumns: Int) -> [[Video]] {
        (top.chunked(columns) + [mine] + [shorts] + grid.chunked(gridIsShorts ? shortColumns : columns)).filter { !$0.isEmpty }
    }

    /// Linha de cada fila (para saber se o cartão escolhido é dela)
    func mineRow(columns: Int) -> Int { top.chunked(columns).count }
    func shortsRow(columns: Int) -> Int { mineRow(columns: columns) + (mine.isEmpty ? 0 : 1) }
}

extension SearchLayout {
    init(results: [Video], mine: [Video], shorts: [Video], columns: Int) {
        // o que já vem nos primeiros resultados não se repete no histórico (só os primeiros: carregar mais não mexe na fila)
        let shown = Set(results.prefix(20).map(\.id))
        self.mine = mine.filter { !shown.contains($0.id) }
        self.shorts = shorts
        let cut = self.mine.isEmpty && shorts.isEmpty ? 0 : min(results.count, columns * 2)
        top = Array(results.prefix(cut))
        grid = Array(results.dropFirst(cut))
    }
}

extension Video {
    var isShort: Bool { badge == "Short" }
}

extension Array {
    func chunked(_ n: Int) -> [[Element]] {
        let size = Swift.max(1, n)
        return stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

extension Array where Element == [Video] {
    func position(of id: String) -> (row: Int, col: Int)? {
        for (r, row) in enumerated() { if let c = row.firstIndex(where: { $0.id == id }) { return (r, c) } }
        return nil
    }
}
