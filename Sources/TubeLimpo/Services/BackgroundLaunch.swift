import AppKit
import ServiceManagement

/// "Abrir ao iniciar sessão, em segundo plano": o Lumen arranca com o Mac, sem janela nem ícone na Dock,
/// só para os avisos de vídeos novos. Ao abri-lo (Finder, Spotlight, Dock) ou ao clicar num aviso, a janela aparece.
/// Com a opção ligada, fechar a janela volta a escondê-lo em vez de o deixar na Dock; ⌘Q fecha-o de vez.
@MainActor
final class BackgroundLaunch: NSObject, ObservableObject, NSApplicationDelegate {
    static private(set) weak var shared: BackgroundLaunch?

    @Published private(set) var enabled = false
    @Published private(set) var needsApproval = false
    /// Arrancou escondido (início de sessão) e a janela ainda não foi pedida
    private(set) var hidden = false
    /// A janela escondida (uma janela fora do ecrã deixa de contar como "pode ser principal")
    private weak var parked: NSWindow?
    /// A janela principal que existe agora (também escondida ou minimizada); nil depois de fechada
    weak var current: NSWindow?
    /// Cria uma janela principal nova: depois de fechada, o SwiftUI deita a antiga fora e não a repõe sozinho
    var openMain: (() -> Void)?

    /// Abre um link recebido de outra app; o que chegar antes de a janela existir fica à espera
    var openText: ((String) -> Void)? { didSet { if let t = pendingText, let openText { pendingText = nil; DispatchQueue.main.async { openText(t) } } } }
    private var pendingText: String?

    override init() {
        super.init()
        Self.shared = self
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        enabled = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }

    func setEnabled(_ on: Bool) {
        guard !TestMode.isOn else { return }   // os testes nunca mexem nos itens de início de sessão
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Lumen: itens de início de sessão: \(error.localizedDescription)")
        }
        refresh()
    }

    // MARK: NSApplicationDelegate

    func applicationWillFinishLaunching(_ notification: Notification) {
        if launchedAtLogin() { hide() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        if hidden { hideWindowsWhenCreated(tries: 20) }
        // o macOS pode repor "sem janelas" (a janela estava fechada quando a app terminou): abre-se uma
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard !self.hidden, self.current == nil, Self.mainWindow == nil else { return }
            TestMode.log("BACKGROUND arrancou sem janela: a abrir uma")
            self.openMain?()
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            let closing = note.object as? NSWindow
            Task { @MainActor in self.windowWillClose(closing) }
        }
    }

    /// Abrir o Lumen enquanto está escondido (Finder, Spotlight, Dock)
    /// A fechar a app: envia o último troço visto ao histórico do YouTube
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { WatchHistory.shared.finish(); WatchStats.shared.flush() }
        Thread.sleep(forTimeInterval: 0.4)   // dá tempo ao pedido de sair
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if hidden || !flag { show(); return false }
        return true
    }

    var dockMenu: (() -> NSMenu?)?
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { dockMenu?() }

    // MARK: Serviços do macOS

    /// «Abrir no Lumen», no menu Serviços das outras apps (NSServices no Info.plist).
    /// O texto vem de fora: openDropped só aceita links do YouTube, e só navega
    @objc func openInLumen(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = pboard.string(forType: .string) ?? pboard.string(forType: .URL) else { return }
        TestMode.log("SERVICO texto=\(text.count)")
        show()
        if let openText { openText(text) } else { pendingText = text }
    }

    // MARK: Mostrar e esconder

    /// Mostra a janela principal (também usado pelos avisos e pela barra de menus)
    func show() {
        hidden = false
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        let w = Self.mainWindow ?? parked ?? current
        if let w {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        } else { openMain?() }
        parked = nil
        TestMode.log("BACKGROUND mostrar janela=\(w != nil) visível=\(w?.isVisible ?? false)")
    }

    private func hide() {
        hidden = true
        NSApp.setActivationPolicy(.accessory)
        TestMode.log("BACKGROUND escondido")
    }

    /// O SwiftUI cria a janela logo a seguir a arrancar: esconde-a assim que existir
    private func hideWindowsWhenCreated(tries: Int) {
        guard hidden else { return }
        if let w = Self.mainWindow {
            parked = w
            w.orderOut(nil)
            TestMode.log("BACKGROUND janela escondida")
            return
        }
        guard tries > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.hideWindowsWhenCreated(tries: tries - 1) }
    }

    /// Com a opção ligada, fechar a última janela esconde o Lumen (continua a ver os canais com sininho)
    private func windowWillClose(_ w: NSWindow?) {
        if let w, w === current { current = nil }
        guard enabled, let w, w == Self.mainWindow else { return }
        DispatchQueue.main.async {
            guard Self.mainWindow?.isVisible != true else { return }
            self.hide()   // a janela fechou: ao reabrir cria-se uma nova (openMain)
        }
    }

    static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.canBecomeMain && !($0.identifier?.rawValue.contains("Settings") ?? false) }
    }

    /// O macOS marca a abertura com "aberto como item de início de sessão"
    private func launchedAtLogin() -> Bool {
        if TestMode.isOn { return TestMode.flag("BACKGROUND") }
        guard SMAppService.mainApp.status == .enabled else { return false }
        let event = NSAppleEventManager.shared().currentAppleEvent
        let asLoginItem = event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        // reserva: o Mac acabou de arrancar (nos primeiros 3 minutos ninguém abre o Lumen à mão tão depressa)
        return asLoginItem || ProcessInfo.processInfo.systemUptime < 180
    }
}
