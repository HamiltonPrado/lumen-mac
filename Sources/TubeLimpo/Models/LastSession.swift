import Foundation

/// O vídeo que estava a tocar quando a app fechou (para "Continuar: título · 12:34" ao abrir).
/// Guarda-se a cada poucos segundos enquanto o vídeo toca; apaga-se quando se sai do vídeo ou ele acaba.
@MainActor
enum LastSession {
    struct Saved: Codable {
        var id: String, title: String, channel: String
        var thumb: String?, channelPath: String?
        var time: Double, duration: Double
        /// A lista que estava a tocar (Mix ou playlist). A fila só vem de versões antigas: agora está no QueueStore
        var list: SavedList? = nil
        var userQueue: [Item]? = nil

        /// Quantas músicas faltam na lista, para o cartão "Continuar"
        var listRemaining: Int {
            guard let l = list, let i = l.items.firstIndex(where: { $0.id == id }) else { return 0 }
            return l.items.count - i - 1
        }

        var video: Video {
            Video(id: id, playlistId: nil, title: title, channel: channel, meta: "", badge: nil,
                  thumbnail: thumb.flatMap(URL.init(string:)) ?? Video.fallbackThumb(id), avatar: nil, progress: nil,
                  channelPath: channelPath)
        }
    }

    /// Um vídeo da lista, só com o que o ecrã precisa
    struct Item: Codable {
        var id: String, title: String, channel: String
        var thumb: String?, channelPath: String?, badge: String?

        init(_ v: Video) {
            id = v.id; title = v.title; channel = v.channel
            thumb = v.thumbnail?.absoluteString; channelPath = v.channelPath; badge = v.badge
        }

        var video: Video {
            Video(id: id, playlistId: nil, title: title, channel: channel, meta: "", badge: badge,
                  thumbnail: thumb.flatMap(URL.init(string:)) ?? Video.fallbackThumb(id), avatar: nil, progress: nil,
                  channelPath: channelPath)
        }
    }

    struct SavedList: Codable {
        var listId: String?, title: String, isMix: Bool
        var items: [Item]
    }

    private static var key: String { Accounts.key("lastSession", Accounts.activeId) }
    private static var defaults: UserDefaults { TestMode.defaults }

    static func save(_ v: Video, time: Double, duration: Double, list: SavedList? = nil) {
        guard !v.title.isEmpty, duration > 0 else { return }
        let s = Saved(id: v.id, title: v.title, channel: v.channel, thumb: v.thumbnail?.absoluteString,
                      channelPath: v.channelPath, time: time, duration: duration,
                      list: list)
        if let d = try? JSONEncoder().encode(s) { defaults.set(d, forKey: key) }
    }

    static func clear() { defaults.removeObject(forKey: key) }

    /// O que vale a pena oferecer: a meio do vídeo (não no início nem no fim)
    static func load(account: String? = nil) -> Saved? {
        guard let d = defaults.data(forKey: account.map { Accounts.key("lastSession", $0) } ?? key), let s = try? JSONDecoder().decode(Saved.self, from: d),
              s.time > 15, s.time < s.duration - 15 else { return nil }
        return s
    }
}
