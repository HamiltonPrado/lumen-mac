import SwiftUI

/// Canais que esta pessoa não quer ver nas recomendações (Início, categorias, pesquisa, "A seguir").
/// As listas dela (subscrições, histórico, Ver mais tarde) e a página do próprio canal não são filtradas.
@MainActor
final class ChannelBlocklist: ObservableObject {
    static let shared = ChannelBlocklist()

    struct Entry: Codable, Hashable, Identifiable {
        var name: String
        var path: String?
        var id: String { path ?? name }
    }

    @Published private(set) var entries: [Entry] = []
    private let key = "blockedChannels"
    private let defaults = TestMode.defaults

    private init() {
        if let d = defaults.data(forKey: key), let e = try? JSONDecoder().decode([Entry].self, from: d) { entries = e }
    }

    private static func norm(_ s: String) -> String { PersonalLibrary.normalize(s.trimmingCharacters(in: .whitespaces)) }

    func isBlocked(_ v: Video) -> Bool {
        guard !entries.isEmpty, !v.channel.isEmpty || v.channelPath != nil else { return false }
        let n = Self.norm(v.channel)
        return entries.contains { e in
            (e.path != nil && e.path == v.channelPath) || (!n.isEmpty && Self.norm(e.name) == n)
        }
    }

    /// Tira os vídeos de canais bloqueados (as listas próprias não passam por aqui)
    func filter(_ videos: [Video]) -> [Video] { entries.isEmpty ? videos : videos.filter { !isBlocked($0) } }

    func block(name: String, path: String?) {
        guard !name.isEmpty || path != nil else { return }
        let e = Entry(name: name, path: path)
        guard !entries.contains(where: { $0.id == e.id || Self.norm($0.name) == Self.norm(name) }) else { return }
        entries.append(e)
        save()
    }

    func unblock(_ e: Entry) {
        entries.removeAll { $0.id == e.id }
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(entries) { defaults.set(d, forKey: key) }
    }
}
