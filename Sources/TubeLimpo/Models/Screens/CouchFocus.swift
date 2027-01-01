import Foundation

/// Uma fila do modo sofá
struct CouchRow: Identifiable {
    let id: String
    let title: String
    let videos: [Video]
}

/// O cartão escolhido no modo sofá. Cada fila lembra-se de onde se ficou, como numa televisão.
struct CouchFocus: Equatable {
    private(set) var row = 0
    private var columns: [String: Int] = [:]

    func row(in rows: [CouchRow]) -> Int { min(max(0, row), max(0, rows.count - 1)) }

    func column(of r: CouchRow) -> Int { min(columns[r.id] ?? 0, max(0, r.videos.count - 1)) }

    func video(in rows: [CouchRow]) -> Video? {
        guard !rows.isEmpty else { return nil }
        let r = rows[row(in: rows)]
        return r.videos.isEmpty ? nil : r.videos[column(of: r)]
    }

    mutating func move(dx: Int, dy: Int, in rows: [CouchRow]) {
        guard !rows.isEmpty else { return }
        row = min(max(0, row(in: rows) + dy), rows.count - 1)
        guard dx != 0 else { return }
        let r = rows[row]
        columns[r.id] = min(max(0, column(of: r) + dx), max(0, r.videos.count - 1))
    }

    mutating func select(row i: Int, column c: Int, in rows: [CouchRow]) {
        guard rows.indices.contains(i) else { return }
        row = i
        columns[rows[i].id] = c
    }
}
