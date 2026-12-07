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
        Task { if let l = await Accounts.refreshInfo(id: id, store: store) { accounts = l } }
    }
}

extension Browser {
    /// Escolheu um perfil no "Quem está a ver?"
    func chooseProfile(_ a: YTAccount) {
        withAnimation(.smooth(duration: 0.3)) { showProfiles = false }
        if a.id != activeAccountId { switchAccount(to: a.id) }
    }
}
