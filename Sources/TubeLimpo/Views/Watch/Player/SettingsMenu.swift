import AppKit
import SwiftUI

/// ⚙︎ Definições do vídeo: legendas, velocidade, qualidade, reprodução automática, repetir, link.
/// É um NSMenu nativo: o conteúdo fica fixo enquanto está aberto (o estado do leitor muda 4×/s e
/// um Menu do SwiftUI seria reconstruído e fechava-se) e a barra mantém-se visível até ele fechar.
struct SettingsMenu: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    @ObservedObject var ui: OverlayUI
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button { showMenu() } label: {
            HStack(spacing: 4) {
                Image(systemName: "gearshape.fill").font(.system(size: 15, weight: .semibold))
                if !player.live, player.rate != 1 {
                    Text("\(player.rate.formatted())×").font(.system(size: 11, weight: .bold).monospacedDigit())
                }
                if !player.qualities.isEmpty {
                    Text(PlayerState.short(player.quality))
                        .font(.system(size: 9, weight: .heavy))
                        .fixedSize()
                        .padding(.horizontal, 3)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.8), lineWidth: 1))
                }
            }
            .frame(minWidth: 36, minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .help("Definições do vídeo")
        .accessibilityLabel("Definições do vídeo")
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let b = browser, p = player

        if !p.captionTracks.isEmpty {
            let sub = NSMenu()
            sub.addItem(ClosureItem(L("Desligadas"), checked: p.caption.isEmpty) { b.setCaptions("") })
            for t in p.captionTracks {
                sub.addItem(ClosureItem(t.name, checked: p.caption == t.code) { b.setCaptions(t.code) })
            }
            sub.addItem(.separator())
            let size = NSMenu(), back = NSMenu()
            for s in CaptionStyle.Size.allCases {
                size.addItem(ClosureItem(L(s.title), checked: CaptionStyle.size == s) { TestMode.defaults.set(s.rawValue, forKey: Pref.captionSize) })
            }
            for k in CaptionStyle.Background.allCases {
                back.addItem(ClosureItem(L(k.title), checked: CaptionStyle.background == k) { TestMode.defaults.set(k.rawValue, forKey: Pref.captionBackground) })
            }
            sub.addItem(submenuItem(L("Tamanho"), symbol: "textformat.size", detail: L(CaptionStyle.size.title), size))
            sub.addItem(submenuItem(L("Fundo"), symbol: "rectangle.fill", detail: L(CaptionStyle.background.title), back))
            menu.addItem(submenuItem(L("Legendas"), symbol: "captions.bubble", detail: p.captionTracks.first { $0.code == p.caption }?.name ?? "Desligadas", sub))
        }
        if b.hasChat {
            let sub = NSMenu()
            for s in ChatTextSize.allCases {
                sub.addItem(ClosureItem(L(s.title), checked: ChatTextSize.current == s) { TestMode.defaults.set(s.rawValue, forKey: Pref.chatTextSize) })
            }
            menu.addItem(submenuItem(L("Letras do chat"), symbol: "textformat.size", detail: L(ChatTextSize.current.title), sub))
        }
        if !p.live {
            let sub = NSMenu()
            for r in Browser.rates {
                sub.addItem(ClosureItem(r == 1 ? "Normal" : "\(r.formatted())×", checked: p.rate == r) { b.setRate(r) })
            }
            menu.addItem(submenuItem(L("Velocidade"), symbol: "gauge.with.dots.needle.50percent", detail: p.rate == 1 ? "Normal" : "\(p.rate.formatted())×", sub))
        }
        if !p.qualities.isEmpty {
            let sub = NSMenu()
            for q in p.qualities {
                sub.addItem(ClosureItem(PlayerState.label(q), checked: p.quality == q) { b.setQuality(q) })
            }
            menu.addItem(submenuItem(L("Qualidade"), symbol: "sparkles.tv", detail: PlayerState.label(p.quality), sub))
        }
        menu.addItem(.separator())
        menu.addItem(ClosureItem(L("Só áudio"), symbol: "headphones", checked: b.audioOnly) { b.toggleAudioOnly() })
        do {   // temporizador para dormir
            let sub = NSMenu()
            let on = b.sleepTimerEnd != nil || b.sleepAtEndOfVideo
            sub.addItem(ClosureItem(L("Desligado"), checked: !on) { if on { b.cancelSleepTimer() } })
            for m in [15, 30, 45, 60, 90] { sub.addItem(ClosureItem(L("%@ minutos", String(describing: m))) { b.setSleepTimer(minutes: m) }) }
            sub.addItem(ClosureItem(L("No fim do vídeo"), checked: b.sleepAtEndOfVideo) { b.setSleepTimer(minutes: nil) })
            menu.addItem(submenuItem(L("Temporizador"), symbol: "moon.zzz", detail: b.sleepTimerLabel ?? "Desligado", sub))
        }
        let autoplay = UserDefaults.standard.bool(forKey: Pref.autoplay)
        menu.addItem(ClosureItem(L("Reprodução automática"), symbol: "play.square.stack", checked: autoplay) {
            UserDefaults.standard.set(!autoplay, forKey: Pref.autoplay)
        })
        if !p.live {
            menu.addItem(ClosureItem(L("Repetir vídeo"), symbol: "repeat", checked: p.loop) { p.loop.toggle() })
            do {   // repetir um troço (A-B)
                let sub = NSMenu()
                sub.addItem(ClosureItem(L("Marcar o início aqui"), checked: p.loopStart != nil) { b.markLoopStart() })
                let end = ClosureItem(L("Marcar o fim aqui"), checked: p.loopEnd != nil) { b.markLoopEnd() }
                end.isEnabled = p.loopStart != nil
                sub.addItem(end)
                let off = ClosureItem(L("Desligar")) { b.clearLoopSection() }
                off.isEnabled = p.loopStart != nil
                sub.autoenablesItems = false
                sub.addItem(.separator()); sub.addItem(off)
                menu.addItem(submenuItem(L("Repetir um troço"), symbol: "repeat.1", detail: p.loopRange ?? p.loopStart.map { PlayerState.clock($0) + " –" } ?? L("Desligado"), sub))
            }
            menu.addItem(.separator())
            menu.addItem(ClosureItem(L("Copiar imagem deste momento"), symbol: "camera") { b.captureFrame(save: false) })
            menu.addItem(ClosureItem(L("Guardar imagem deste momento…"), symbol: "square.and.arrow.down") { b.captureFrame(save: true) })
            menu.addItem(ClosureItem(L("Copiar link neste momento"), symbol: "link.badge.plus") { b.copyLinkAtTime() })
        }
        menu.addItem(.separator())
        let open = openSettings
        menu.addItem(ClosureItem(L("Mais definições…"), symbol: "gearshape") { open() })

        // a barra fica visível enquanto o menu estiver aberto (popUp só regressa quando fecha)
        ui.menuOpen = true
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        ui.menuOpen = false
        ui.poke()
    }

    private func submenuItem(_ title: String, symbol: String, detail: String, _ sub: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.badge = NSMenuItemBadge(string: detail)
        item.submenu = sub
        return item
    }
}
