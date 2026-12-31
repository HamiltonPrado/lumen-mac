import Foundation
import WebKit

/// De onde vêm os Shorts: os do Início e das Subscrições para começar, e depois a "sequência"
/// do YouTube (reel/reel_watch_sequence), que vai dando mais Shorts parecidos sem fim.
enum ShortsFeed {
    /// Primeiros Shorts e o parâmetro da sequência
    @MainActor
    static func seed(store: WKWebsiteDataStore) async -> (videos: [Video], sequence: String?) {
        let (cookie, _) = await HomeFeed.cookieHeader(from: store)
        var videos: [Video] = [], sequence: String?
        for path in ["/", "/feed/subscriptions"] {
            guard let root = try? await HomeFeed.fetchRoot(path: path, cookie: cookie) else { continue }
            let r = await Task.detached(priority: .userInitiated) { HomeFeed.parseShorts(root) }.value
            videos += r.videos.filter { v in !videos.contains { $0.id == v.id } }
            sequence = sequence ?? r.sequence
            if videos.count >= 12 { break }
        }
        return (videos, sequence)
    }

    /// Mais Shorts a partir de `sequenceParams` (ou do token devolvido no pedido anterior)
    @MainActor
    static func more(_ token: String, store: WKWebsiteDataStore) async -> (videos: [Video], next: String?) {
        guard let data = try? await HomeFeed.signedPOST("reel/reel_watch_sequence", body: ["sequenceParams": token], store: store),
              let root = try? JSONSerialization.jsonObject(with: data) else { return ([], nil) }
        return await Task.detached(priority: .userInitiated) { HomeFeed.parseShortsSequence(root) }.value
    }
}

extension HomeFeed {
    /// `sequenceParams` para continuar a partir de um Short qualquer (o mesmo que o YouTube põe nos
    /// Shorts do Início: protobuf com o id no campo 1 e o tipo de sequência a seguir)
    nonisolated static func shortSequenceParams(for id: String) -> String {
        let raw = Array(id.utf8.prefix(127))   // o tamanho vai num só byte
        var b: [UInt8] = [0x0a, UInt8(raw.count)] + raw
        b += [0x2a, 0x02, 0x18, 0x05, 0x50, 0x19, 0x68, 0x00]
        return Data(b).base64EncodedString()
    }
}
