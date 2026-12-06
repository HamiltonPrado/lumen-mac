#if LUMEN_TESTS
import AppKit
import SwiftUI
import WebKit

/// Cenários de teste — Ver na TV: AirPlay, YouTube na TV (descoberta, painel, TVs guardadas).
extension Browser {
    func castTestSteps(_ i: Int, _ env: [String: String]) {
        if env["TL_TEST_CAST"] == "1", [4, 8, 12].contains(i) {
            print("CAST i=\(i) airplay disponível=\(player.airplayAvailable) na TV=\(player.airplayActive)"); fflush(stdout)
        }
        if env["TL_TEST_CASTUI"] == "1" {
            // painel e capa "na TV" só no ecrã: não se liga a nenhuma TV
            if i == 4 {
                Task { @MainActor in
                    let bad = await LoungeAPI.pair(code: "000000000000")
                    let tok = await LoungeAPI.loungeToken(screenId: "naoexiste123")
                    print("CASTUI código falso → \(bad == nil ? "recusado (bem)" : "aceite?!") · token falso → \(tok == nil ? "nenhum (bem)" : "?!")"); fflush(stdout)
                }
                controlsPing += 1; testScrubHover = 0.3; showCastPanel = true
            }
            if i == 7, let w = NSApp.windows.first(where: { String(describing: type(of: $0)).contains("Popover") && $0.isVisible }),
               let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: env["TL_TEST_CAST_SHOT"] ?? "/tmp/cast.png"))
                print("CASTUI painel \(Int(v.bounds.width))x\(Int(v.bounds.height)) alvos=\(castTargets.count) a procurar=\(scanningTV)"); fflush(stdout)
            }
            if i == 8 { showCastPanel = false; testScrubHover = nil; castingTo = CastScreen(name: "TV da sala", screenId: "teste", appURL: nil) }
        }
        if env["TL_TEST_DIAL"] == "1", i == 2 {
            // só procura e lê o estado (não abre nada na TV, não se liga a ela)
            Task { @MainActor in
                let t = Date()
                let found = await DIALDiscovery.scan()
                print("DIAL erro=\(DIALDiscovery.lastError)")
                for l in await DIALDiscovery.debugDescribeAll() { print("DIAL> \(l)") }
                let all = await Task.detached { DIALDiscovery.debugSearchAll() }.value
                print("DIAL procura geral: \(all.count) respostas")
                for r in Set(all) { print("DIAL   \(r.prefix(200))") }
                print("DIAL \(found.count) aparelho(s) em \(Int(Date().timeIntervalSince(t) * 1000)) ms: " +
                      found.map { "\($0.name) [youtube=\($0.appURL != nil) screenId=\($0.screenId != nil)]" }.joined(separator: " | "))
                for s in found { if let id = s.screenId {
                    let tok = await LoungeAPI.loungeToken(screenId: id)
                    print("DIAL token para \(s.name): \(tok != nil)")
                } }
                fflush(stdout)
            }
        }
        if env["TL_TEST_SAVEDTV"] == "1", i == 2 {
            // TVs guardadas: o YouTube ainda dá acesso sem código? (não se liga à TV)
            Task { @MainActor in
                for s in self.savedTVs {
                    let tok = await s.screenId.asyncMap { await LoungeAPI.loungeToken(screenId: $0) } ?? nil
                    print("SAVEDTV \(s.name): acesso sem código \(tok != nil ? "ok" : "FALHOU")")
                }
                if self.savedTVs.isEmpty { print("SAVEDTV nenhuma") }
                fflush(stdout)
            }
        }
    }
}
#endif
