import AppKit
import CoreGraphics
import WebKit

/// Quando deixas de olhar para a janela: pausa ao bloquear o Mac ou ao desligar os auscultadores e imagem em imagem ao minimizar.
extension Browser {
    static func isOn(_ key: String) -> Bool { TestMode.defaults.object(forKey: key) as? Bool ?? true }

    func installAwayObservers() {
        audioOutput = AudioOutput { [weak self] in self?.headphonesUnplugged() }
        // o bloqueio só é anunciado aqui; fechar a tampa chega como "vai dormir"
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pauseWhenLocked() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pauseWhenLocked() }
        }
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSWindow.willMiniaturizeNotification, object: nil, queue: .main) { [weak self] n in
            let w = n.object as? NSWindow
            MainActor.assumeIsolated { if let w, w === self?.webView.window { self?.windowMinimized() } }
        }
        nc.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: nil, queue: .main) { [weak self] n in
            let w = n.object as? NSWindow
            MainActor.assumeIsolated { if let w, w === self?.webView.window { self?.windowRestored() } }
        }
    }

    // MARK: - Bloquear o Mac

    /// O que se ouve sem olhar (música, só áudio) continua, e o que está numa TV também
    func pauseWhenLocked() {
        guard Self.isOn(Pref.pauseOnLock), !audioOnly, !musicMode, !isCastingYouTube else { return }
        pauseHere { TestMode.log("BLOQUEIO pausou=\($0)") }
    }

    // MARK: - Auscultadores

    /// Aqui a música também pára: o problema é o som passar para as colunas
    func headphonesUnplugged() {
        guard Self.isOn(Pref.pauseOnUnplug), !isCastingYouTube else { return }
        pauseHere { [weak self] paused in
            TestMode.log("AUSCULTADORES pausou=\(paused)")
            if paused { self?.showToast(L("Auscultadores desligados")) }
        }
    }

    /// Pausa o que estiver a tocar neste Mac e diz se havia alguma coisa a tocar
    private func pauseHere(_ then: @escaping @MainActor (Bool) -> Void) {
        if upcoming != nil || endedWaitingForNext { cancelUpcoming() }   // a contar para o seguinte: começava com o Mac bloqueado
        // por AirPlay o vídeo está noutro ecrã: é o próprio <video> que o sabe
        let js = """
          (() => { const v = document.querySelector('video.html5-main-video') || document.querySelector('video');
            if (v && !v.paused && !v.webkitCurrentPlaybackTargetIsWireless) { v.pause(); return true; } return false; })()
        """
        let done: @MainActor @Sendable (Result<Any, Error>) -> Void = { r in
            then((try? r.get()) as? Bool ?? false)
        }
        if lightVideo != nil {
            guard let frame = playerFrame else { return }
            webView.evaluateJavaScript(js, in: frame, in: .page, completionHandler: done)
        } else {
            webView.evaluateJavaScript(js, in: nil, in: .page, completionHandler: done)
        }
    }

    // MARK: - Minimizar

    /// `then` corre logo que o vídeo tenha a janelinha (ou já, se não for o caso): uma janela escondida podia recusá-la
    func windowMinimized(then: (@MainActor () -> Void)? = nil) {
        guard Self.isOn(Pref.pipOnMinimize), let video = lightVideo, let frame = playerFrame,
              !player.paused, !player.ended, !audioOnly, !musicMode, !isCastingYouTube else { then?(); return }
        // já em imagem em imagem (posta à mão): fica como está, também ao voltar
        let js = """
          (() => { const v = document.querySelector('video.html5-main-video') || document.querySelector('video');
            if (!v || !v.webkitSupportsPresentationMode || !v.webkitSupportsPresentationMode('picture-in-picture')
                || v.webkitPresentationMode !== 'inline' || v.webkitCurrentPlaybackTargetIsWireless) return false;
            v.webkitSetPresentationMode('picture-in-picture'); return true; })()
        """
        pipVideo = video.id
        webView.evaluateJavaScript(js, in: frame, in: .page) { [weak self] r in
            then?()
            guard let self, (try? r.get()) as? Bool == true else { return }
            TestMode.log("MINIMIZAR imagem em imagem pedida")
            self.watchPiPEnd(frame)
            if !self.autoPiP { self.autoPiP = true; self.followWindow() }
        }
    }

    /// Com o Organizador (Stage Manager), minimizar põe a janela na faixa do lado e a app não recebe aviso nenhum,
    /// nem ao ir nem ao voltar: enquanto o vídeo está na janelinha, vê-se o tamanho com que a janela está no ecrã.
    private func followWindow() {
        Task { [weak self] in
            var away = false
            for tick in 0... {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.autoPiP, let w = self.webView.window else { return }
                if w.isMiniaturized || Self.inStrip(w) {
                    if !away { TestMode.log("MINIMIZAR janela escondida faixa=\(!w.isMiniaturized)") }
                    away = true
                    // passou ao vídeo seguinte com a janela escondida: a janelinha vai atrás
                    if let id = self.lightVideo?.id, id != self.pipVideo, !self.player.paused, self.player.time > 1 { self.windowMinimized() }
                } else if away || tick >= 5 {
                    TestMode.log("MINIMIZAR janela de volta")
                    self.windowRestored(); return      // voltou (ou nem chegou a minimizar)
                }
            }
        }
    }

    static func inStrip(_ w: NSWindow) -> Bool {
        guard let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(w.windowNumber)) as? [[String: Any]])?.first,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: bounds) else { return false }
        return r.width < w.frame.width * 0.6
    }

    /// O botão amarelo (⌘M e o menu Janela carregam nele): primeiro a janelinha, depois minimiza
    func hookMinimizeButton(_ w: NSWindow) {
        guard let b = w.standardWindowButton(.miniaturizeButton) else { return }
        let hook = MinimizeHook { [weak self, weak w] in
            guard let self else { w?.miniaturize(nil); return }
            self.windowMinimized { w?.miniaturize(nil) }
        }
        minimizeHook = hook      // o botão não guarda o alvo
        b.target = hook
        b.action = #selector(MinimizeHook.run)
    }

    /// O botão "voltar" da janelinha tira o vídeo de lá: sem isto, ficava a tocar escondido na Dock
    private func watchPiPEnd(_ frame: WKFrameInfo) {
        let js = """
          const v = document.querySelector('video.html5-main-video') || document.querySelector('video');
          let entered = v.webkitPresentationMode === 'picture-in-picture';
          return await new Promise(done => {
            const f = () => {
              if (v.webkitPresentationMode === 'picture-in-picture') { entered = true; return; }
              if (!entered) return;
              v.removeEventListener('webkitpresentationmodechanged', f); setTimeout(() => done(!v.paused), 150);
            };
            v.addEventListener('webkitpresentationmodechanged', f);
          });
        """
        webView.callAsyncJavaScript(js, arguments: [:], in: frame, in: .page) { [weak self] r in
            guard let self, self.autoPiP, case .success(let playing) = r else { return }
            self.autoPiP = false
            guard playing as? Bool == true, let w = self.webView.window else { return }
            if w.isMiniaturized { w.deminiaturize(nil) }
            NSApp.activate()
            w.makeKeyAndOrderFront(nil)
        }
    }

    func windowRestored() {
        guard autoPiP, let frame = playerFrame else { return }
        autoPiP = false
        webView.evaluateJavaScript("""
          (() => { const v = document.querySelector('video.html5-main-video') || document.querySelector('video');
            if (v && v.webkitPresentationMode === 'picture-in-picture') v.webkitSetPresentationMode('inline'); })()
        """, in: frame, in: .page)
    }
}

@MainActor
final class MinimizeHook: NSObject {
    private let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run() { action() }
}
