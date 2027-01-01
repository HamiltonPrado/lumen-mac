import AppKit
import SwiftUI
import WebKit

/// Atalhos de teclado do leitor, gestos de voltar/avançar e eventos da janela.
extension Browser {
    /// Tira o teclado das caixas de texto (pesquisa, comentários) para os atalhos do leitor funcionarem.
    /// Sem isto, depois de pesquisar e abrir um vídeo, o espaço ia para a pesquisa e não pausava.
    func releaseTextFocus() {
        if focusSearch { focusSearch = false }
        guard let w = webView.window, w.firstResponder is NSTextView || w.firstResponder is LiveChatWeb else { return }
        if let chat = w.firstResponder as? LiveChatWeb { chat.stopTyping() } else { w.makeFirstResponder(nil) }
    }

    /// Atalhos de teclado do leitor (só no ecrã de vídeo e fora do campo de pesquisa).
    func installPlayerKeys() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if let self, self.showProfiles { return e }   // "Quem está a ver?" tem as suas teclas (as setas mexiam nos cartões por trás)
            // caixas de confirmação, Definições, folhas e menus: as teclas são deles
            // (Return numa caixa abria o vídeo escolhido, e o espaço nas Definições pausava-o)
            if let self, let main = self.webView.window {
                if let w = e.window ?? NSApp.keyWindow, w !== main { return e }
                if main.attachedSheet != nil { return e }
                // a escrever no chat do direto: as letras são do chat (um "f" saía do ecrã inteiro); Esc devolve o teclado ao leitor
                if let chat = main.firstResponder as? LiveChatWeb, chat.typing {
                    if e.keyCode == 53 { chat.stopTyping(); return nil }
                    return e
                }
            }
            if let self, e.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
               !(NSApp.keyWindow?.firstResponder is NSTextView), self.handleCouchKey(e.keyCode) { return nil }
            // fora do ecrã do vídeo: setas/Enter/Esc andam pelos cartões
            if let self, !(NSApp.keyWindow?.firstResponder is NSTextView),
               e.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
               self.handleNavigationKey(e) { return nil }
            // ⌘= (teclados em que o + precisa de ⇧): o mesmo que ⌘+
            if let self, e.modifierFlags.intersection([.command, .control, .option, .shift]) == .command, e.charactersIgnoringModifiers == "=" {
                self.stepCardSize(1); return nil
            }
            // ⌘V fora de uma caixa de texto: abre o link do YouTube copiado
            if let self, e.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
               e.charactersIgnoringModifiers?.lowercased() == "v", self.nativeVisible || self.lightVideo != nil,
               !(NSApp.keyWindow?.firstResponder is NSTextView), NSApp.keyWindow == self.webView.window, self.webView.window?.attachedSheet == nil,
               let text = NSPasteboard.general.string(forType: .string) {
                self.openDropped(text); return nil
            }
            guard let self, self.lightVideo != nil,
                  !(NSApp.keyWindow?.firstResponder is NSTextView),
                  e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return e }
            if e.modifierFlags.contains(.shift) {   // ⇧N seguinte · ⇧P anterior (como no YouTube)
                switch e.charactersIgnoringModifiers?.lowercased() {
                case "n": self.controlsPing += 1; self.playNext(); return nil
                case "p": self.controlsPing += 1; self.playPrevious(); return nil
                default: break
                }
            }
            if !e.modifierFlags.contains(.shift), self.handleTrayKey(e.keyCode) { return nil }
            self.controlsPing += 1
            switch e.keyCode {
            case 49: self.togglePlay()                                   // espaço
            case 123: self.seek(by: -5)                                  // ←
            case 124: self.seek(by: 5)                                   // →
            case 126 where self.shortsMode && !self.miniPlayer: self.previousShort()          // ↑ Short anterior
            case 125 where self.shortsMode && !self.miniPlayer: self.nextShort()              // ↓ Short seguinte
            case 126: self.nudgeVolume(true)   // ↑
            case 125: self.nudgeVolume(false)   // ↓
            case 53 where self.shortsMode && !self.miniPlayer && !self.playerFullscreen: self.exitShorts()   // esc: sai dos Shorts
            case 53 where self.musicShown: self.setMusicMode(false)   // esc: volta ao vídeo
            case 53: if self.playerFullscreen { self.toggleFullscreen() } else { return e } // esc
            default:
                switch e.charactersIgnoringModifiers?.lowercased() {
                case "k": self.togglePlay()
                case "j": self.seek(by: -10)
                case "l": self.seek(by: 10)
                case "m": self.toggleMute()
                case "f": self.toggleFullscreen()
                case "t" where !self.playerFullscreen && !self.shortsMode && !self.miniPlayer:   // modo cinema
                    let d = TestMode.defaults
                    withAnimation(.smooth(duration: 0.3)) { d.set(!d.bool(forKey: Pref.theater), forKey: Pref.theater) }
                case "n" where self.trayChoice != nil || self.trayAvailable: self.toggleTray()   // "A seguir" em ecrã inteiro
                case "z" where self.fillAvailable: self.setFill(!self.fillScreen)   // cortar as faixas pretas
                case "c": self.setCaptions(self.player.caption.isEmpty ? (self.player.captionTracks.first?.code ?? "") : "")
                case "v" where self.musicAvailable: self.setMusicMode(!self.musicMode)   // modo música
                case "a": self.toggleAudioOnly()                          // só áudio
                case "r": self.cycleLoopSection()                         // repetir um troço
                case "s" where !self.isCastingYouTube: self.captureFrame(save: false)   // copiar a imagem
                case "<": self.stepRate(-1)
                case ">": self.stepRate(1)
                case ",": self.stepFrame(-1)
                case ".": self.stepFrame(1)
                case let c? where c.count == 1 && Int(c) != nil: self.seek(tenths: Int(c)!)
                default: return e
                }
            }
            return nil
        }
        // Voltar/avançar: deslizar com três dedos e botões laterais do rato (4/5).
        // Nas páginas do YouTube o próprio WebKit já trata do gesto de dois dedos.
        gestureMonitor = NSEvent.addLocalMonitorForEvents(matching: [.swipe, .otherMouseDown]) { [weak self] e in
            guard let self, !self.showProfiles else { return e }
            // nas Definições, numa folha ou noutra janela não se muda a página que está por trás
            if let main = self.webView.window, main.attachedSheet != nil || (e.window != nil && e.window !== main) { return e }
            if e.type == .otherMouseDown {
                if e.buttonNumber == 3 { self.goBack(); return nil }
                if e.buttonNumber == 4 { self.goForward(); return nil }
                return e
            }
            if e.deltaX > 0 { self.goBack(); return nil }
            if e.deltaX < 0 { self.goForward(); return nil }
            return e
        }
        // Shorts: deslizar por cima do vídeo (ou das setas) muda de Short; o painel ao lado desliza normalmente
        shortsScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self, self.shortsMode, !self.miniPlayer, self.lightVideo != nil,
                  e.window === self.webView.window, e.window?.attachedSheet == nil else { return e }
            let p = self.webView.convert(e.locationInWindow, from: nil)
            let area = self.webView.bounds
            guard p.x <= area.maxX + 24 + ShortsLayout.railWidth, p.y >= area.minY, p.y <= area.maxY else { return e }
            let phase: ShortsScroll.Phase = !e.momentumPhase.isEmpty ? .momentum
                : e.phase.contains(.began) ? .began
                : e.phase.contains(.ended) || e.phase.contains(.cancelled) ? .ended
                : e.phase.isEmpty ? .wheel : .changed
            self.scrollShorts(e.scrollingDeltaY, phase, at: e.timestamp)
            return nil
        }
        let nc = NotificationCenter.default
        fullscreenObservers = [
            nc.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] n in
                Task { @MainActor in
                    guard let self, let w = n.object as? NSWindow, w === self.webView.window, self.lightVideo != nil else { return }
                    self.playerCommand("pause")
                    self.countdownTask?.cancel(); self.upcoming = nil
                }
            },
            // a barra muda com o tamanho da janela, o ecrã inteiro e o idioma: voltar a medir a área da foto
            nc.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { [weak self] n in
                Task { @MainActor in
                    guard let self, let w = n.object as? NSWindow, w === self.webView.window else { return }
                    self.measureAccountSlot()
                }
            },
            nc.addObserver(forName: NSWindow.didResizeNotification, object: nil, queue: .main) { [weak self] n in
                Task { @MainActor in
                    guard let self, let w = n.object as? NSWindow, w === self.webView.window else { return }
                    self.measureAccountSlot()
                    // a barra só se arruma depois do redimensionamento: medir outra vez a seguir
                    try? await Task.sleep(for: .milliseconds(150))
                    self.measureAccountSlot()
                }
            },
            nc.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in withAnimation(.smooth(duration: 0.3)) { self?.playerFullscreen = true } }
            },
            nc.addObserver(forName: NSWindow.willExitFullScreenNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in withAnimation(.smooth(duration: 0.3)) { self?.playerFullscreen = false }
                    self?.couchOwnsFullscreen = false   // já está a sair: não voltar a mudar
                    self?.leaveCouch()
                }
            },
        ]
    }
}
