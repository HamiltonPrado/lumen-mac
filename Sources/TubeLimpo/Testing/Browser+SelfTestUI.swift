#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Ecrãs e navegação: destinos, cartões, setas, atualização.
extension Browser {
    func uiTestSteps(_ i: Int, _ env: [String: String]) {
        if env["TL_TEST_PROFILES"] == "1", i == 1 {
            // só em memória: perfis de exemplo para ver o ecrã "Quem está a ver?"
            if accounts.count < 3 {
                accounts += [YTAccount(id: "test-a", name: "Marta", handle: "@marta"),
                             YTAccount(id: "test-b", name: "Miúdos")]
            }
            showProfiles = true
        }
        if env["TL_TEST_DESTS"] == "1" {
            // percorre todos os destinos da barra/menus e diz o que apareceu
            let all = Destination.allCases
            if i > 0, i - 1 < all.count {
                let d = all[i - 1]
                let what: String
                if showingHome { what = "Início nativo hero=\(home.hero.count)" }
                else if let p = nativePage {
                    what = "nativa '\(p.title)' fase=\(pages.phase) vídeos=\(pages.videos.count) filas=\(pages.shelves.count) canal=\(pages.channel?.title ?? "-")"
                } else { what = "site \(webView.url?.absoluteString ?? "-") título='\(title)'" }
                print("DEST \(d.title) [\(d.path)] → \(what)"); fflush(stdout)
            }
            if i < all.count { go(all[i]) }
        }
        if env["TL_TEST_CHPATH"] == "1", i == 5 {
            // quantos cartões sabem o endereço do canal (para o nome/avatar abrirem o canal)
            var rows: [(String, [Video])] = [("destaque", home.hero)] + home.shelves.map { ($0.title, $0.videos) }
            if !pages.videos.isEmpty { rows.append(("página", pages.videos)) }
            for (t, v) in rows { print("CHPATH \(t): \(v.filter { $0.channelPath != nil }.count) de \(v.count) · avatar \(v.filter { $0.avatar != nil }.count)") }
            fflush(stdout)
        }
        if env["TL_TEST_UPDATEDL"] == "1", i == 2 {
            // descarrega e prepara a 3.1 do GitHub, como na atualização (sem trocar a app instalada)
            Task {
                let u = URL(string: "https://github.com/HamiltonPrado/lumen-mac/releases/download/v3.1/Lumen-3.1.dmg")!
                do {
                    let staged = try await UpdateChecker.download(u, expecting: "3.1") { print("UPDATE passo: \($0)") }
                    let v = NSDictionary(contentsOf: staged.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] ?? "?"
                    let q = (try? UpdateChecker.run("/usr/bin/xattr", ["-p", "com.apple.quarantine", staged.path])) ?? "sem quarentena"
                    print("UPDATE preparada: \(staged.lastPathComponent) versão \(v) · \(q.isEmpty ? "sem quarentena" : q)")
                    try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
                } catch { print("UPDATE falhou: \(error.localizedDescription)") }
                fflush(stdout)
            }
        }
        if env["TL_TEST_KEYNAV"] == "1" {
            func key(_ code: UInt16) {
                if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code) {
                    _ = handleNavigationKey(e)
                }
            }
            if i == 4 {
                for (n, k) in [(125, "↓"), (125, "↓"), (124, "→"), (124, "→"), (124, "→")] {
                    key(UInt16(n))
                    let rows = navigationRows()
                    print("KEYNAV \(k) → \(keySelection.flatMap { rows.position(of: $0) }.map { "\($0.row),\($0.col)" } ?? "-")")
                }
            }
            if i == 5 {
                let rows = navigationRows()
                print("KEYNAV linhas=\(rows.map(\.count)) escolhido=\(keySelection ?? "-") posição=\(keySelection.flatMap { rows.position(of: $0) }.map { "\($0.row),\($0.col)" } ?? "-")")
            }
            fflush(stdout)
        }
    }
}
#endif
