import Foundation
import WebKit

/// Uma conta do YouTube no Lumen. Cada uma tem o seu "cofre" de sessão (WKWebsiteDataStore próprio),
/// por isso mudar de conta não termina a sessão de nenhuma.
struct YTAccount: Codable, Identifiable, Hashable, Sendable {
    let id: String          // "default" (a primeira) ou um UUID
    var name: String
    var handle: String = ""
    var photo: String?
}

@MainActor
enum Accounts {
    private static let listKey = "ytAccounts", activeKey = "ytActiveAccount"
    static let defaultId = "default"

    static var list: [YTAccount] {
        get {
            let l = (TestMode.defaults.data(forKey: listKey)).flatMap { try? JSONDecoder().decode([YTAccount].self, from: $0) } ?? []
            return l.isEmpty ? [YTAccount(id: defaultId, name: L("Conta principal"))] : l
        }
        set { if let d = try? JSONEncoder().encode(newValue) { TestMode.defaults.set(d, forKey: listKey) } }
    }

    static var activeId: String { TestMode.defaults.string(forKey: activeKey) ?? defaultId }
    static func setActive(_ id: String) { TestMode.defaults.set(id, forKey: activeKey) }

    /// O que cada conta vê fica à parte. A principal usa o nome antigo: é dela o que já estava guardado
    static func key(_ name: String, _ id: String) -> String { id == defaultId ? name : name + "." + id }

    static func store(for id: String) -> WKWebsiteDataStore {
        guard id != defaultId, let uuid = UUID(uuidString: id) else { return .default() }
        return WKWebsiteDataStore(forIdentifier: uuid)
    }

    /// Sessão do arranque: a conta ativa (em testes, uma sessão temporária, a não ser com TL_TEST_PERSIST)
    static func initialStore() -> WKWebsiteDataStore {
        if TestMode.isOn && !TestMode.flag("PERSIST") { return .nonPersistent() }
        return store(for: activeId)
    }

    /// Contas criadas desde que a app abriu
    static var created = Set<String>()

    static func add() -> YTAccount {
        let a = YTAccount(id: UUID().uuidString, name: L("Conta nova"))
        list = list + [a]
        created.insert(a.id)
        return a
    }

    /// Apaga a conta e o cofre dela (cookies, sessão). A conta principal não se apaga.
    static func remove(_ id: String) async {
        guard id != defaultId else { return }
        // os cofres são os da app verdadeira: um teste só pode apagar uma conta que ele próprio criou
        guard !TestMode.isOn || created.contains(id) else { TestMode.log("CONTAS recusado: não é uma conta de teste"); return }
        list = list.filter { $0.id != id }
        QueueStore.remove(id)
        WatchStats.remove(id)
        for name in ["personalLibrary", "recentSearches", "resumePositions", "lastSession",
                     "homeImpressions", "homeHeroShown", "homeDismissed"] {
            TestMode.defaults.removeObject(forKey: key(name, id))
        }
        guard let uuid = UUID(uuidString: id) else { return }
        // o macOS recusa apagar um cofre ainda em uso (acabou de se sair dessa conta): esvazia-o primeiro
        let store = WKWebsiteDataStore(forIdentifier: uuid)
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        try? await WKWebsiteDataStore.remove(forIdentifier: uuid)
    }

    /// Nome, @ e foto da conta (do menu de conta do YouTube)
    static func refreshInfo(id: String, store: WKWebsiteDataStore) async -> [YTAccount]? {
        guard let data = try? await HomeFeed.signedPOST("account/account_menu", body: [:], store: store),
              let root = try? JSONSerialization.jsonObject(with: data),
              let h = J.first("activeAccountHeaderRenderer", in: root) as? [String: Any] else { return nil }
        let name = J.runs(h["accountName"]), handle = J.runs(h["channelHandle"])
        let ytPhoto = (J.first("thumbnails", in: h["accountPhoto"] ?? [:]) as? [[String: Any]])?.last?["url"] as? String
        guard !name.isEmpty else { return nil }
        // a foto do canal do YouTube muitas vezes é só a inicial gerada; a da conta Google é a que a pessoa escolheu
        let gPhoto = await googlePhoto(store: store)
        if TestMode.isOn { print("ACCOUNT \(id.prefix(8)) google=\(gPhoto ?? "-") yt=\(ytPhoto ?? "-")") }
        let photo = gPhoto ?? ytPhoto
        var l = list
        if let i = l.firstIndex(where: { $0.id == id }) {
            l[i].name = name; l[i].handle = handle; l[i].photo = photo
        } else if id != defaultId {
            return nil   // foi apagada enquanto se esperava pela resposta: não volta à lista
        } else {
            l.append(YTAccount(id: id, name: name, handle: handle, photo: photo))
        }
        list = l
        return l
    }

    static func isDefaultGooglePhoto(_ s: String) -> Bool { s.contains("/AAAAAAAAAAI/AAAAAAAAAAA/") }

    /// Foto da conta Google com sessão neste cofre (a mesma do canto do Gmail).
    /// `ListAccounts` devolve as contas Google com sessão: [["gaia.l.a", 1, nome, email, foto, …], …].
    static func googlePhoto(store: WKWebsiteDataStore) async -> String? {
        let cookies = await store.httpCookieStore.allCookies().filter { $0.domain.hasSuffix("google.com") }
        guard !cookies.isEmpty,
              var req = URL(string: "https://accounts.google.com/ListAccounts?gpsia=1&source=ChromiumBrowser&json=standard").map({ URLRequest(url: $0) })
        else { return nil }
        req.httpMethod = "POST"   // por GET a Google responde 400
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue(cookies.filter { $0.domain.hasSuffix("accounts.google.com") || $0.domain == ".google.com" }
                        .map { "\($0.name)=\($0.value)" }.joined(separator: "; "), forHTTPHeaderField: "Cookie")
        req.setValue(HomeFeed.userAgent, forHTTPHeaderField: "User-Agent")
        req.httpShouldHandleCookies = false
        req.timeoutInterval = 15
        guard let (data, _) = try? await SessionRequests.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              root.count > 1, let accounts = root[1] as? [[Any]] else { return nil }
        // a primeira com sessão válida (índice 9 = 1); cada cofre do Lumen tem normalmente só uma
        let a = accounts.first { $0.count > 9 && ($0[9] as? Int) == 1 } ?? accounts.first
        guard let a, a.count > 4, var s = a[4] as? String, s.hasPrefix("http") else { return nil }
        // sem foto escolhida a Google devolve a silhueta genérica (".../AAAAAAAAAAI/AAAAAAAAAAA/..."): aí fica a do YouTube
        if isDefaultGooglePhoto(s) { return nil }
        // tamanho maior que o predefinido (s48), para o ecrã dos perfis
        // o tamanho vem no caminho (".../s48-c/photo.jpg") ou no fim ("...=s48-c")
        if let r = s.range(of: #"/s\d+(-c)?/"#, options: .regularExpression) { s.replaceSubrange(r, with: "/s400-c/") }
        else if let r = s.range(of: #"=s\d+[^/]*$"#, options: .regularExpression) { s.replaceSubrange(r, with: "=s400-c") }
        return s
    }
}
