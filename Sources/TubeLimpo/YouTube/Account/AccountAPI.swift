import Foundation
import WebKit

/// Gosto e subscrição de um vídeo, com a sessão desta pessoa.
struct VideoAccountState: Sendable, Equatable {
    var videoId = ""
    var loggedIn = false
    var liked = false
    var likeCountIfLiked = ""        // "19 mil" (texto do YouTube, já arredondado)
    var likeCountIfIndifferent = ""
    var likeParams: String?
    var removeLikeParams: String?
    var channelId: String?
    var subscribed = false
    var subscribeParams: String?
    var unsubscribeParams: String?

    var likeCount: String { liked ? likeCountIfLiked : likeCountIfIndifferent }
}

/// Ações da conta pela API interna do YouTube (as mesmas que o site usa ao carregar nos botões).
enum AccountAPI {
    /// Estado de gosto/subscrição: pede a página do vídeo à API com a sessão.
    @MainActor
    static func state(videoId: String, store: WKWebsiteDataStore) async -> VideoAccountState? {
        guard let data = try? await HomeFeed.signedPOST("next", body: ["videoId": videoId], store: store) else { return nil }
        return await Task.detached(priority: .userInitiated) { parse(data, videoId: videoId) }.value
    }

    private static func parse(_ data: Data, videoId: String) -> VideoAccountState? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        var s = VideoAccountState(videoId: videoId)
        let ctx = J.first("mainAppWebResponseContext", in: root) as? [String: Any]
        s.loggedIn = (ctx?["loggedOut"] as? Bool) == false
        if let e = J.first("likeStatusEntity", in: root) as? [String: Any] {
            s.liked = (e["likeStatus"] as? String) == "LIKE"
        }
        if let c = J.first("likeCountEntity", in: root) as? [String: Any] {
            s.likeCountIfLiked = (c["likeCountIfLiked"] as? [String: Any])?["content"] as? String ?? ""
            s.likeCountIfIndifferent = (c["likeCountIfIndifferent"] as? [String: Any])?["content"] as? String ?? ""
        }
        // nem sempre vem a contagem à parte: nesse caso está no texto do próprio botão de gosto
        if s.likeCountIfIndifferent.isEmpty {
            for case let b as [String: Any] in J.all("buttonViewModel", in: root)
            where (b["iconName"] as? String) == "LIKE" {
                if let t = b["title"] as? String, t.first?.isNumber == true {
                    s.likeCountIfIndifferent = t; s.likeCountIfLiked = t
                    break
                }
            }
        }
        for case let e as [String: Any] in J.all("likeEndpoint", in: root) {
            guard ((e["target"] as? [String: Any])?["videoId"] as? String) == videoId else { continue }
            if s.likeParams == nil, let p = e["likeParams"] as? String { s.likeParams = p }
            if s.removeLikeParams == nil, let p = e["removeLikeParams"] as? String { s.removeLikeParams = p }
        }
        if let b = J.first("subscribeButtonRenderer", in: root) as? [String: Any] {
            s.channelId = b["channelId"] as? String
            s.subscribed = b["subscribed"] as? Bool ?? false
            s.subscribeParams = (J.first("subscribeEndpoint", in: b) as? [String: Any])?["params"] as? String
            s.unsubscribeParams = (J.first("unsubscribeEndpoint", in: b) as? [String: Any])?["params"] as? String
        }
        // o estado mais recente vem nas "mutations" (o botão pode vir desatualizado)
        if let e = J.first("subscriptionStateEntity", in: root) as? [String: Any], let sub = e["subscribed"] as? Bool {
            s.subscribed = sub
        }
        return s
    }

    /// Pôr ou tirar o gosto. Devolve true se o YouTube aceitou.
    @MainActor
    static func setLike(_ on: Bool, _ s: VideoAccountState, store: WKWebsiteDataStore) async -> Bool {
        var body: [String: Any] = ["target": ["videoId": s.videoId]]
        if let p = (on ? s.likeParams : s.removeLikeParams)?.removingPercentEncoding { body["params"] = p }
        return (try? await HomeFeed.signedPOST(on ? "like/like" : "like/removelike", body: body, store: store)) != nil
    }

    /// Guardar ou tirar da lista "Ver mais tarde" (playlist WL). Devolve true se o YouTube confirmou.
    @MainActor
    static func setWatchLater(_ on: Bool, videoId: String, store: WKWebsiteDataStore) async -> Bool {
        await setInPlaylist(on, playlistId: "WL", videoId: videoId, store: store)
    }

    /// Subscrever ou cancelar um canal pela página do canal (o mesmo pedido que o botão do vídeo).
    @MainActor
    static func setSubscribed(_ on: Bool, channel: ChannelInfo, store: WKWebsiteDataStore) async -> Bool {
        var s = VideoAccountState()
        s.channelId = channel.channelId
        s.subscribeParams = channel.subscribeParams
        s.unsubscribeParams = channel.unsubscribeParams
        return await setSubscribed(on, s, store: store)
    }

    /// Subscrever ou cancelar a subscrição do canal do vídeo.
    @MainActor
    static func setSubscribed(_ on: Bool, _ s: VideoAccountState, store: WKWebsiteDataStore) async -> Bool {
        guard let ch = s.channelId else { return false }
        var body: [String: Any] = ["channelIds": [ch]]
        if let p = (on ? s.subscribeParams : s.unsubscribeParams)?.removingPercentEncoding { body["params"] = p }
        return (try? await HomeFeed.signedPOST(on ? "subscription/subscribe" : "subscription/unsubscribe",
                                               body: body, store: store)) != nil
    }
}
