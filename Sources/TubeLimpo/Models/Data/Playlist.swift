import Foundation

/// Cabeçalho de uma playlist (página nativa)
struct PlaylistInfo: Equatable, Sendable {
    var title = ""
    var owner = ""             // "de Música"
    var ownerPath: String?     // canal de quem a fez
    var ownerAvatar: URL?
    var facts: [String] = []   // "Privada", "182 vídeos", "1 M visualizações"
    var about = ""
    var cover: URL?

    /// Capa em grande: a que vem no cabeçalho tem 336 px; a do vídeo de onde saiu chega aos 1280
    var covers: [URL] {
        guard let cover else { return [] }
        let p = cover.pathComponents
        guard cover.host()?.hasSuffix("ytimg.com") == true, let i = p.firstIndex(of: "vi"), i + 1 < p.count else { return [cover] }
        return [Video.fallbackThumb(p[i + 1]), cover]
    }
}

/// Vídeos seguidos com um título por cima ("Hoje", "Ontem", "Quinta-feira"…)
struct VideoSection: Identifiable, Equatable {
    let id: String
    let title: String
    var videos: [Video]

    /// O Histórico por dias, com os nomes que o YouTube dá. nil se nenhum vídeo trouxer o dia
    static func byDay(_ videos: [Video]) -> [VideoSection]? {
        var out: [VideoSection] = []
        for v in videos {
            // sem dia: continua o anterior (a página seguinte pode começar a meio de um dia)
            guard let day = v.day ?? out.last?.title else { return nil }
            if out.last?.title == day { out[out.count - 1].videos.append(v); continue }
            let n = out.filter { $0.title == day }.count
            out.append(VideoSection(id: n == 0 ? day : "\(day)#\(n)", title: day, videos: [v]))
        }
        return out.isEmpty ? nil : out
    }
}
