import Foundation

/// Posição de cada vídeo visto, para continuar onde se ficou (guardado neste Mac).
@MainActor
enum ResumeStore {
    private static var account = Accounts.activeId
    private static var key: String { Accounts.key("resumePositions", account) }   // [videoId: [tempo, duração, quando]]
    private static let limit = 400
    /// Em modo de teste usa um domínio à parte, para não mexer no histórico real
    private static let defaults = TestMode.defaults
    private static var cache = read()
    private static func read() -> [String: [Double]] { defaults.dictionary(forKey: key) as? [String: [Double]] ?? [:] }

    static func accountChanged() { account = Accounts.activeId; cache = read() }
    static func erase() { cache = [:]; defaults.removeObject(forKey: key) }

    /// Vídeos a partir desta duração continuam onde se ficou (as músicas costumam ter menos)
    static let minimumDuration: Double = 4 * 60

    /// Canais de música (oficiais, "- Topic", VEVO): as músicas começam sempre do início
    static func isMusicChannel(_ channel: String) -> Bool {
        let c = channel.lowercased()
        return c.hasSuffix(" - topic") || c.hasSuffix(" - tema") || c.contains("vevo")
    }

    /// Vale a pena continuar a meio? (não em músicas, nem perto do início ou do fim)
    static func worthResuming(at t: Double, duration: Double, channel: String) -> Bool {
        duration >= minimumDuration && !isMusicChannel(channel) && t > 20 && t < duration - 20
    }

    /// Posição guardada neste Mac (só se valer a pena retomar)
    static func position(_ id: String, channel: String = "") -> Double? {
        guard let e = cache[id], e.count >= 2, worthResuming(at: e[0], duration: e[1], channel: channel) else { return nil }
        return e[0]
    }

    /// Fração vista (0…1), para a barra de progresso dos cartões
    static func fraction(_ id: String) -> Double? {
        guard let e = cache[id], e.count >= 2, e[1] > 0 else { return nil }
        let f = e[0] / e[1]
        return f > 0.02 ? min(f, 1) : nil
    }

    /// Minutos que faltam ver de um vídeo deixado a meio
    static func minutesLeft(_ id: String) -> Int? {
        guard let f = fraction(id), f < 1, let e = cache[id] else { return nil }
        return max(1, Int(((e[1] - e[0]) / 60).rounded()))
    }

    static func save(id: String, time: Double, duration: Double) {
        guard duration > 60 else { return }                 // vídeos curtos não precisam
        if time > duration - 20 {                           // acabou: marca como visto
            cache[id] = [duration, duration, Date().timeIntervalSince1970]
        } else {
            cache[id] = [time, duration, Date().timeIntervalSince1970]
        }
        if cache.count > limit {                            // esquece os mais antigos
            for (k, _) in cache.sorted(by: { ($0.value.last ?? 0) < ($1.value.last ?? 0) }).prefix(cache.count - limit) {
                cache[k] = nil
            }
        }
        defaults.set(cache, forKey: key)
    }

    static func has(_ id: String) -> Bool { cache[id] != nil }

    static func forget(_ id: String) {
        cache[id] = nil
        defaults.set(cache, forKey: key)
    }
}
