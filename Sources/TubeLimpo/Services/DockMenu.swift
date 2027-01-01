import AppKit

/// Botão direito no ícone da Dock: pausar e passar ao seguinte sem abrir a janela, ou voltar ao que ficou a meio.
extension Browser {
    func dockMenu() -> NSMenu? {
        guard !showProfiles else { return nil }   // ainda não se sabe de quem são os vídeos
        let menu = NSMenu()
        menu.autoenablesItems = false
        if lightVideo != nil || isCastingYouTube {
            if let t = (isCastingYouTube ? tv.video : lightVideo)?.title, !t.isEmpty { menu.addItem(.sectionHeader(title: Self.short(t))) }
            let paused = isCastingYouTube ? tv.state.paused : player.paused
            menu.addItem(ActionItem(paused ? L("Reproduzir") : L("Pausar")) { [weak self] in self?.togglePlay() })
            if isCastingYouTube || nextVideo != nil {
                menu.addItem(ActionItem(L("Seguinte")) { [weak self] in self?.playNext() })
            }
            return menu
        }
        // o que estava a tocar quando a app fechou e depois os outros a meio
        let saved = continueOffer ?? LastSession.load()
        var seen = Set<String>()
        let others = home.shelves.first { $0.kind == .continueWatching }?.videos ?? []
        let videos = ((saved.map { [$0.video] } ?? []) + others).filter { !$0.title.isEmpty && seen.insert($0.id).inserted }.prefix(3)
        guard !videos.isEmpty else { return nil }
        menu.addItem(.sectionHeader(title: L("Continuar a ver")))
        for v in videos {
            menu.addItem(ActionItem(Self.short(v.title)) { [weak self] in
                guard let self else { return }
                BackgroundLaunch.shared?.show()
                if let saved, saved.id == v.id { self.continueOffer = saved; self.resumeLastSession() } else { self.open(v) }
            })
        }
        return menu
    }

    /// Um título comprido alargava o menu até meio do ecrã
    nonisolated static func short(_ t: String) -> String { t.count > 50 ? t.prefix(49).trimmingCharacters(in: .whitespaces) + "…" : t }
}

@MainActor
private final class ActionItem: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("não se usa") }
    @objc private func fire() { run() }
}
