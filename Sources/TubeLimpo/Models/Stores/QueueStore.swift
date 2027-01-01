import Foundation

/// A fila "A seguir" desta pessoa, guardada neste Mac: volta quando a app abre outra vez.
/// Cada conta tem a sua.
@MainActor
enum QueueStore {
    nonisolated static let limit = 200
    private static func key(_ account: String) -> String { "userQueue." + account }

    static func load(_ account: String) -> [Video] {
        guard let d = TestMode.defaults.data(forKey: key(account)) else {
            // versões antigas: a fila só ia com o último vídeo
            return account == Accounts.defaultId ? (LastSession.load(account: account)?.userQueue ?? []).map(\.video) : []
        }
        return decode(d)
    }

    /// Vazia também se guarda: assim a fila esvaziada não volta
    static func save(_ queue: [Video], account: String) {
        if let d = encode(queue) { TestMode.defaults.set(d, forKey: key(account)) }
    }

    static func remove(_ account: String) { TestMode.defaults.removeObject(forKey: key(account)) }

    nonisolated static func encode(_ queue: [Video]) -> Data? {
        try? JSONEncoder().encode(queue.prefix(limit).map(LastSession.Item.init))
    }
    nonisolated static func decode(_ data: Data) -> [Video] {
        ((try? JSONDecoder().decode([LastSession.Item].self, from: data)) ?? []).map(\.video)
    }
}
