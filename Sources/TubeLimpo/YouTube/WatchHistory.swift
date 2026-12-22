import Foundation
import WebKit

/// Guarda no histórico do YouTube os vídeos vistos no leitor leve, com o tempo visto.
/// O leitor leve é um embed dentro de uma página da app; para o WebKit é um contexto de terceiros, por isso
/// não leva os cookies da sessão e o YouTube não regista nada. Aqui faz-se o que o site faz:
///  1. depois de alguns segundos a tocar, pede o leitor com a sessão e chama o endereço de registo
///     (playbackTracking.videostatsPlaybackUrl) → o vídeo entra no histórico;
///  2. enquanto toca, envia o tempo visto (videostatsWatchtimeUrl: troço visto, posição, duração) a cada 20 s,
///     ao pausar, ao saltar e ao mudar de vídeo → a barra vermelha e o "Continuar a ver" ficam certos
///     no telemóvel e na TV.
/// Se o histórico estiver pausado na conta, o YouTube ignora. Os cookies só vão para endereços do YouTube.
@MainActor
final class WatchHistory {
    static let shared = WatchHistory()
    static let minimumSeconds = 3.0
    static let interval: TimeInterval = 20

    private struct Session {
        let id: String
        let cpn: String
        let watchtime: String?
        let cookies: String
        let started = Date()
        var segmentStart: Double
        var lastTime: Double
        var lastPaused = false
        var lastSent = Date()
        var duration: Double
    }
    private var marked: Set<String> = []
    private var session: Session?
    /// O último vídeo que começou a ser registado (a resposta do YouTube pode chegar depois de se mudar de vídeo)
    private var pending: String?

    /// Chamado a cada atualização do leitor
    func observe(videoId: String, time: Double, duration: Double, paused: Bool, store: WKWebsiteDataStore) {
        if let s = session, s.id != videoId { finish() }
        // mudou de vídeo antes de o YouTube responder: o anterior volta a contar quando se regressar a ele
        if marked.contains(where: { $0 != videoId }) { marked.formIntersection([videoId]) }
        if session == nil {
            guard !paused, time >= Self.minimumSeconds, !marked.contains(videoId) else { return }
            marked.insert(videoId)
            pending = videoId
            Task { await start(videoId, time: time, duration: duration, store: store) }
            return
        }
        guard var s = session else { return }
        if duration > 0 { s.duration = duration }
        let now = Date()
        if paused != s.lastPaused {
            if paused { send(&s, end: s.lastTime, state: "paused") }   // pausou: fecha o troço
            else { s.segmentStart = time }                           // retomou: troço novo
        } else if !paused, abs(time - s.lastTime) > 4 {
            send(&s, end: s.lastTime, state: "playing")               // saltou: fecha o troço anterior
            s.segmentStart = time
        } else if !paused, now.timeIntervalSince(s.lastSent) >= Self.interval {
            send(&s, end: time, state: "playing")
            s.segmentStart = time
        }
        s.lastTime = time; s.lastPaused = paused
        session = s
    }

    /// Saiu do vídeo (outro vídeo, fechou o leitor ou a app): envia o último troço
    func finish() {
        guard var s = session else { return }
        session = nil
        pending = nil
        marked.remove(s.id)   // voltar a este vídeo mais tarde conta como reprodução nova (como no site)
        if !s.lastPaused { send(&s, end: s.lastTime, state: "paused", final: true) }
    }

    private func start(_ id: String, time: Double, duration: Double, store: WKWebsiteDataStore) async {
        let cookies = await store.httpCookieStore.allCookies().filter { $0.domain.hasSuffix("youtube.com") }
        guard cookies.contains(where: { $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" }) else { return } // sem sessão
        guard let data = try? await HomeFeed.signedPOST("player", body: ["videoId": id], store: store),
              let root = try? JSONSerialization.jsonObject(with: data),
              let base = Self.trackingURL(in: root, "videostatsPlaybackUrl") else {
            TestMode.log("HISTORICO sem endereço de registo"); return
        }
        let cpn = Self.newCPN()
        let header = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        if let url = Self.markURL(base, cpn: cpn) { fire(url, cookies: header, what: "HISTORICO") }
        // o leitor pode já ter mudado de vídeo enquanto se esperava pela resposta: então este fica só marcado
        // como visto (a sessão de tempo é do vídeo que está a tocar)
        guard session == nil, pending == id else { return }
        pending = nil
        session = Session(id: id, cpn: cpn, watchtime: Self.trackingURL(in: root, "videostatsWatchtimeUrl"),
                          cookies: header, segmentStart: time, lastTime: time, duration: duration)
    }

    private func send(_ s: inout Session, end: Double, state: String, final: Bool = false) {
        defer { s.lastSent = Date() }
        guard let base = s.watchtime, end > s.segmentStart + 0.5,
              let url = Self.watchtimeURL(base, cpn: s.cpn, start: s.segmentStart, end: end, duration: s.duration,
                                          state: state, elapsed: Date().timeIntervalSince(s.started), final: final) else { return }
        fire(url, cookies: s.cookies, what: "TEMPO \(Int(s.segmentStart))-\(Int(end)) \(state)\(final ? " final" : "")")
    }

    private func fire(_ url: URL, cookies: String, what: String) {
        if TestMode.isOn && TestMode.value("MARKWATCHED") != "1" {
            TestMode.log("\(what) (teste: não enviado) \(url.host() ?? "")"); return   // a conta dos testes é só de leitura
        }
        var req = URLRequest(url: url)
        req.setValue(HomeFeed.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(cookies, forHTTPHeaderField: "Cookie")
        req.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")
        req.httpShouldHandleCookies = false
        Task.detached {
            let code = ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode ?? 0
            await MainActor.run { TestMode.log("\(what) enviado \(code)") }
        }
    }

    // MARK: - Endereços

    nonisolated static func trackingURL(in root: Any, _ key: String) -> String? {
        let tracking = (root as? [String: Any])?["playbackTracking"] as? [String: Any]
        return (tracking?[key] as? [String: Any])?["baseUrl"] as? String
    }

    nonisolated static func playbackURL(in root: Any) -> String? { trackingURL(in: root, "videostatsPlaybackUrl") }

    /// Identificador da reprodução (16 carateres, como o site)
    nonisolated static func newCPN() -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        return String((0..<16).map { _ in chars.randomElement()! })
    }

    /// O endereço de registo com ver=2 e o identificador da reprodução.
    /// Só endereços https do YouTube: os cookies da sessão nunca vão para outro sítio.
    nonisolated static func markURL(_ base: String, cpn: String = newCPN()) -> URL? {
        with(base, ["ver": "2", "cpn": cpn])
    }

    /// Tempo visto: o troço [st, et], a posição (cmt), a duração e o estado
    nonisolated static func watchtimeURL(_ base: String, cpn: String, start: Double, end: Double, duration: Double,
                                         state: String, elapsed: Double, final: Bool) -> URL? {
        func f(_ v: Double) -> String { String(format: "%.3f", max(0, v)) }
        var p = ["ver": "2", "cpn": cpn, "st": f(start), "et": f(end), "cmt": f(end), "state": state, "rt": f(elapsed)]
        if duration > 0 { p["len"] = f(duration) }
        if final { p["final"] = "1" }
        return with(base, p)
    }

    nonisolated private static func with(_ base: String, _ params: [String: String]) -> URL? {
        guard var c = URLComponents(string: base), c.scheme == "https",
              let h = c.host?.lowercased(), h == "youtube.com" || h.hasSuffix(".youtube.com") else { return nil }
        var items = (c.queryItems ?? []).filter { params[$0.name] == nil }
        items += params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        c.queryItems = items
        return c.url
    }
}
