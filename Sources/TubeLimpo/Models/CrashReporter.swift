import AppKit

/// Se o Lumen fechou sozinho desde a última vez, oferece abrir uma *issue* no GitHub já preenchida.
/// Lê os relatórios que o macOS grava em ~/Library/Logs/DiagnosticReports (Lumen-….ips).
/// Só vai para o relatório o necessário para encontrar o erro: versões, tipo de erro e as funções do Lumen
/// onde aconteceu. Nada da conta, do histórico nem caminhos com o nome do utilizador.
/// Nada é enviado sozinho: abre-se a página do GitHub e a pessoa decide se publica.
@MainActor
enum CrashReporter {
    private static let lastCheckKey = "crashReporterLastCheck"
    nonisolated static let issuesURL = "https://github.com/HamiltonPrado/lumen-mac/issues/new"

    struct Report: Sendable {
        var file: URL
        var date: Date
        var appVersion: String
        var osVersion: String
        var exception: String
        var frames: [String]      // "Função (Ficheiro.swift:linha)", só do Lumen
    }

    /// Ao arrancar: procura relatórios novos e pergunta (uma vez por relatório)
    static func checkOnLaunch() {
        let d = TestMode.defaults
        let last = d.double(forKey: lastCheckKey)
        let now = Date().timeIntervalSince1970
        d.set(now, forKey: lastCheckKey)
        guard last > 0 else { return }   // primeira vez: não mostrar crashes antigos
        Task.detached(priority: .utility) {
            guard let r = newestReport(since: Date(timeIntervalSince1970: last)) else { return }
            await MainActor.run {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { ask(r) }
            }
        }
    }

    static func ask(_ r: Report) {
        let alert = NSAlert()
        alert.messageText = L("O Lumen fechou inesperadamente")
        alert.informativeText = L("Queres enviar um relatório? Abre-se uma página do GitHub já preenchida, onde podes ver o que vai e decidir se publicas. Não inclui nada da tua conta nem do que vês.")
        alert.addButton(withTitle: L("Enviar relatório…"))
        alert.addButton(withTitle: L("Agora não"))
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn, let u = issueURL(for: r) else { return }
        NSWorkspace.shared.open(u)
    }

    nonisolated static func newestReport(since: Date) -> Report? {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/DiagnosticReports")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let mine = files.compactMap { u -> (URL, Date)? in
            guard u.lastPathComponent.hasPrefix("Lumen-"), u.pathExtension == "ips",
                  let m = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, m > since
            else { return nil }
            return (u, m)
        }
        guard let (u, m) = mine.max(by: { $0.1 < $1.1 }) else { return nil }
        return parse(u, date: m)
    }

    /// O .ips tem duas partes JSON: uma linha de cabeçalho e o resto
    nonisolated static func parse(_ u: URL, date: Date) -> Report? {
        guard let text = try? String(contentsOf: u, encoding: .utf8),
              let nl = text.firstIndex(of: "\n"),
              let head = try? JSONSerialization.jsonObject(with: Data(text[..<nl].utf8)) as? [String: Any],
              let body = try? JSONSerialization.jsonObject(with: Data(text[text.index(after: nl)...].utf8)) as? [String: Any]
        else { return nil }
        let version = "\(head["app_version"] as? String ?? "?") (\(head["build_version"] as? String ?? "?"))"
        let os = (body["osVersion"] as? [String: Any]).map { "\($0["train"] as? String ?? "") \($0["build"] as? String ?? "")" }
            ?? (head["os_version"] as? String ?? "?")
        let exc = body["exception"] as? [String: Any]
        var exception = [exc?["type"] as? String, exc?["signal"] as? String].compactMap { $0 }.joined(separator: " / ")
        if let ind = (body["termination"] as? [String: Any])?["indicator"] as? String { exception += " — " + ind }
        let images = body["usedImages"] as? [[String: Any]] ?? []
        let threads = body["threads"] as? [[String: Any]] ?? []
        let ft = body["faultingThread"] as? Int ?? 0
        var frames: [String] = []
        if threads.indices.contains(ft), let fs = threads[ft]["frames"] as? [[String: Any]] {
            for f in fs {
                guard let i = f["imageIndex"] as? Int, images.indices.contains(i),
                      images[i]["name"] as? String == "Lumen", let sym = f["symbol"] as? String else { continue }
                var line = sym
                if let file = f["sourceFile"] as? String, !file.hasPrefix("<"), let n = f["sourceLine"] as? Int {
                    line += " (\(URL(fileURLWithPath: file).lastPathComponent):\(n))"
                }
                frames.append(line)
                if frames.count == 12 { break }
            }
        }
        return Report(file: u, date: date, appVersion: version, osVersion: os, exception: exception, frames: frames)
    }

    nonisolated static func issueURL(for r: Report) -> URL? {
        let title = "Crash: " + (r.frames.first.map { String($0.prefix(80)) } ?? r.exception)
        let body = """
        **O que estava a fazer** (opcional):


        ---
        - Versão: \(r.appVersion)
        - macOS: \(r.osVersion)
        - Erro: \(r.exception)
        - Quando: \(ISO8601DateFormatter().string(from: r.date))

        ```
        \(r.frames.isEmpty ? "(sem funções do Lumen no relatório)" : r.frames.joined(separator: "\n"))
        ```
        """
        var c = URLComponents(string: issuesURL)
        c?.queryItems = [URLQueryItem(name: "title", value: title), URLQueryItem(name: "body", value: body),
                         URLQueryItem(name: "labels", value: "crash")]
        return c?.url
    }
}
