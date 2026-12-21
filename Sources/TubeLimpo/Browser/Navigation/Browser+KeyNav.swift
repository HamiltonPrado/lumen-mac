import SwiftUI

/// Andar pelos cartões com o teclado (setas, Enter, Esc), fora do ecrã do vídeo.
/// Início: 1.ª linha = destaque (← → muda o destaque), depois cada fila. Páginas: a grelha.
extension Browser {
    /// Linhas de vídeos do ecrã atual, pela ordem em que aparecem
    func navigationRows() -> [[Video]] {
        if showingHome {
            if home.chipIndex > 0 { return home.chipVideos.chunked(gridColumns) }
            return ([home.hero] + home.shelves.map(\.videos)).filter { !$0.isEmpty }
        }
        guard let page = nativePage else { return [] }
        if case .search(let q) = page { return searchLayout(q, columns: gridColumns).rows(columns: gridColumns, shortColumns: shortColumns) }
        if let rows = pages.navigationRows(columns: gridColumns, shortColumns: shortColumns) { return rows.filter { !$0.isEmpty } }
        if !pages.shelves.isEmpty { return pages.shelves.map(\.videos).filter { !$0.isEmpty } }
        return pages.videos.chunked(gridColumns)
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
        if showingHome, home.chipIndex == 0, r == 0, home.hero.contains(where: { $0.id == v.id }) { home.showHero(c) }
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
        keySelection = nil
        // um Short abre no ecrã dos Shorts, com os vizinhos nas setas ↑ ↓ (como ao clicar)
        guard v.isShort else { open(v); return }
        // no Início do canal cada fila é uma lista; nas grelhas são os Shorts todos
        let sectioned = !(pages.tabPages[pages.tab]?.sections.isEmpty ?? true)
        let list = sectioned ? row : rows.flatMap { $0 }.filter(\.isShort)
        openShorts(list, at: list.firstIndex { $0.id == v.id } ?? 0)
    }

    /// Como a página da pesquisa está arrumada (o ecrã e as setas usam o mesmo)
    func searchLayout(_ q: String, columns: Int) -> SearchLayout {
        let f = pages.filter
        if f.kind == .shorts { return SearchLayout(grid: pages.shorts, gridIsShorts: true) }
        let cut = pages.shorts.isEmpty ? 0 : min(pages.videos.count, columns * 2)   // os Shorts entram depois de duas linhas
        return SearchLayout(mine: f.isDefault ? library.match(q, limit: 10) : [], top: Array(pages.videos.prefix(cut)),
                            shorts: pages.shorts, grid: Array(pages.videos.dropFirst(cut)))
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
        case 53: guard keySelection != nil else { return false }; keySelection = nil
        default: return false
        }
        return true
    }
}

struct SearchLayout {
    var mine: [Video] = []      // "Do teu histórico"
    var top: [Video] = []       // resultados antes da fila de Shorts
    var shorts: [Video] = []    // a fila de Shorts
    var grid: [Video]           // o resto (ou a grelha inteira)
    var gridIsShorts = false

    func rows(columns: Int, shortColumns: Int) -> [[Video]] {
        ([mine] + top.chunked(columns) + [shorts] + grid.chunked(gridIsShorts ? shortColumns : columns)).filter { !$0.isEmpty }
    }

    /// Linha da fila de Shorts (para saber se o cartão escolhido é dela)
    func shortsRow(columns: Int) -> Int { (mine.isEmpty ? 0 : 1) + top.chunked(columns).count }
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
