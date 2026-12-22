import Foundation

/// Ordem e filtros de uma playlist. Só mudam o que se vê na app: a ordem guardada no YouTube fica igual.
struct PlaylistFilter: Equatable {
    enum Order: CaseIterable {
        case list, reversed, newest, oldest, shortest, longest

        var title: String {
            switch self {
            case .list: L("Ordem da playlist")
            case .reversed: L("Do fim para o início")
            case .newest: L("Publicados há menos tempo")
            case .oldest: L("Publicados há mais tempo")
            case .shortest: L("Mais curtos primeiro")
            case .longest: L("Mais longos primeiro")
            }
        }
    }

    enum Length: CaseIterable {
        case any, short, medium, long

        var title: String {
            switch self {
            case .any: L("Qualquer duração")
            case .short: L("Até 10 minutos")
            case .medium: L("10 a 30 minutos")
            case .long: L("Mais de 30 minutos")
            }
        }

        func contains(_ s: Int) -> Bool {
            switch self {
            case .any: true
            case .short: s <= 600
            case .medium: s > 600 && s <= 1800
            case .long: s > 1800
            }
        }
    }

    var order = Order.list
    var length = Length.any
    var unwatched = false

    var isDefault: Bool { self == PlaylistFilter() }

    func apply(_ videos: [Video], watched: (Video) -> Bool) -> [Video] {
        if isDefault { return videos }
        let kept = videos.filter { v in
            (length == .any || v.seconds.map(length.contains) ?? false) && !(unwatched && watched(v))
        }
        switch order {
        case .list: return kept
        case .reversed: return kept.reversed()
        case .newest: return Self.sorted(kept, by: { VideoAge.hours($0.meta) }, up: true)
        case .oldest: return Self.sorted(kept, by: { VideoAge.hours($0.meta) }, up: false)
        case .shortest: return Self.sorted(kept, by: { $0.seconds.map(Double.init) }, up: true)
        case .longest: return Self.sorted(kept, by: { $0.seconds.map(Double.init) }, up: false)
        }
    }

    /// Os iguais ficam pela ordem da playlist; os que não têm o dado (diretos, vídeos privados) vão para o fim
    private static func sorted(_ list: [Video], by value: (Video) -> Double?, up: Bool) -> [Video] {
        list.enumerated().map { (i: $0.offset, v: $0.element, k: value($0.element)) }.sorted { a, b in
            guard let x = a.k, let y = b.k else { return a.k == nil && b.k == nil ? a.i < b.i : a.k != nil }
            return x == y ? a.i < b.i : up ? x < y : x > y
        }.map(\.v)
    }
}

extension Video {
    /// Duração, lida da etiqueta ("12:34", "1:02:33"); nil nos diretos e nas playlists
    var seconds: Int? {
        guard let parts = badge?.split(separator: ":"), (2...3).contains(parts.count) else { return nil }
        let n = parts.compactMap { Int($0) }
        return n.count == parts.count ? n.reduce(0) { $0 * 60 + $1 } : nil
    }
}
