import Foundation

/// Uma fila do modo sofá
struct CouchRow: Identifiable {
    let id: String
    let title: String
    let videos: [Video]
    /// As filas da grelha partilham a coluna: ao descer fica-se no mesmo sítio
    var grid = false
    var memory: String { grid ? "grid" : id }
}

/// A grelha do modo sofá: tudo junto, sem categorias
enum CouchGrid {
    /// Duas recomendações, um vídeo das outras listas (à vez), e assim por diante. Sem repetidos.
    static func mix(_ main: [Video], with others: [[Video]], then more: [Video], without hidden: Set<String> = []) -> [Video] {
        var seen = hidden
        let keep = { (l: [Video]) in l.filter { !$0.isShort && !$0.isUpcoming && !hidden.contains($0.id) } }
        let first = keep(main)
        var side: [Video] = []
        let lists = others.map(keep)
        for i in 0..<(lists.map(\.count).max() ?? 0) { for l in lists where i < l.count { side.append(l[i]) } }
        var out: [Video] = []
        var a = 0, b = 0
        while a < first.count || b < side.count {
            for _ in 0..<2 where a < first.count { out.append(first[a]); a += 1 }
            if b < side.count { out.append(side[b]); b += 1 }
        }
        return (out + keep(more)).filter { seen.insert($0.id).inserted }   // as páginas novas vão sempre no fim: nada muda de sítio
    }

    static func rows(_ videos: [Video], columns: Int, title: String) -> [CouchRow] {
        let n = max(1, columns)
        return stride(from: 0, to: videos.count, by: n).map { i in
            CouchRow(id: "grid-\(i / n)", title: i == 0 ? title : "", videos: Array(videos[i..<min(i + n, videos.count)]), grid: true)
        }
    }
}

/// O cartão escolhido no modo sofá. Cada fila lembra-se de onde se ficou, como numa televisão.
struct CouchFocus: Equatable {
    private(set) var row = 0
    /// O vídeo escolhido pela pessoa: se a lista mudar por baixo, é ele que conta e não a posição
    private var chosen: String?
    private var columns: [String: Int] = [:]

    func row(in rows: [CouchRow]) -> Int { min(max(0, row), max(0, rows.count - 1)) }

    func column(of r: CouchRow) -> Int { min(columns[r.memory] ?? 0, max(0, r.videos.count - 1)) }

    func video(in rows: [CouchRow]) -> Video? {
        guard !rows.isEmpty else { return nil }
        let r = rows[row(in: rows)]
        return r.videos.isEmpty ? nil : r.videos[column(of: r)]
    }

    mutating func move(dx: Int, dy: Int, in rows: [CouchRow]) {
        guard !rows.isEmpty else { return }
        row = min(max(0, row(in: rows) + dy), rows.count - 1)
        let r = rows[row]
        if dx != 0 { columns[r.memory] = min(max(0, column(of: r) + dx), max(0, r.videos.count - 1)) }
        chosen = video(in: rows)?.id
    }

    mutating func select(row i: Int, column c: Int, in rows: [CouchRow]) {
        guard rows.indices.contains(i) else { return }
        row = i
        columns[rows[i].memory] = c
        chosen = video(in: rows)?.id
    }

    /// As filas mudaram (o Início recarregou, a janela mudou de largura): volta ao mesmo vídeo, se ainda lá estiver
    mutating func follow(_ rows: [CouchRow]) {
        guard let chosen, video(in: rows)?.id != chosen else { return }
        for (i, r) in rows.enumerated() {
            if let c = r.videos.firstIndex(where: { $0.id == chosen }) { select(row: i, column: c, in: rows); return }
        }
        self = CouchFocus()   // já não existe: do princípio, em vez de ficar perdido no meio de outra lista
    }
}
