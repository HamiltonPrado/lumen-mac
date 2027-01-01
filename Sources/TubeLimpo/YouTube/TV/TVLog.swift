import Foundation

// MARK: - Registo (para perceber onde falha a ligação à TV)

/// ~/Library/Logs/Lumen/tv.log: cada passo da ligação à TV (sem tokens nem dados da conta).
enum TVLog {
    private static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Lumen")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("tv.log")
    }()
    private static let queue = DispatchQueue(label: "lumen.tvlog")

    static func write(_ s: String) {
        if TestMode.value("LOUNGE") != nil { TestMode.log("TV \(s)"); return }   // TV simulada: não entra no registo da pessoa
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(s)\n"
        queue.async {
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
            else { try? Data(line.utf8).write(to: url) }
            // não deixa crescer: mantém os últimos ~200 KB
            if let a = try? FileManager.default.attributesOfItem(atPath: url.path), (a[.size] as? Int ?? 0) > 400_000,
               let d = try? Data(contentsOf: url) { try? d.suffix(200_000).write(to: url) }
        }
    }
}
