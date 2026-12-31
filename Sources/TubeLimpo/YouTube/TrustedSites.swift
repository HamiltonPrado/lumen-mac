import Foundation

/// Que endereços abrem dentro do Lumen e para onde pode ir a sessão. Tudo o resto vai para o navegador:
/// a app não mostra o endereço, por isso uma página falsa de início de sessão passava por verdadeira.
enum TrustedSites {
    /// Os domínios da Google por país (google.com/supported_domains). Uma lista, e não "começa por accounts.google.":
    /// accounts.google.outrosite.com é de quem tiver outrosite.com.
    private static let googleDomains: Set<String> = Set("""
        com ad ae al am as at az ba be bf bg bi bj bs bt by ca cat cd cf cg ch ci cl cm cn cv cz de dj dk dm dz ee es fi \
        fm fr ga ge gg gl gm gr gy hn hr ht hu ie im iq is it je jo kg ki kz la li lk lt lu lv md me mg mk ml mn mu mv mw \
        ne nl no nr nu pl pn ps pt ro rs ru rw sc se sh si sk sm sn so sr st td tg tl tm tn to tt vu ws \
        co.ao co.bw co.ck co.cr co.id co.il co.in co.jp co.ke co.kr co.ls co.ma co.mz co.nz co.th co.tz co.ug co.uk co.uz \
        co.ve co.vi co.za co.zm co.zw com.af com.ag com.ar com.au com.bd com.bh com.bn com.bo com.br com.bz com.co com.cu \
        com.cy com.do com.ec com.eg com.et com.fj com.gh com.gi com.gt com.hk com.jm com.kh com.kw com.lb com.ly com.mm \
        com.mt com.mx com.my com.na com.ng com.ni com.np com.om com.pa com.pe com.pg com.ph com.pk com.pr com.py com.qa \
        com.sa com.sb com.sg com.sl com.sv com.tj com.tr com.tw com.ua com.uy com.vc com.vn
        """.split(whereSeparator: \.isWhitespace).map { "google." + $0 })

    static func isYouTube(_ host: String) -> Bool { host == "youtube.com" || host.hasSuffix(".youtube.com") }

    /// Início de sessão da Google (accounts.google.com, accounts.google.pt…)
    static func isGoogleLogin(_ url: URL) -> Bool {
        guard let h = url.host()?.lowercased() else { return false }
        if h == "accounts.youtube.com" { return true }
        if h.hasPrefix("accounts.") { return googleDomains.contains(String(h.dropFirst("accounts.".count))) }
        return ["google.com", "www.google.com"].contains(h) && ["/signin", "/accounts/"].contains { url.path().hasPrefix($0) }
    }

    /// Abre dentro da app: o YouTube, o leitor e o início de sessão. As outras páginas da Google ficam de fora:
    /// no Sites, nos Forms ou no googleusercontent.com qualquer pessoa publica o que quiser.
    static func isInternal(_ url: URL) -> Bool {
        guard let h = url.host()?.lowercased() else { return true }   // about:blank
        return h == "player.tubelimpo.local" || h == "youtu.be" || isYouTube(h) || isGoogleLogin(url)
            // passos do início de sessão: consentimento, confirmação da conta e "não sou um robô"
            || ["consent.google.com", "myaccount.google.com", "gds.google.com"].contains(h)
            || h == "www.google.com" && url.path().hasPrefix("/sorry")
    }

    static func isWeb(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host()?.isEmpty == false }

    /// A sessão pode seguir de um endereço para o outro? Só por https e dentro do mesmo site.
    static func keepsSession(from: URL?, to: URL?) -> Bool {
        guard let a = from?.host()?.lowercased(), let to, to.scheme?.lowercased() == "https", let b = to.host()?.lowercased() else { return false }
        return a == b || isYouTube(a) && isYouTube(b)
    }
}

/// Pedidos com a sessão da pessoa. Num redirecionamento, o macOS repete os cabeçalhos no servidor novo, e o cookie
/// ia atrás: aqui sai do pedido se o destino for outro site.
final class SessionRequests: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = SessionRequests()

    /// Sem nada em disco: a cache normal guardava o pedido inteiro, com o cookie da sessão em texto simples
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil; c.httpCookieStorage = nil; c.urlCredentialStorage = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    static func data(for req: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: req, delegate: shared)
    }

    /// Uma vez: apaga a cache das versões que guardavam lá esses pedidos (as miniaturas voltam a descarregar-se)
    static func clearOldCache() {
        guard !TestMode.isOn, !UserDefaults.standard.bool(forKey: "sessionCacheCleared") else { return }
        URLCache.shared.removeAllCachedResponses()
        UserDefaults.standard.set(true, forKey: "sessionCacheCleared")
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        Self.redirected(request, from: response.url)
    }

    static func redirected(_ request: URLRequest, from: URL?) -> URLRequest {
        guard !TrustedSites.keepsSession(from: from, to: request.url) else { return request }
        var r = request
        for h in ["Cookie", "Authorization"] { r.setValue(nil, forHTTPHeaderField: h) }
        return r
    }
}
