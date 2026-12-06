import SwiftUI
import WebKit

/// Mantém a sessão do YouTube viva.
/// Num navegador, o próprio site renova de vez em quando os cookies da sessão. No Lumen quase tudo
/// são ecrãs nativos (o site quase não abre), por isso essa renovação não acontecia e, passados
/// uns dias, o YouTube dava a sessão como terminada. Duas coisas resolvem isso:
///  1. os cookies que o YouTube devolve nos pedidos da app passam a ser guardados (HomeFeed.cookieSink);
///  2. de poucas em poucas horas abre-se o site, escondido, durante uns segundos, para ele renovar a sessão.
extension Browser {
    private static let lastRefreshKey = "sessionLastRefresh"

    /// Os cookies devolvidos vão para o cofre da conta em uso
    func bindCookieSink() {
        let store = webView.configuration.websiteDataStore
        HomeFeed.cookieSink = { cookies in
            Task { @MainActor in
                for c in cookies { await store.httpCookieStore.setCookie(c) }
            }
        }
    }

    func installSessionKeeper() {
        bindCookieSink()
        refreshSessionIfDue()
        // e depois a cada 3 horas enquanto a app estiver aberta
        Timer.scheduledTimer(withTimeInterval: 3 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshSessionIfDue() }
        }
    }

    func refreshSessionIfDue(force: Bool = false) {
        guard !TestMode.isOn || TestMode.flag("SESSION") else { return }
        let last = UserDefaults.standard.double(forKey: Self.lastRefreshKey)
        guard force || Date().timeIntervalSince1970 - last > 3 * 3600, sessionKeeperView == nil else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = webView.configuration.websiteDataStore
        config.mediaTypesRequiringUserActionForPlayback = .all   // não toca nada
        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
        wv.customUserAgent = Browser.safariUA
        sessionKeeperView = wv
        // uma página leve com sessão: o site corre os seus scripts e renova os cookies
        wv.load(URLRequest(url: URL(string: "https://www.youtube.com/account")!))
        TestMode.log("SESSION a renovar a sessão")
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
            guard let self, let wv = self.sessionKeeperView else { return }
            wv.stopLoading()
            self.sessionKeeperView = nil
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastRefreshKey)
            TestMode.log("SESSION renovada (página fechada)")
        }
    }
}

extension Browser {
    /// Abre o início de sessão da Google para o YouTube, dentro da app. No fim, o YouTube
    /// volta para "/" e a app mostra o Início nativo (decidePolicyFor), já com a sessão nova.
    func signIn() {
        leaveNative()
        lightVideo = nil
        let next = "https://www.youtube.com/signin?action_handle_signin=true&app=desktop&next=%2F"
        var c = URLComponents(string: "https://accounts.google.com/ServiceLogin")!
        c.queryItems = [URLQueryItem(name: "service", value: "youtube"), URLQueryItem(name: "passive", value: "true"),
                        URLQueryItem(name: "continue", value: next)]
        if let u = c.url { webView.load(URLRequest(url: u)) }
    }
}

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
