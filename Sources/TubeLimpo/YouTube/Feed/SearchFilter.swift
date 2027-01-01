import Foundation

/// Filtros da pesquisa (como os do YouTube): data, duração e tipo.
/// O YouTube recebe-os no parâmetro `sp`, um pequeno protobuf em base64 que montamos aqui.
struct SearchFilter: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case all, videos, shorts, channels, playlists, live }
    enum Upload: Int, CaseIterable, Sendable { case any = 0, hour = 1, today = 2, week = 3, month = 4, year = 5 }
    enum Length: Int, CaseIterable, Sendable { case any = 0, short = 1, long = 2, medium = 3 }

    var kind = Kind.all
    var upload = Upload.any
    var length = Length.any

    var isDefault: Bool { self == SearchFilter() }

    /// Para a chave da cache (cada combinação guarda os seus resultados)
    var code: String { "\(kind.rawValue)-\(upload.rawValue)-\(length.rawValue)" }

    /// Valor de `sp` (nil = sem filtros). Mensagem 2 { 1: data, 2: tipo (1 = vídeo, 3 = playlist, 9 = Short),
    /// 3: duração, 8: em direto }
    var sp: String? {
        var inner: [UInt8] = []
        if upload != .any { inner += [0x08, UInt8(upload.rawValue)] }
        if kind == .videos { inner += [0x10, 0x01] }
        if kind == .shorts { inner += [0x10, 0x09] }
        if kind == .playlists { inner += [0x10, 0x03] }
        if length != .any, kind.hasLength { inner += [0x18, UInt8(length.rawValue)] }
        if kind == .live { inner += [0x40, 0x01] }
        guard !inner.isEmpty else { return nil }
        return Data([0x12, UInt8(inner.count)] + inner).base64EncodedString()
    }

    /// Caminho de /results com os filtros
    func resultsPath(_ q: String) -> String {
        var c = URLComponents(string: "/results")!
        c.queryItems = [URLQueryItem(name: "search_query", value: q)]
        var path = c.string ?? "/results"
        if let sp, let enc = sp.addingPercentEncoding(withAllowedCharacters: .alphanumerics) { path += "&sp=" + enc }
        return path
    }
}

extension SearchFilter.Kind {
    /// A duração não se aplica a Shorts, canais e playlists
    var hasLength: Bool { self == .all || self == .videos || self == .live }

    var title: String {
        switch self {
        case .all: L("Tudo"); case .videos: L("Vídeos"); case .shorts: L("Shorts"); case .channels: L("Canais")
        case .playlists: L("Playlists"); case .live: L("Em direto")
        }
    }
}

extension SearchFilter.Upload {
    var title: String {
        switch self {
        case .any: L("Qualquer data"); case .hour: L("Última hora"); case .today: L("Hoje")
        case .week: L("Esta semana"); case .month: L("Este mês"); case .year: L("Este ano")
        }
    }
}

extension SearchFilter.Length {
    var title: String {
        switch self {
        case .any: L("Qualquer duração"); case .short: L("Menos de 4 min"); case .medium: L("4 a 20 min"); case .long: L("Mais de 20 min")
        }
    }
}
