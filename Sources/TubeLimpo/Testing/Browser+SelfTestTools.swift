#if LUMEN_TESTS
import AppKit
import SwiftUI

/// Cenários de teste — ferramentas do leitor (teclas a sério, pelo monitor de teclado), links largados,
/// grupos de subscrições e "Esconder vistos" (só contagens).
extension Browser {
    private func press(_ c: String) {
        guard let w = webView.window else { return }
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: c == ">" || c == "<" ? .shift : [], timestamp: ProcessInfo.processInfo.systemUptime,
                                    windowNumber: w.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: 200) {
            NSApp.postEvent(e, atStart: false)
        }
    }

    func toolSteps(_ i: Int) {
        let p = player
        print("TOOLS \(i): t=\(String(format: "%.3f", p.time))/\(Int(p.duration)) pausa=\(p.paused) vel=\(p.rate) troço=\(p.loopStart.map { String(format: "%.1f", $0) } ?? "-")…\(p.loopEnd.map { String(format: "%.1f", $0) } ?? "-") vídeo=\(lightVideo?.id ?? "-") imagem=\(testFrame?.count ?? 0) aviso=\(toast ?? "-")")
        switch i {
        case 4: press("5")
        case 5: press(">")
        case 6: press("<"); if !p.paused { press("k") }
        case 7: for k in 0..<6 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 0.25) { self.press(".") } }   // +6 imagens = +0,2 s
        case 8: for k in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 0.25) { self.press(",") } }   // −0,1 s
        case 9: press("k"); press("r")
        case 11: press("r")
        case 14, 15: controlsPing += 1   // barra visível na captura
        case 17: press("s")
        case 18:
            if let d = testFrame, let dir = TestMode.value("OUT") { try? d.write(to: URL(fileURLWithPath: dir)) }
            press("r")
        case 19: press("r"); seek(to: p.duration - 4)
        case 20: seek(to: p.duration - 3); press("r")   // troço que acaba junto ao fim do vídeo
        case 21: player.loopEnd = p.duration            // só se cumpre quando o vídeo acaba
        case 24: openDropped("vê isto: https://youtu.be/jNQXAC9IVRw?t=7 😀")
        case 27: openDropped("https://exemplo.com/watch?v=jNQXAC9IVRw")
        default: break
        }
        fflush(stdout)
    }

    func groupSteps(_ i: Int) {
        let store = webView.configuration.websiteDataStore
        let subs = SubscribedChannels.shared.channels
        print("GROUPS \(i): canais=\(subs.count) grupo=\(pages.group?.channels.count ?? 0) vídeos=\(pages.videos.count) à vista=\(pages.visibleVideos.count) vistos à vista=\(pages.visibleVideos.filter(\.watched).count) esconder=\(pages.hideWatched) linhas das setas=\(navigationRows().reduce(0) { $0 + $1.count }) mais=\(pages.next != nil)")
        switch i {
        case 3:
            let g = SubGroup(name: "Teste", channels: subs.prefix(3).map(\.id))
            SubGroups.shared.save(g); pages.pickGroup(g, store: store)
        case 6 where TestMode.flag("GROUPKEEP"): break
        case 6: pages.pickGroup(nil, store: store); pages.hideWatched = true
        case 8: pages.hideWatched = false
        case 9:
            SubGroups.shared.groups.filter { $0.name == "Teste" }.forEach { SubGroups.shared.delete($0) }
            print("GROUPS guardados no fim=\(SubGroups.shared.groups.count)")
        default: break
        }
        fflush(stdout)
    }
}
#endif
