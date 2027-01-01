import Foundation

/// Uma TV (ou outro aparelho) com a app do YouTube, para onde se pode mandar um vídeo.
struct CastScreen: Codable, Hashable, Identifiable, Sendable {
    var id: String { screenId ?? appURL ?? castService ?? name }
    var name: String
    /// Identificador do YouTube na TV (só existe com a app do YouTube aberta ou já associada)
    var screenId: String?
    /// Endereço DIAL da app do YouTube na TV (descoberta na rede; permite abrir a app)
    var appURL: String?
    /// Nome na rede de uma Android TV / Chromecast (Google Cast; também permite abrir a app)
    var castService: String? = nil

    /// Está (ou esteve) na rede: o Lumen consegue abrir lá o YouTube
    var canOpenYouTube: Bool { appURL != nil || castService != nil }

    /// O mesmo aparelho, por qualquer uma das formas de o reconhecer
    func isSame(as o: CastScreen) -> Bool {
        screenId != nil && screenId == o.screenId || appURL != nil && appURL == o.appURL
            || castService != nil && castService == o.castService
    }

    private var host: String? { appURL.flatMap { URL(string: $0)?.host() } }

    /// O que se encontrou na rede + as TVs guardadas, sem repetir. Com a app do YouTube fechada a TV não diz
    /// o screenId: reconhece-se pelo endereço (senão a mesma TV aparecia duas vezes). Fica o nome que a pessoa deu.
    static func merge(found: [CastScreen], saved: [CastScreen]) -> [CastScreen] {
        var out: [CastScreen] = []
        for var f in joined(found) {
            if let s = saved.first(where: { $0.isSame(as: f) })
                // algumas (LG) mudam de porta ao ligar: com a app fechada, reconhece-se pelo endereço na rede
                ?? (f.screenId == nil ? saved.first { $0.host != nil && $0.host == f.host } : nil) {
                f.name = s.name
                f.screenId = f.screenId ?? s.screenId
                f.appURL = f.appURL ?? s.appURL
                f.castService = f.castService ?? s.castService
            }
            if !out.contains(where: { $0.id == f.id }) { out.append(f) }
        }
        // as já usadas primeiro, pela ordem em que foram usadas
        let known = saved.map { s in out.first { $0.id == s.id || $0.isSame(as: s) } ?? s }
        return known + out.filter { o in !known.contains { $0.id == o.id } }
    }

    /// Algumas Android TV respondem às duas procuras (DIAL e Google Cast), com o mesmo nome: ficam numa só.
    /// Com nomes repetidos não se adivinha qual é qual.
    private static func joined(_ found: [CastScreen]) -> [CastScreen] {
        var out = found
        for c in found where c.castService != nil && c.appURL == nil {
            let twins = found.filter { $0.name.lowercased() == c.name.lowercased() && $0 != c }
            guard twins.count == 1, twins[0].castService == nil, let i = out.firstIndex(of: twins[0]) else { continue }
            out[i].castService = c.castService
            out.removeAll { $0 == c }
        }
        return out
    }
}
