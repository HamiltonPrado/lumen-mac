import SwiftUI

/// Várias contas do YouTube, cada uma com o seu cofre de cookies (`Accounts`), e o ecrã "Quem está a ver?".
/// A troca de conta em si (`switchAccount`) está em `Browser.swift`, porque recria a WebView.

// MARK: - Contas

extension Browser {
    /// Junta uma conta: cofre novo (sem sessão) e abre o início de sessão da Google
    func addAccount() {
        let a = Accounts.add()
        accounts = Accounts.list
        switchAccount(to: a.id)
        signIn()
    }

    func removeAccount(_ a: YTAccount) {
        guard a.id != Accounts.defaultId else { return }
        if a.id == activeAccountId { switchAccount(to: Accounts.defaultId) }
        Task {
            await Accounts.remove(a.id)
            accounts = Accounts.list
            showToast(L("Conta removida deste Mac"))
        }
    }

    /// O que o Lumen guardou desta conta neste Mac: vídeos vistos, pesquisas e onde se ficou
    func eraseLocalHistory() {
        library.erase(); ResumeStore.erase(); LastSession.clear()
        continueOffer = nil
        watchLaterVersion += 1
        showToast(L("Histórico apagado deste Mac"))
    }

    var activeAccount: YTAccount? { accounts.first { $0.id == activeAccountId } }

    /// Prepara a foto redonda da conta em uso para a barra (a inicial colorida enquanto não há foto)
    func refreshAccountImage() {
        refreshAccountThumbs()
        guard let a = activeAccount else { accountImage = nil; return }
        let key = "\(a.id)|\(a.name)|\(a.photo ?? "")"
        guard key != accountImageKey else { return }
        accountImageKey = key
        accountImage = Self.roundAvatar(nil, name: a.name)
        guard let p = a.photo, let u = URL(string: p) else { return }
        Task {
            guard let img = await ImageLoader.shared.image(ChannelAvatar.sized(u, pixels: 88), maxPixel: 88),
                  accountImageKey == key else { return }
            accountImage = Self.roundAvatar(img, name: a.name)
        }
    }

    /// Fotos de 20 pt de todas as contas (menu da conta)
    private func refreshAccountThumbs() {
        for a in accounts {
            let key = "\(a.name)|\(a.photo ?? "")"
            guard accountThumbKeys[a.id] != key else { continue }
            accountThumbKeys[a.id] = key
            accountThumbs[a.id] = Self.roundAvatar(nil, name: a.name, size: 20)
            guard let p = a.photo, let u = URL(string: p) else { continue }
            let id = a.id
            Task {
                guard let img = await ImageLoader.shared.image(ChannelAvatar.sized(u, pixels: 88), maxPixel: 88),
                      accountThumbKeys[id] == key else { return }
                accountThumbs[id] = Self.roundAvatar(img, name: a.name, size: 20)
            }
        }
    }

    /// Imagem de 32 pt (do tamanho de um botão da barra): a foto recortada em círculo, ou a inicial num círculo de cor
    static func roundAvatar(_ photo: NSImage?, name: String, size: CGFloat = 32) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            let circle = NSBezierPath(ovalIn: r)
            circle.addClip()
            if let photo {
                // preencher o círculo sem deformar
                let s = photo.size, scale = max(r.width / max(s.width, 1), r.height / max(s.height, 1))
                let w = s.width * scale, h = s.height * scale
                photo.draw(in: NSRect(x: (r.width - w) / 2, y: (r.height - h) / 2, width: w, height: h))
            } else {
                NSColor.systemIndigo.setFill(); circle.fill()
                let letter = String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased() as NSString
                let font = NSFont.systemFont(ofSize: size * 0.5, weight: .semibold)
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
                let ts = letter.size(withAttributes: attrs)
                letter.draw(at: NSPoint(x: (r.width - ts.width) / 2, y: (r.height - ts.height) / 2), withAttributes: attrs)
            }
            // contorno fino, para a foto não se perder em fundos escuros
            if size >= 28 {
                NSColor.white.withAlphaComponent(0.18).setStroke()
                let ring = NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)); ring.lineWidth = 1; ring.stroke()
            }
            return true
        }
        img.isTemplate = false
        return img
    }

    /// Lê o nome e a foto da conta em uso (depois de iniciar sessão, e uma vez por arranque)
    func refreshActiveAccountInfo() {
        let id = activeAccountId, store = webView.configuration.websiteDataStore
        Task {
            if let l = await Accounts.refreshInfo(id: id, store: store) { accounts = l }
            // as outras contas também (o nome ou a foto podem ter mudado; cada uma usa o seu cofre)
            for a in Accounts.list where a.id != id {
                if let l = await Accounts.refreshInfo(id: a.id, store: Accounts.store(for: a.id)) { accounts = l }
            }
        }
    }
}

extension Browser {
    /// Escolheu um perfil no "Quem está a ver?"
    func chooseProfile(_ a: YTAccount) {
        // os perfis de exemplo dos testes não têm sessão: escolhê-los abria a conta principal
        if TestMode.isOn, a.id.hasPrefix("test-") { return }
        withAnimation(.smooth(duration: 0.3)) { showProfiles = false }
        if a.id != activeAccountId { switchAccount(to: a.id) }
    }

    /// Mede o espaço livre entre o item à esquerda da foto (Explorar) e a pesquisa, para a foto
    /// ficar encostada à pesquisa. Deixa 10 pt para cada espaço flexível; nunca menos que a foto.
    func measureAccountSlot() {
        guard let w = webView.window, let tb = w.toolbar, tb.isVisible,
              let root = w.contentView?.superview else { return }
        let items = tb.items
        guard let s = items.firstIndex(where: { $0.itemIdentifier.rawValue.hasSuffix(".search") }), s >= 2,
              items[s - 1].itemIdentifier == .flexibleSpace,
              let mine = items[s - 2].view, mine.window != nil else { return }
        func frame(_ v: NSView) -> NSRect { v.convert(v.bounds, to: nil) }
        // o campo de pesquisa (o item da pesquisa não dá a vista): o primeiro NSSearchField da barra
        func findSearch(_ v: NSView) -> NSView? {
            if v is NSSearchField { return v }
            for c in v.subviews { if let f = findSearch(c) { return f } }
            return nil
        }
        // a largura normal da pesquisa e a margem à direita (guardadas quando o campo está aberto):
        // medir a posição atual não serve, porque se a foto ocupar demasiado a pesquisa encolhe
        if let f = findSearch(root).map(frame), f.width > 120 {
            AccountSlotMetrics.searchWidth = max(AccountSlotMetrics.searchWidth, f.width)
            AccountSlotMetrics.rightInset = w.frame.width - f.maxX
        }
        guard AccountSlotMetrics.searchWidth > 0 else { return }
        let me = frame(mine)
        let b = w.frame.width - AccountSlotMetrics.rightInset - AccountSlotMetrics.searchWidth
        // o item mais à direita antes da foto (Explorar), venha de onde vier na lista
        let a = items.compactMap { $0 === items[s - 2] ? nil : $0.view }
            .filter { $0.window != nil }
            .map { frame($0).maxX }
            .filter { $0 <= me.minX + 1 }
            .max() ?? me.minX
        let free = (b - a - 20).rounded()
        let slot: CGFloat = free >= 48 ? free : 0      // pouco espaço: a barra decide sozinha
        if abs(slot - accountSlot) > 1 { accountSlot = slot }
    }
}

/// Medidas da pesquisa na barra, guardadas para calcular a área da foto
@MainActor enum AccountSlotMetrics {
    static var searchWidth: CGFloat = 0
    static var rightInset: CGFloat = 4
}
