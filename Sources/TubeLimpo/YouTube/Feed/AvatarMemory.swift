import Foundation

/// Fotos de canal já vistas (nome → foto), para preencher vídeos que vêm sem foto (prateleiras de um só
/// canal, cartões de artista, "Do teu histórico"). Fica guardada na cache do Lumen, para as fotos aparecerem
/// logo ao abrir a app. Só fotos públicas de canais; o macOS pode apagar a cache quando precisar de espaço.
final class AvatarMemory: @unchecked Sendable {
    static let shared = AvatarMemory()
    private let lock = NSLock()
    private var map: [String: URL] = [:]
    private var saveScheduled = false
    private let file: URL? = {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.tubelimpo.mac", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(TestMode.isOn ? "fotos-canais-testes.json" : "fotos-canais.json")
    }()

    private init() {
        guard let file, let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        map = saved.compactMapValues { s in
            URL(string: s).flatMap { u in ["yt3.ggpht.com", "yt3.googleusercontent.com"].contains(u.host() ?? "") && u.scheme == "https" ? u : nil }
        }
    }

    func remember(_ new: [String: URL]) {
        guard !new.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        let before = map.count
        if map.count > 3000 { map.removeAll(keepingCapacity: true) }
        map.merge(new) { _, latest in latest }   // a foto mais recente (o canal pode tê-la mudado)
        if map.count != before || !saveScheduled { scheduleSave() }
    }

    func avatar(for channel: String) -> URL? {
        lock.lock(); defer { lock.unlock() }
        return map[channel]
    }

    /// Grava no máximo a cada 5 s (as páginas trazem dezenas de fotos de uma vez)
    private func scheduleSave() {
        guard !saveScheduled, file != nil else { return }
        saveScheduled = true
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) { [self] in
            lock.lock()
            let snapshot = map.mapValues(\.absoluteString)
            saveScheduled = false
            lock.unlock()
            if let file, let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: file, options: .atomic) }
        }
    }
}
