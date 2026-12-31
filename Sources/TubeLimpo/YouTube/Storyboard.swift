import Foundation
import WebKit

/// Miniaturas da barra de tempo ("storyboard" do YouTube): folhas de imagens com vários fotogramas
/// pequenos (ex.: 5×5 de 160×90), um a cada poucos segundos. Vêm descritas numa linha "spec":
/// `URL com $L/$N | largura#altura#total#colunas#linhas#intervalo(ms)#nome#assinatura | …` (um nível por tamanho).
struct Storyboard: Sendable, Equatable {
    let urlTemplate: String     // com $L (nível) e $N (nome da folha)
    let level: Int
    let width: Int, height: Int
    let count: Int, cols: Int, rows: Int
    let intervalMs: Int
    let name: String            // "M$M" → M0, M1…
    let sigh: String

    /// Lê o spec e escolhe o maior nível até 320 de largura (imagens mais nítidas na pré-visualização)
    static func parse(_ spec: String) -> Storyboard? {
        let parts = spec.components(separatedBy: "|")
        guard parts.count > 1 else { return nil }
        var best: Storyboard?
        for (i, lv) in parts.dropFirst().enumerated() {
            let f = lv.components(separatedBy: "#")
            guard f.count >= 8, let w = Int(f[0]), let h = Int(f[1]), let n = Int(f[2]),
                  let c = Int(f[3]), let r = Int(f[4]), let iv = Int(f[5]), 
                  (1...10_000_000).contains(iv), (1...100).contains(c), (1...100).contains(r), n > 0, w > 0, h > 0, w <= 320, h <= 10_000 else { continue }
            let sb = Storyboard(urlTemplate: parts[0], level: i, width: w, height: h, count: n, cols: c, rows: r,
                                intervalMs: iv, name: f[6], sigh: f[7])
            if best == nil || w > best!.width { best = sb }
        }
        return best
    }

    /// Procura o spec no HTML da página do vídeo
    static func from(html: String) -> Storyboard? {
        guard let r = html.range(of: #""playerStoryboardSpecRenderer":\{"spec":"([^"]+)""#, options: .regularExpression) else { return nil }
        var spec = String(html[r]).components(separatedBy: "\"spec\":\"").last ?? ""
        spec.removeLast()   // a aspa final
        spec = spec.replacingOccurrences(of: "\\u0026", with: "&").replacingOccurrences(of: "\\/", with: "/")
        return parse(spec)
    }

    /// Folha e posição do fotograma para o tempo t (segundos)
    func frame(at t: Double) -> (url: URL, col: Int, row: Int)? {
        guard abs(t) < 1e9, cols > 0, rows > 0, count > 0, intervalMs > 0 else { return nil }
        let index = min(count - 1, max(0, Int(t * 1000) / intervalMs))
        let perSheet = cols * rows
        let sheet = index / perSheet, inSheet = index % perSheet
        let n = name.replacingOccurrences(of: "$M", with: String(sheet))
        var s = urlTemplate.replacingOccurrences(of: "$L", with: String(level)).replacingOccurrences(of: "$N", with: n)
        s += (s.contains("?") ? "&" : "?") + "sigh=" + (sigh.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? sigh)
        guard let u = URL(string: s) else { return nil }
        return (u, inSheet % cols, inSheet / cols)
    }
}


/// Miniaturas de qualquer vídeo, para a pré-visualização dos cartões. Vêm da API do leitor com a sessão
/// (sem sessão o YouTube responde "UNPLAYABLE" e não as manda). Uma vez por vídeo, guardadas em memória.
@MainActor
final class StoryboardCache {
    static let shared = StoryboardCache()
    private var known: [String: Storyboard?] = [:]
    private var inflight: [String: Task<Storyboard?, Never>] = [:]

    func storyboard(_ id: String, store: WKWebsiteDataStore) async -> Storyboard? {
        if let k = known[id] { return k }
        if let t = inflight[id] { return await t.value }
        let task = Task<Storyboard?, Never> {
            guard let data = try? await HomeFeed.signedPOST("player", body: ["videoId": id], store: store),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let spec = ((root["storyboards"] as? [String: Any])?["playerStoryboardSpecRenderer"] as? [String: Any])?["spec"] as? String
            else { return nil }
            return Storyboard.parse(spec)
        }
        inflight[id] = task
        let sb = await task.value
        inflight[id] = nil
        if known.count > 500 { known.removeAll() }
        known[id] = sb
        return sb
    }
}
