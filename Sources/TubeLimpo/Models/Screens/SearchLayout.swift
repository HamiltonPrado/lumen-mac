import Foundation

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
