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
            return l.isEmpty ? [YTAccount(id: defaultId, name: "Conta principal")] : l
        }
        set { if let d = try? JSONEncoder().encode(newValue) { TestMode.defaults.set(d, forKey: listKey) } }
    }

    static var activeId: String { TestMode.defaults.string(forKey: activeKey) ?? defaultId }
    static func setActive(_ id: String) { TestMode.defaults.set(id, forKey: activeKey) }

    static func store(for id: String) -> WKWebsiteDataStore {
        guard id != defaultId, let uuid = UUID(uuidString: id) else { return .default() }
        return WKWebsiteDataStore(forIdentifier: uuid)
    }

    /// Sessão do arranque: a conta ativa (em testes, uma sessão temporária, a não ser com TL_TEST_PERSIST)
    static func initialStore() -> WKWebsiteDataStore {
        if TestMode.isOn && !TestMode.flag("PERSIST") { return .nonPersistent() }
        return store(for: activeId)
    }

    static func add() -> YTAccount {
        let a = YTAccount(id: UUID().uuidString, name: "Conta nova")
        list = list + [a]
        return a
    }

    /// Apaga a conta e o cofre dela (cookies, sessão). A conta principal não se apaga.
    static func remove(_ id: String) async {
        guard id != defaultId else { return }
        list = list.filter { $0.id != id }
        if let uuid = UUID(uuidString: id) { try? await WKWebsiteDataStore.remove(forIdentifier: uuid) }
    }

    /// Nome, @ e foto da conta (do menu de conta do YouTube)
    static func refreshInfo(id: String, store: WKWebsiteDataStore) async -> [YTAccount]? {
        guard let data = try? await HomeFeed.signedPOST("account/account_menu", body: [:], store: store),
              let root = try? JSONSerialization.jsonObject(with: data),
              let h = J.first("activeAccountHeaderRenderer", in: root) as? [String: Any] else { return nil }
        let name = J.runs(h["accountName"]), handle = J.runs(h["channelHandle"])
        let photo = (J.first("thumbnails", in: h["accountPhoto"] ?? [:]) as? [[String: Any]])?.last?["url"] as? String
        guard !name.isEmpty else { return nil }
        var l = list
        if let i = l.firstIndex(where: { $0.id == id }) {
            l[i].name = name; l[i].handle = handle; l[i].photo = photo
        } else {
            l.append(YTAccount(id: id, name: name, handle: handle, photo: photo))
        }
        list = l
        return l
    }
}
