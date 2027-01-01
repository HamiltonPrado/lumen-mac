#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Perfis e menu da conta, esforço e relatório de crash.
extension Browser {
    func profileSteps(_ i: Int, _ env: [String: String]) {
        if env["TL_TEST_STRESS"] == "1", i >= 3 {
            // a app "à frente" (com TL_TEST_ACTIVE=1) enquanto o Início muda por baixo do carrossel:
            // esconder destaques, recarregar, abrir/fechar perfis e andar com as setas, tudo em poucos segundos.
            // Só mexe no ecrã (home.remove), nunca avisa o YouTube.
            for _ in 0..<5 { home.autoAdvanceHero() }
            switch i {
            case 3, 4, 5:
                if let id = home.hero.last?.id { home.remove(id) }
                print("STRESS i=\(i) destaques=\(home.hero.count) índice=\(home.heroIndex)")
            case 6:
                while let id = home.hero.first?.id { home.remove(id); home.autoAdvanceHero() }
                print("STRESS destaques vazios, tiques sem crash · índice=\(home.heroIndex)")
            case 7:
                home.reset(); home.autoAdvanceHero(); home.showHero(3)
                showProfiles = true
                print("STRESS depois de reset: fase=\(home.phase) destaque=\(home.currentHero?.id ?? "-")")
            case 8:
                showProfiles = false; showHome(forceRefresh: true)
            case 10:
                print("STRESS recarregado: destaques=\(home.hero.count) filas=\(home.shelves.count)")
                moveSelection(dx: 0, dy: 1); moveSelection(dx: 1, dy: 0); moveSelection(dx: 1, dy: 0)
            case 11:
                print("STRESS ok (sem crash) · escolhido=\(keySelection ?? "-")")
            default: break
            }
            fflush(stdout)
        }
        if env["TL_TEST_CRASHPROBE"] == "1", i == 1 {
            // só lê: o relatório de crash mais recente (últimos 30 dias) e o endereço da issue, sem abrir nada
            if let r = CrashReporter.newestReport(since: Date().addingTimeInterval(-30 * 86400)) {
                print("CRASH \(r.appVersion) · \(r.osVersion) · \(r.exception)")
                for f in r.frames.prefix(4) { print("CRASH   \(f)") }
                print("CRASH endereço com \(CrashReporter.issueURL(for: r)?.absoluteString.count ?? 0) carateres")
            } else { print("CRASH nenhum relatório") }
            fflush(stdout)
        }
        if env["TL_TEST_DEMO"] == "1", i <= 1 {
            // só em memória: contas de exemplo sem fotos, para capturas de ecrã sem dados pessoais
            let active = activeAccount?.id ?? Accounts.defaultId
            accounts = [YTAccount(id: active, name: "Conta principal"),
                        YTAccount(id: "test-a", name: "Marta", handle: "@marta"),
                        YTAccount(id: "test-b", name: "Miúdos")]
        }
        if env["TL_TEST_ACCOUNTMENU"] == "1", i == 3 {
            // abre o menu da foto de perfil (à esquerda da pesquisa), diz as linhas e fecha-o ao fim de 8 s; nada é escolhido. Usar com DEMO
            func field(_ v: NSView) -> NSSearchField? { v as? NSSearchField ?? v.subviews.lazy.compactMap(field).first }
            if let f = NSApp.windows.lazy.compactMap({ $0.contentView?.superview }).compactMap(field).first, let w = f.window {
                _ = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { n in
                    guard let m = n.object as? NSMenu else { return }
                    print("MENUCONTA " + m.items.map { $0.isSeparatorItem ? "—" : $0.title }.joined(separator: " | ")
                          + " · \(Int(m.size.width))×\(Int(m.size.height))"); fflush(stdout)
                    let close = Timer(timeInterval: 8, repeats: false) { _ in m.cancelTracking() }
                    RunLoop.main.add(close, forMode: .common)
                }
                let box = f.convert(f.bounds, to: nil)
                let at = NSPoint(x: box.minX - 22, y: box.midY)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        NSApp.postEvent(e, atStart: false)
                    }
                }
            } else { print("MENUCONTA sem barra") }
            fflush(stdout)
        }
        if env["TL_TEST_PROFILES"] == "1", i == 1 {
            // só em memória: perfis de exemplo para ver o ecrã "Quem está a ver?"
            if accounts.count < 3 {
                accounts += [YTAccount(id: "test-a", name: "Marta", handle: "@marta"),
                             YTAccount(id: "test-b", name: "Miúdos")]
            }
            // TL_TEST_PHOTOS=/a.jpg,/b.jpg: fotos de exemplo, uma por perfil
            for (n, path) in (env["TL_TEST_PHOTOS"] ?? "").split(separator: ",").enumerated() where n < accounts.count {
                accounts[n].photo = URL(filePath: String(path)).absoluteString
            }
            showProfiles = true
        }
        if env["TL_TEST_PROFILEKEYS"] == "1", i >= 3, i <= 6, let w = webView.window {
            // com PROFILES: → tem de mudar de perfil sem mexer nos cartões por trás
            if i < 6, let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: w.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 124) {
                NSApp.postEvent(e, atStart: false)
            }
            print("PROFILEKEYS cartão por trás=\(keySelection ?? "-") perfis à vista=\(showProfiles)"); fflush(stdout)
        }
    }
}
#endif
