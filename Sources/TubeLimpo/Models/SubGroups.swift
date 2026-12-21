import Foundation
import SwiftUI

/// Um grupo de canais subscritos ("Música", "Tecnologia"…). Fica só neste Mac: não mexe na conta do YouTube.
struct SubGroup: Codable, Identifiable, Equatable, Sendable {
    var id = UUID().uuidString
    var name: String
    var channels: [String]   // ids "UC…"
}

@MainActor
final class SubGroups: ObservableObject {
    static let shared = SubGroups()
    @Published private(set) var groups: [SubGroup] = []
    private let defaults = TestMode.defaults

    init() {
        if let d = defaults.data(forKey: Pref.subGroups), let g = try? JSONDecoder().decode([SubGroup].self, from: d) { groups = g }
    }

    /// Cria ou substitui (mesmo id)
    func save(_ g: SubGroup) {
        if let i = groups.firstIndex(where: { $0.id == g.id }) { groups[i] = g } else { groups.append(g) }
        store()
    }

    func delete(_ g: SubGroup) { groups.removeAll { $0.id == g.id }; store() }

    func toggle(_ channel: SubChannel, in g: SubGroup) {
        guard let i = groups.firstIndex(where: { $0.id == g.id }) else { return }
        if let j = groups[i].channels.firstIndex(of: channel.id) { groups[i].channels.remove(at: j) } else { groups[i].channels.append(channel.id) }
        store()
    }

    private func store() { if let d = try? JSONEncoder().encode(groups) { defaults.set(d, forKey: Pref.subGroups) } }
}

/// Para reconhecer de que canal é um vídeo do feed: pelo endereço ("/@nome" ou "/channel/UC…"), senão pelo nome
struct ChannelMatcher: Equatable {
    private var paths: Set<String> = []
    private var names: Set<String> = []

    init(_ channels: [SubChannel]) {
        for c in channels { paths.insert(c.path.lowercased()); paths.insert("/channel/" + c.id.lowercased()); names.insert(c.name) }
    }

    func matches(_ v: Video) -> Bool {
        if let p = v.channelPath?.lowercased() { return paths.contains(p) }
        return names.contains(v.channel)
    }
}
