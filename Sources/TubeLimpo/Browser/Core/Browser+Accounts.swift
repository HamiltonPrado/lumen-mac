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
