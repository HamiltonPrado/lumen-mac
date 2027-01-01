import Foundation
import Testing
@testable import TubeLimpo

/// Respostas reais do YouTube (sem sessão), guardadas em Fixtures/. Se o YouTube mudar o formato,
/// atualizar com `Tests/update-fixtures.sh` e ver o que deixou de passar.
enum Fixture {
    static func text(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }
    static func json(_ name: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(text(name).utf8))
    }
}

/// O que um vídeo lido do YouTube tem de ter para aparecer bem num cartão
func expectUsable(_ videos: [Video], atLeast n: Int, _ where_: String, needsChannel: Bool = true, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(videos.count >= n, "\(where_): só \(videos.count) vídeos", sourceLocation: sourceLocation)
    for v in videos {
        #expect(v.id.count == 11 || v.playlistId != nil, "\(where_): id estranho '\(v.id)'", sourceLocation: sourceLocation)
        #expect(!v.title.isEmpty, "\(where_): vídeo \(v.id) sem título", sourceLocation: sourceLocation)
    }
    let withChannel = videos.filter { !$0.channel.isEmpty }.count
    #expect(!needsChannel || withChannel * 10 >= videos.count * 8, "\(where_): \(withChannel)/\(videos.count) com canal", sourceLocation: sourceLocation)
    let withMeta = videos.filter { !$0.meta.isEmpty }.count
    #expect(withMeta * 10 >= videos.count * 7, "\(where_): \(withMeta)/\(videos.count) com visualizações/data", sourceLocation: sourceLocation)
    #expect(Set(videos.map(\.id)).count == videos.count, "\(where_): vídeos repetidos", sourceLocation: sourceLocation)
    let withThumb = videos.filter { $0.thumbnail != nil }.count
    #expect(withThumb * 20 >= videos.count * 19, "\(where_): \(withThumb)/\(videos.count) com miniatura", sourceLocation: sourceLocation)
    let withDuration = videos.filter { $0.badge?.contains(":") == true }.count
    #expect(withDuration * 10 >= videos.count * 4, "\(where_): \(withDuration)/\(videos.count) com duração", sourceLocation: sourceLocation)
    for v in videos { expectNotGlued(v.meta, where_, sourceLocation: sourceLocation) }
}

/// "21,5 M1,8 mil": o YouTube trocou o separador por ícones e os números ficaram colados
func expectNotGlued(_ s: String, _ where_: String, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(HealthReport.glued(s) == nil, "\(where_): números colados em '\(s)'", sourceLocation: sourceLocation)
}

/// Subscritores, visualizações…: um número com palavras, e nada colado
func expectReadableStat(_ s: String, _ where_: String, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(HealthReport.readableStat(s), "\(where_): '\(s)' não se lê bem", sourceLocation: sourceLocation)
}
