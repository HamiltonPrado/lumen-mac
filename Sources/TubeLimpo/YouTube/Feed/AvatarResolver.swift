import Foundation

/// Foto de um canal quando o vídeo não a traz (ex.: a fila de vídeos do cartão oficial de um artista na
/// pesquisa, ou o Histórico). Procura o canal pelo nome (pesquisa só de canais, ~100 KB, sem sessão) e só
/// aceita o resultado cujo identificador bate certo com o do vídeo — nunca a foto de outro canal com o mesmo nome.
@MainActor
final class AvatarResolver {
    static let shared = AvatarResolver()
    private var known: [String: URL?] = [:]          // caminho do canal → foto (nil = não encontrada)
    private var inflight: [String: Task<URL?, Never>] = [:]

    func avatar(channelPath path: String, name: String) async -> URL? {
        if let k = known[path] { return k }
        if let m = AvatarMemory.shared.avatar(for: name) { known[path] = m; return m }
        if let t = inflight[path] { return await t.value }
        let task = Task<URL?, Never> {
            let found = await SearchAPI.channels(name, limit: 10)
            let match = found.first { Self.same($0, path) }
            return match?.avatar
        }
        inflight[path] = task
        let url = await task.value
        inflight[path] = nil
        known[path] = url
        if let url { AvatarMemory.shared.remember([name: url]) }
        TestMode.log("FOTO canal \(url == nil ? "não encontrada" : "encontrada")")
        return url
    }

    /// O resultado é o mesmo canal? (por "/channel/UC…" ou pelo @nome)
    nonisolated static func same(_ c: ChannelResult, _ path: String) -> Bool {
        let p = path.lowercased()
        if let id = c.channelId, p == "/channel/" + id.lowercased() { return true }
        if c.path.lowercased() == p { return true }
        if !c.handle.isEmpty, p == "/" + c.handle.lowercased() { return true }
        return false
    }
}
