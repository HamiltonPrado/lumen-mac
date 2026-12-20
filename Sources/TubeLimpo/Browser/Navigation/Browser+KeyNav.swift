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
        guard nativePage != nil else { return [] }
        if let rows = pages.navigationRows(columns: gridColumns) { return rows.filter { !$0.isEmpty } }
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
        guard let id = keySelection, let v = navigationRows().flatMap({ $0 }).first(where: { $0.id == id }) else { return }
        keySelection = nil
        open(v)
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
