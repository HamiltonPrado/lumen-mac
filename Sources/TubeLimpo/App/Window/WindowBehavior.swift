import AppKit
import SwiftUI

// MARK: - Barra de cima

/// Faixa invisível por baixo da barra de cima, por cima do conteúdo que passa por baixo do vidro
/// (destaque do Início, listas). Sem ela os cliques nas zonas vazias da barra iam para o conteúdo:
/// o duplo clique não ampliava a janela e arrastar não a movia. Os botões da barra ficam por cima.
struct TitlebarBand: View {
    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { WindowActions.titlebarDoubleClick() }
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
            .accessibilityHidden(true)
    }
}

@MainActor
enum WindowActions {
    static var mainWindow: NSWindow? {
        NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
    }

    /// O mesmo que o duplo clique na barra de qualquer app: segue a opção do macOS
    /// (Definições do Sistema › Secretária e Dock › "Fazer duplo clique na barra de título da janela para…").
    static func titlebarDoubleClick() {
        guard let w = mainWindow, !w.styleMask.contains(.fullScreen) else { return }
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": w.performMiniaturize(nil)   // pelo botão, como o ⌘M
        case "None": break
        case "Fill":
            if let s = w.screen?.visibleFrame { w.setFrame(s, display: true, animate: true) }
        default: w.performZoom(nil)
        }
    }
}

// MARK: - Tamanho e posição da janela

/// Lembra onde estava a janela para a abrir igual no próximo arranque. O ecrã inteiro não: entra-se nele
/// sobretudo pelo vídeo, e reabrir o Início em ecrã inteiro seria estranho.
@MainActor
enum WindowMemory {
    private static let frameKey = "windowFrame"
    private static weak var attached: NSWindow?   // fechar e reabrir cria outra janela: também conta
    private static var observers: [NSObjectProtocol] = []

    static func attach(_ w: NSWindow) {
        guard attached !== w else { return }
        attached = w
        if TestMode.isOn { print("WINDOW guardada: \(TestMode.defaults.string(forKey: frameKey) ?? "-")"); fflush(stdout) }
        if !TestMode.isOn || TestMode.flag("WINDOW") { restore(w) }
        let nc = NotificationCenter.default
        let save: @Sendable (Notification) -> Void = { n in
            Task { @MainActor in
                guard let w = n.object as? NSWindow, !w.styleMask.contains(.fullScreen) else { return }
                TestMode.defaults.set(NSStringFromRect(w.frame), forKey: frameKey)
            }
        }
        observers.forEach(nc.removeObserver)
        observers = [
            nc.addObserver(forName: NSWindow.didMoveNotification, object: w, queue: .main, using: save),
            nc.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: w, queue: .main, using: save),
        ]
    }

    private static func restore(_ w: NSWindow) {
        if let s = TestMode.defaults.string(forKey: frameKey) {
            let f = NSRectFromString(s)
            // só se ainda couber num ecrã ligado (o monitor externo pode já não estar lá)
            if f.width >= 600, f.height >= 400,
               let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersection(f).width >= 200 && $0.visibleFrame.intersection(f).height >= 150 }) {
                w.setFrame(constrain(f, to: screen.visibleFrame), display: true)
            }
        }
    }

    private static func constrain(_ f: NSRect, to s: NSRect) -> NSRect {
        let w = min(f.width, s.width), h = min(f.height, s.height)
        let x = min(max(f.minX, s.minX), s.maxX - w), y = min(max(f.minY, s.minY), s.maxY - h)
        return NSRect(x: x, y: y, width: w, height: h)
    }
}

/// Dá a janela onde a vista está, assim que existe.
struct WindowReader: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow) -> Void
    func makeNSView(context: Context) -> NSView { Probe(onWindow: onWindow) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Probe: NSView {
        let onWindow: @MainActor (NSWindow) -> Void
        init(onWindow: @escaping @MainActor (NSWindow) -> Void) { self.onWindow = onWindow; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let w = window { onWindow(w) }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
