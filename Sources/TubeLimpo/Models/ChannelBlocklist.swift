import SwiftUI

/// Canais e palavras do título que esta pessoa não quer ver nas recomendações (Início, categorias, pesquisa, "A seguir").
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
    @Published private(set) var words: [String] = []
    private let wordsKey = "hiddenWords"
    private let key = "blockedChannels"
    private let defaults = TestMode.defaults

    private init() {
        if let d = defaults.data(forKey: key), let e = try? JSONDecoder().decode([Entry].self, from: d) { entries = e }
        words = defaults.stringArray(forKey: wordsKey) ?? []
    }

    private static func norm(_ s: String) -> String { PersonalLibrary.normalize(s.trimmingCharacters(in: .whitespaces)) }

    func isBlocked(_ v: Video) -> Bool {
        guard !entries.isEmpty, !v.channel.isEmpty || v.channelPath != nil else { return false }
        let n = Self.norm(v.channel)
        return entries.contains { e in
            (e.path != nil && e.path == v.channelPath) || (!n.isEmpty && Self.norm(e.name) == n)
        }
    }

    /// Tira os vídeos de canais e com palavras escondidas (as listas próprias não passam por aqui).
    /// `search`: o que se pesquisou. Quem procura mesmo uma palavra escondida quer vê-la.
    func filter(_ videos: [Video], search: String = "") -> [Video] {
        let words = search.isEmpty ? words : words.filter { !Self.title(search, has: $0) }
        guard !entries.isEmpty || !words.isEmpty else { return videos }
        return videos.filter { v in !isBlocked(v) && !words.contains { Self.title(v.title, has: $0) } }
    }

    // MARK: Palavras

    nonisolated private static func tokens(_ s: String) -> String {
        PersonalLibrary.normalize(s).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    /// Palavra inteira (ou frase), sem ligar a acentos nem maiúsculas; o plural simples também conta.
    /// "arte" não esconde "artesanato"
    nonisolated static func title(_ title: String, has word: String) -> Bool {
        let w = tokens(word), t = tokens(title)
        guard !w.isEmpty else { return false }
        // chinês, japonês e coreano escrevem-se sem espaços: basta estar lá
        if w.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) { return t.contains(w) }
        return " \(t) ".contains(" \(w) ") || " \(t) ".contains(" \(w)s ")
    }

    /// Aceita várias separadas por vírgulas. Devolve false se não juntou nenhuma
    @discardableResult
    func hide(words text: String) -> Bool {
        var all = words
        for w in text.split(whereSeparator: { ",;\n".contains($0) }) {
            let w = String(w.trimmingCharacters(in: .whitespaces).prefix(60)), t = Self.tokens(w)
            guard !t.isEmpty, all.count < 200, !all.contains(where: { Self.tokens($0) == t }) else { continue }
            all.append(w)
        }
        guard all != words else { return false }
        words = all
        defaults.set(all, forKey: wordsKey)
        return true
    }

    func show(word: String) {
        words.removeAll { $0 == word }
        defaults.set(words, forKey: wordsKey)
    }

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
