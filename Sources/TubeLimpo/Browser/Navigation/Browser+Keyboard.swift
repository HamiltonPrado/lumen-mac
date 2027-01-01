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

    /// Teclado, rato, trackpad e janela: quem recebe cada evento (nil = tratado aqui)
    func installPlayerKeys() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            return self.keyPressed(e)
        }
        gestureMonitor = NSEvent.addLocalMonitorForEvents(matching: [.swipe, .otherMouseDown]) { [weak self] e in
            guard let self else { return e }
            return self.backForwardGesture(e)
        }
        shortsScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            guard let self else { return e }
            return self.shortsScrolled(e)
        }
        observeWindow()
    }

    /// Primeiro quem está à frente (perfis, folhas, chat, sofá), depois os cartões, por fim o leitor
    private func keyPressed(_ e: NSEvent) -> NSEvent? {
        if showProfiles { return e }   // "Quem está a ver?" tem as suas teclas (as setas mexiam nos cartões por trás)
        // caixas de confirmação, Definições, folhas e menus: as teclas são deles
        // (Return numa caixa abria o vídeo escolhido, e o espaço nas Definições pausava-o)
        if let main = webView.window {
            if let w = e.window ?? NSApp.keyWindow, w !== main {
                return tv.remoteOpen && String(describing: type(of: w)).contains("Popover") && tvKey(e, arrows: true) ? nil : e
            }
            if main.attachedSheet != nil { return e }
            // a escrever no chat do direto: as letras são do chat (um "f" saía do ecrã inteiro); Esc devolve o teclado ao leitor
            if let chat = main.firstResponder as? LiveChatWeb, chat.typing {
                if e.keyCode == 53 { chat.stopTyping(); return nil }
                return e
            }
        }
        if e.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           !(NSApp.keyWindow?.firstResponder is NSTextView), handleCouchKey(e.keyCode) { return nil }
        // fora do ecrã do vídeo: setas/Enter/Esc andam pelos cartões
        if !(NSApp.keyWindow?.firstResponder is NSTextView),
           e.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           handleNavigationKey(e) { return nil }
        // ⌘= (teclados em que o + precisa de ⇧): o mesmo que ⌘+
        if e.modifierFlags.intersection([.command, .control, .option, .shift]) == .command, e.charactersIgnoringModifiers == "=" {
            stepCardSize(1); return nil
        }
        // ⌘V fora de uma caixa de texto: abre o link do YouTube copiado
        if e.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
           e.charactersIgnoringModifiers?.lowercased() == "v", nativeVisible || lightVideo != nil,
           !(NSApp.keyWindow?.firstResponder is NSTextView), NSApp.keyWindow == webView.window, webView.window?.attachedSheet == nil,
           let text = NSPasteboard.general.string(forType: .string) {
            openDropped(text); return nil
        }
        if lightVideo == nil, nativeVisible, tvKey(e, arrows: false) { return nil }
        return playerKey(e)
    }

    /// As teclas do leitor com o vídeo só na TV (no Mac não há leitor aberto).
    /// `arrows`: no painel do comando as setas saltam e mudam o volume; nas páginas andam pelos cartões.
    private func tvKey(_ e: NSEvent, arrows: Bool) -> Bool {
        guard isCastingYouTube, tv.video != nil, !(NSApp.keyWindow?.firstResponder is NSTextView),
              e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let c = e.charactersIgnoringModifiers?.lowercased()
        if e.modifierFlags.contains(.shift) {
            switch c {
            case "n": castNext()
            case "p": castPrevious()
            default: return false
            }
            return true
        }
        if arrows, tv.pad, let k: TVKey = [123: .left, 124: .right, 125: .down, 126: .up, 36: .ok, 76: .ok, 51: .back][e.keyCode] {
            castKey(k); return true
        }
        switch e.keyCode {
        case 49 where !(arrows && NSApp.isFullKeyboardAccessEnabled): castTogglePlay()   // (senão o espaço é do botão escolhido)
        case 123 where arrows: castSeek(by: -5)
        case 124 where arrows: castSeek(by: 5)
        case 126 where arrows: nudgeVolume(true)
        case 125 where arrows: nudgeVolume(false)
        default:
            switch c {
            case "k": castTogglePlay()
            case "j": castSeek(by: -10)
            case "l": castSeek(by: 10)
            case "m": castToggleMute()
            case "c": castToggleCaptions()
            default: return false
            }
        }
        return true
    }

    /// Atalhos do leitor (só no ecrã de vídeo e fora do campo de pesquisa)
    private func playerKey(_ e: NSEvent) -> NSEvent? {
        guard lightVideo != nil,
              !(NSApp.keyWindow?.firstResponder is NSTextView),
              e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return e }
        if e.modifierFlags.contains(.shift) {   // ⇧N seguinte · ⇧P anterior (como no YouTube)
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "n": controlsPing += 1; playNext(); return nil
            case "p": controlsPing += 1; playPrevious(); return nil
            default: break
            }
        }
        if !e.modifierFlags.contains(.shift), handleTrayKey(e.keyCode) { return nil }
        controlsPing += 1
        switch e.keyCode {
        case 49: togglePlay()                                   // espaço
        case 123: seek(by: -5)                                  // ←
        case 124: seek(by: 5)                                   // →
        case 126 where shortsMode && !miniPlayer: previousShort()          // ↑ Short anterior
        case 125 where shortsMode && !miniPlayer: nextShort()              // ↓ Short seguinte
        case 126: nudgeVolume(true)   // ↑
        case 125: nudgeVolume(false)   // ↓
        case 53 where shortsMode && !miniPlayer && !playerFullscreen: exitShorts()   // esc: sai dos Shorts
        case 53 where musicShown: setMusicMode(false)   // esc: volta ao vídeo
        case 53: if playerFullscreen { toggleFullscreen() } else { return e } // esc
        default:
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "k": togglePlay()
            case "j": seek(by: -10)
            case "l": seek(by: 10)
            case "m": toggleMute()
            case "f": toggleFullscreen()
            case "t" where !playerFullscreen && !shortsMode && !miniPlayer:   // modo cinema
                let d = TestMode.defaults
                withAnimation(.smooth(duration: 0.3)) { d.set(!d.bool(forKey: Pref.theater), forKey: Pref.theater) }
            case "n" where trayChoice != nil || trayAvailable: toggleTray()   // "A seguir" em ecrã inteiro
            case "z" where fillAvailable: setFill(!fillScreen)   // cortar as faixas pretas
            case "c" where isCastingYouTube: castToggleCaptions()
            case "c": setCaptions(player.caption.isEmpty ? (player.captionTracks.first?.code ?? "") : "")
            case "v" where musicAvailable: setMusicMode(!musicMode)   // modo música
            case "a": toggleAudioOnly()                          // só áudio
            case "r": cycleLoopSection()                         // repetir um troço
            case "s" where !isCastingYouTube: captureFrame(save: false)   // copiar a imagem
            case "<": stepRate(-1)
            case ">": stepRate(1)
            case ",": stepFrame(-1)
            case ".": stepFrame(1)
            case let c? where c.count == 1 && Int(c) != nil: seek(tenths: Int(c)!)
            default: return e
            }
        }
        return nil
    }

    /// Voltar/avançar: deslizar com três dedos e botões laterais do rato (4/5).
    /// Nas páginas do YouTube o próprio WebKit já trata do gesto de dois dedos.
    private func backForwardGesture(_ e: NSEvent) -> NSEvent? {
        guard !showProfiles else { return e }
        // nas Definições, numa folha ou noutra janela não se muda a página que está por trás
        if let main = webView.window, main.attachedSheet != nil || (e.window != nil && e.window !== main) { return e }
        if e.type == .otherMouseDown {
            if e.buttonNumber == 3 { goBack(); return nil }
            if e.buttonNumber == 4 { goForward(); return nil }
            return e
        }
        if e.deltaX > 0 { goBack(); return nil }
        if e.deltaX < 0 { goForward(); return nil }
        return e
    }

    /// Shorts: deslizar por cima do vídeo (ou das setas) muda de Short; o painel ao lado desliza normalmente
    private func shortsScrolled(_ e: NSEvent) -> NSEvent? {
        guard shortsMode, !miniPlayer, lightVideo != nil,
              e.window === webView.window, e.window?.attachedSheet == nil else { return e }
        let p = webView.convert(e.locationInWindow, from: nil)
        let area = webView.bounds
        guard p.x <= area.maxX + 24 + ShortsLayout.railWidth, p.y >= area.minY, p.y <= area.maxY else { return e }
        let phase: ShortsScroll.Phase = !e.momentumPhase.isEmpty ? .momentum
            : e.phase.contains(.began) ? .began
            : e.phase.contains(.ended) || e.phase.contains(.cancelled) ? .ended
            : e.phase.isEmpty ? .wheel : .changed
        scrollShorts(e.scrollingDeltaY, phase, at: e.timestamp)
        return nil
    }

    /// Fechar, redimensionar e ecrã inteiro
    private func observeWindow() {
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
