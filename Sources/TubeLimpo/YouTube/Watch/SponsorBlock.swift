import CryptoKit
import SwiftUI

/// Partes de um vídeo marcadas pela comunidade do SponsorBlock (patrocínios, pedidos para subscrever…).
/// Privado: só se envia o início do hash do id do vídeo; o servidor devolve vários vídeos e a app escolhe o seu.
enum SponsorBlock {
    struct Segment: Sendable, Hashable, Identifiable {
        let id: String          // UUID do SponsorBlock
        let category: Category
        let start: Double
        let end: Double
    }

    enum Category: String, CaseIterable, Sendable {
        case sponsor, selfpromo, interaction, intro, outro, music_offtopic

        var title: String {
            switch self {
            case .sponsor: L("Patrocínios")
            case .selfpromo: L("Autopromoção (produtos, Patreon, outros canais)")
            case .interaction: L("Pedidos para gostar ou subscrever")
            case .intro: L("Introduções e animações de abertura")
            case .outro: L("Créditos e ecrãs finais")
            case .music_offtopic: L("Partes sem música em vídeos de música")
            }
        }

        /// Nome curto para o aviso "… saltado"
        var short: String {
            switch self {
            case .sponsor: L("Patrocínio")
            case .selfpromo: L("Autopromoção")
            case .interaction: L("Pedido para subscrever")
            case .intro: L("Introdução")
            case .outro: L("Final")
            case .music_offtopic: L("Parte sem música")
            }
        }

        /// Cores habituais do SponsorBlock (marcas na barra de tempo)
        var color: Color {
            switch self {
            case .sponsor: Color(red: 0, green: 0.83, blue: 0)
            case .selfpromo: Color(red: 1, green: 1, blue: 0)
            case .interaction: Color(red: 0.8, green: 0, blue: 1)
            case .intro: Color(red: 0, green: 1, blue: 1)
            case .outro: Color(red: 0.01, green: 0.01, blue: 0.93)
            case .music_offtopic: Color(red: 1, green: 0.6, blue: 0)
            }
        }

        /// Ligadas por omissão: as que quase ninguém quer ver
        var onByDefault: Bool { [.sponsor, .selfpromo, .interaction].contains(self) }
        var prefKey: String { "skip." + rawValue }

        var enabled: Bool {
            TestMode.defaults.bool(forKey: Pref.sponsorBlock) && TestMode.defaults.bool(forKey: prefKey)
        }
    }

    /// A parte ligada nas Definições em que se está neste tempo e que ainda não se saltou
    static func toSkip(at t: Double, in segments: [Segment], skipped: Set<String>) -> Segment? {
        segments.first { t >= $0.start && t < $0.end - 0.4 && !skipped.contains($0.id) && $0.category.enabled }
    }

    static func segments(videoId: String) async -> [Segment] {
        let prefix = SHA256.hash(data: Data(videoId.utf8)).map { String(format: "%02x", $0) }.joined().prefix(4)
        var c = URLComponents(string: "https://sponsor.ajay.app/api/skipSegments/\(prefix)")!
        let cats = "[" + Category.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ",") + "]"
        c.queryItems = [URLQueryItem(name: "categories", value: cats), URLQueryItem(name: "actionType", value: "skip")]
        guard let url = c.url else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        guard let (data, resp) = try? await LimitedData.load(req, limit: 4_000_000),
              (resp as? HTTPURLResponse)?.statusCode == 200,       // 404 = nenhum vídeo com este prefixo
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let mine = list.first(where: { ($0["videoID"] as? String) == videoId }) else { return [] }
        return (mine["segments"] as? [[String: Any]] ?? []).compactMap { s in
            guard let id = s["UUID"] as? String, let cat = (s["category"] as? String).flatMap(Category.init(rawValue:)),
                  let seg = s["segment"] as? [Double], seg.count == 2,
                  seg[0] >= 0, seg[1] > seg[0], seg[1] < PlayerState.maxTime else { return nil }
            return Segment(id: id, category: cat, start: seg[0], end: seg[1])
        }.sorted { $0.start < $1.start }
    }
}
