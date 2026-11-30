import Foundation

/// O vídeo que estava a tocar quando a app fechou (para "Continuar: título · 12:34" ao abrir).
/// Guarda-se a cada poucos segundos enquanto o vídeo toca; apaga-se quando se sai do vídeo ou ele acaba.
enum LastSession {
    struct Saved: Codable {
        var id: String, title: String, channel: String
        var thumb: String?, channelPath: String?
        var time: Double, duration: Double

        var video: Video {
            Video(id: id, playlistId: nil, title: title, channel: channel, meta: "", badge: nil,
                  thumbnail: thumb.flatMap(URL.init(string:)) ?? Video.fallbackThumb(id), avatar: nil, progress: nil,
                  channelPath: channelPath)
        }
    }

    private static let key = "lastSession"
    private static var defaults: UserDefaults { TestMode.defaults }

    static func save(_ v: Video, time: Double, duration: Double) {
        guard !v.title.isEmpty, duration > 0 else { return }
        let s = Saved(id: v.id, title: v.title, channel: v.channel, thumb: v.thumbnail?.absoluteString,
                      channelPath: v.channelPath, time: time, duration: duration)
        if let d = try? JSONEncoder().encode(s) { defaults.set(d, forKey: key) }
    }

    static func clear() { defaults.removeObject(forKey: key) }

    /// O que vale a pena oferecer: a meio do vídeo (não no início nem no fim)
    static func load() -> Saved? {
        guard let d = defaults.data(forKey: key), let s = try? JSONDecoder().decode(Saved.self, from: d),
              s.time > 15, s.time < s.duration - 15 else { return nil }
        return s
    }
}
