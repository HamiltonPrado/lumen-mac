import AppKit
import Foundation

/// Vê no GitHub se há uma versão nova do Lumen (no máximo uma vez por dia) e avisa no Início.
/// Só pede a página pública da última versão; não envia nada sobre quem usa a app.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    static let repo = "HamiltonPrado/lumen-mac"

    struct Release: Equatable { let version: String; let url: URL; let notes: String }
    @Published var available: Release?
    @Published var checking = false

    private let lastKey = "updateLastCheck", skipKey = "updateSkipVersion"

    var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    var enabled: Bool { UserDefaults.standard.bool(forKey: Pref.checkUpdates) }

    /// Ao abrir a app: verifica se passou um dia desde a última vez
    func checkIfDue() {
        guard enabled, !TestMode.isOn else { return }
        let last = UserDefaults.standard.double(forKey: lastKey)
        guard Date().timeIntervalSince1970 - last > 86_400 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check(manual: false) }
    }

    /// manual: carregou em "Procurar atualizações" (diz sempre o resultado)
    func check(manual: Bool) {
        guard !checking else { return }
        checking = true
        Task {
            defer { checking = false }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastKey)
            guard let u = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else { return }
            var req = URLRequest(url: u, timeoutInterval: 10)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("Lumen-UpdateCheck", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = o["tag_name"] as? String, let page = (o["html_url"] as? String).flatMap(URL.init(string:)) else {
                if manual { alert("Não foi possível verificar", "Tenta mais tarde.") }
                return
            }
            let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let skipped = UserDefaults.standard.string(forKey: skipKey)
            if Self.isNewer(version, than: current), manual || skipped != version {
                available = Release(version: version, url: page, notes: o["body"] as? String ?? "")
            } else if manual {
                alert("O Lumen está atualizado", "Tens a versão \(current), a mais recente.")
            }
        }
    }

    func skip() {
        if let v = available?.version { UserDefaults.standard.set(v, forKey: skipKey) }
        available = nil
    }

    func openRelease() {
        if let u = available?.url { NSWorkspace.shared.open(u) }
        available = nil
    }

    /// "3.10" > "3.9": compara número a número
    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }, pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }
}
