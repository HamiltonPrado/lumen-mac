import AppKit
import CryptoKit
import Foundation

/// Vê no GitHub se há uma versão nova do Lumen (no máximo uma vez por dia) e avisa no Início.
/// Só pede a página pública da última versão; não envia nada sobre quem usa a app.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    nonisolated static let repo = "HamiltonPrado/lumen-mac"

    struct Release: Equatable { let version: String; let url: URL; let notes: String; let dmg: URL?; let signature: URL? }
    @Published var available: Release?
    @Published var checking = false
    /// A instalar: texto do passo atual ("A descarregar…"); nil = parado
    @Published var installing: String?

    private let lastKey = "updateLastCheck", skipKey = "updateSkipVersion"

    var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    var enabled: Bool { TestMode.defaults.bool(forKey: Pref.checkUpdates) }

    /// Ao abrir a app: verifica se passou um dia desde a última vez
    func checkIfDue() {
        guard enabled, !TestMode.isOn else { return }
        let last = TestMode.defaults.double(forKey: lastKey)
        guard Date().timeIntervalSince1970 - last > 86_400 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check(manual: false) }
    }

    /// manual: carregou em "Procurar atualizações" (diz sempre o resultado)
    func check(manual: Bool) {
        guard !checking else { return }
        checking = true
        Task {
            defer { checking = false }
            guard let u = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else { return }
            var req = URLRequest(url: u, timeoutInterval: 10)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("Lumen-UpdateCheck", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = o["tag_name"] as? String, let page = (o["html_url"] as? String).flatMap(URL.init(string:)),
                  Self.isFromRepo(page, under: "/releases/") else {
                if manual { alert(L("Não foi possível verificar"), L("Tenta mais tarde.")) }
                return
            }
            TestMode.defaults.set(Date().timeIntervalSince1970, forKey: lastKey)   // só se deu: sem rede, tenta outra vez
            let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let skipped = TestMode.defaults.string(forKey: skipKey)
            if Self.isNewer(version, than: current), manual || skipped != version {
                let assets = o["assets"] as? [[String: Any]] ?? []
                // sem assinatura não se oferece: ou ainda está a ser publicada, ou não fomos nós
                guard let dmg = Self.asset(".dmg", in: assets), let signature = Self.asset(".dmg.sig", in: assets) else {
                    if manual { alert(L("A versão %@ ainda não está assinada", version), L("Tenta mais tarde.")) }
                    return
                }
                available = Release(version: version, url: page, notes: o["body"] as? String ?? "", dmg: dmg, signature: signature)
            } else if manual {
                alert(L("O Lumen está atualizado"), L("Tens a versão %@, a mais recente.", String(describing: current)))
            }
        }
    }

    nonisolated static func asset(_ suffix: String, in assets: [[String: Any]]) -> URL? {
        assets.first { ($0["name"] as? String)?.hasSuffix(suffix) == true }
            .flatMap { ($0["browser_download_url"] as? String).flatMap(URL.init(string:)) }
            .flatMap { isFromRepo($0, under: "/releases/download/") ? $0 : nil }
    }

    /// Chave pública do Lumen. A privada está no Porta-chaves do Mac de quem publica (tools/sign-update.swift), nunca no
    /// GitHub: quem entrasse na conta podia publicar um ficheiro, mas não assiná-lo.
    nonisolated static let publicKey = "MNNnP64NanP9k0gJ5dgL4Rc5Ci+qsb2DmpO1mFpL9QM="

    nonisolated static func isSigned(_ file: Data, signature: Data, key: String = publicKey) -> Bool {
        guard let k = Data(base64Encoded: key).flatMap({ try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }),
              let s = Data(base64Encoded: String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        else { return false }
        return k.isValidSignature(s, for: file)
    }

    /// Só endereços https do github.com deste repositório (o que a API devolve é verificado, não assumido)
    nonisolated static func isFromRepo(_ u: URL, under section: String) -> Bool {
        u.scheme == "https" && u.host() == "github.com" && u.path().hasPrefix("/\(repo)\(section)")
    }

    func skip() {
        if let v = available?.version { TestMode.defaults.set(v, forKey: skipKey) }
        available = nil
    }

    // MARK: - Atualizar com um clique

    /// Descarrega o .dmg, confirma que é o Lumen certo, troca a app e reabre-a.
    /// (A app descarregada pela própria app não fica em "quarentena": não volta a pedir "Abrir na mesma".)
    func install() {
        guard let r = available, let dmg = r.dmg, let signature = r.signature, installing == nil else { if let r = available { NSWorkspace.shared.open(r.url) }; return }
        installing = L("A descarregar…")
        Task {
            do {
                let staged = try await Self.download(dmg, signature: signature, expecting: r.version) { step in
                    Task { @MainActor in self.installing = step }
                }
                installing = L("A instalar…")
                try Self.relaunch(replacing: Bundle.main.bundleURL, with: staged)
                NSApp.terminate(nil)
            } catch let e as UpdateError where e.untrusted {
                // não se manda ninguém à página descarregar o mesmo ficheiro
                installing = nil; available = nil
                alert(L("Não foi possível atualizar"), e.message)
            } catch {
                installing = nil
                alert(L("Não foi possível atualizar"), L("%@\n\nPodes descarregar a versão nova na página do GitHub.", String(describing: error.localizedDescription)))
                NSWorkspace.shared.open(r.url)
            }
        }
    }

    struct UpdateError: LocalizedError {
        let message: String
        var untrusted = false
        var errorDescription: String? { message }
    }

    /// Descarrega e prepara a app nova numa pasta temporária. Devolve o caminho do Lumen.app novo.
    nonisolated static func download(_ url: URL, signature: URL, expecting version: String,
                                     step: @escaping @Sendable (String) -> Void) async throws -> URL {
        let (file, resp) = try await URLSession.shared.download(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError(message: L("O GitHub não deu o ficheiro.")) }
        step(L("A verificar…"))
        guard let (sig, sigResp) = try? await LimitedData.load(URLRequest(url: signature), limit: 1_000),
              (sigResp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError(message: L("O GitHub não deu o ficheiro.")) }
        guard isSigned(try Data(contentsOf: file), signature: sig) else {
            throw UpdateError(message: L("A assinatura da versão nova não é a do Lumen. Não foi instalada."), untrusted: true)
        }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("LumenUpdate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let mount = work.appendingPathComponent("disco")
        try run("/usr/bin/hdiutil", ["attach", file.path, "-nobrowse", "-noautoopen", "-readonly", "-mountpoint", mount.path])
        defer { _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"]) }
        let app = mount.appendingPathComponent("Lumen.app")
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
            throw UpdateError(message: L("O ficheiro descarregado não é o Lumen."))
        }
        guard info["CFBundleShortVersionString"] as? String == version else {
            throw UpdateError(message: L("A versão descarregada não é a %@.", String(describing: version)))
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", app.path])   // inteiro, sem alterações
        let staged = work.appendingPathComponent("Lumen.app")
        try run("/usr/bin/ditto", [app.path, staged.path])
        return staged
    }

    /// Se a troca falhar (pasta sem permissão, disco cheio), a versão antiga volta ao sítio e abre-se na mesma
    nonisolated static let swapScript = """
        pid=$1 dest=$2 staged=$3 old="$2.antiga"
        while kill -0 "$pid" 2>/dev/null; do sleep 0.3; done
        rm -rf "$old"
        if mv "$dest" "$old"; then
          if mv "$staged" "$dest"; then
            xattr -dr com.apple.quarantine "$dest" 2>/dev/null
            rm -rf "$old"
          else
            rm -rf "$dest"
            mv "$old" "$dest"
          fi
        fi
        open "$dest"
        """

    /// Um pequeno script espera que esta app feche, troca-a pela nova e abre-a.
    nonisolated static func relaunch(replacing current: URL, with staged: URL) throws {
        // os caminhos vão como argumentos ($1 $2 $3), nunca colados no texto do script
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", swapScript, "lumen-update", pid, current.path, staged.path]
        try p.run()
    }

    @discardableResult
    nonisolated static func run(_ tool: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out; p.standardError = out
        try p.run()
        p.waitUntilExit()
        let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard p.terminationStatus == 0 else { throw UpdateError(message: L("%@ falhou: %@", String(describing: (tool as NSString).lastPathComponent), String(describing: text.prefix(200)))) }
        return text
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
