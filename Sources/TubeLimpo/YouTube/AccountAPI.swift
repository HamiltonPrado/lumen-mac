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

    struct PlaylistOption: Identifiable, Sendable, Equatable {
        let id: String          // playlistId
        let title: String
        let privacy: String     // PRIVATE, UNLISTED, PUBLIC
        var contains: Bool
    }

    /// As playlists desta pessoa e se cada uma já tem o vídeo (o mesmo que a janela "Guardar" do YouTube).
    @MainActor
    static func playlists(for videoId: String, store: WKWebsiteDataStore) async -> [PlaylistOption]? {
        guard let data = try? await HomeFeed.signedPOST("playlist/get_add_to_playlist",
                                                        body: ["videoIds": [videoId]], store: store),
              let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return J.all("playlistAddToOptionRenderer", in: root).compactMap { any in
            guard let p = any as? [String: Any], let id = p["playlistId"] as? String else { return nil }
            return PlaylistOption(id: id, title: J.runs(p["title"]), privacy: p["privacy"] as? String ?? "",
                                  contains: (p["containsSelectedVideos"] as? String) == "ALL")
        }
    }

    /// Junta ou tira o vídeo de uma playlist (inclui "Ver mais tarde", que é a playlist WL).
    @MainActor
    static func setInPlaylist(_ on: Bool, playlistId: String, videoId: String, store: WKWebsiteDataStore) async -> Bool {
        let action: [String: Any] = on
            ? ["action": "ACTION_ADD_VIDEO", "addedVideoId": videoId]
            : ["action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID", "removedVideoId": videoId]
        guard let data = try? await HomeFeed.signedPOST("browse/edit_playlist",
                                                        body: ["playlistId": playlistId, "actions": [action]], store: store),
              let s = String(data: data, encoding: .utf8) else { return false }
        return s.contains("STATUS_SUCCEEDED")
    }

    /// Muda a ordem: põe o vídeo (setVideoId) logo a seguir a `after` (nil = para o topo)
    @MainActor
    static func moveInPlaylist(_ playlistId: String, setVideoId: String, after: String?, store: WKWebsiteDataStore) async -> Bool {
        var action: [String: Any] = ["action": "ACTION_MOVE_VIDEO_AFTER", "setVideoId": setVideoId]
        if let after { action["movedSetVideoIdPredecessor"] = after }
        guard let data = try? await HomeFeed.signedPOST("browse/edit_playlist",
                                                        body: ["playlistId": playlistId, "actions": [action]], store: store),
              let s = String(data: data, encoding: .utf8) else { return false }
        return s.contains("STATUS_SUCCEEDED")
    }

    /// Cria uma playlist já com o vídeo. Devolve o id novo.
    @MainActor
    static func createPlaylist(title: String, privacy: String, videoId: String, store: WKWebsiteDataStore) async -> String? {
        guard let data = try? await HomeFeed.signedPOST("playlist/create",
                                                        body: ["title": title, "privacyStatus": privacy, "videoIds": [videoId]], store: store),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return o["playlistId"] as? String
    }

    // MARK: Comentários

    /// O que é preciso para publicar: um parâmetro para comentar o vídeo e um por comentário para responder.
    struct CommentPosting: Sendable {
        var createParams: String?
        var replyParams: [String: String]   // commentId → createReplyParams
    }

    /// Pede a 1.ª página de comentários com a sessão (só aí vêm os parâmetros para publicar).
    @MainActor
    static func commentPosting(sortToken: String, store: WKWebsiteDataStore) async -> CommentPosting? {
        guard let data = try? await HomeFeed.signedPOST("next", body: ["continuation": sortToken], store: store) else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> CommentPosting? in
            guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
            var p = CommentPosting(createParams: J.first("createCommentParams", in: root) as? String, replyParams: [:])
            for case let r as [String: Any] in J.all("createCommentReplyEndpoint", in: root) {
                if let params = r["createReplyParams"] as? String, let id = commentId(inReplyParams: params) { p.replyParams[id] = params }
            }
            return p
        }.value
    }

    /// O id do comentário vem dentro do parâmetro de resposta (protobuf em base64, campo 4)
    nonisolated static func commentId(inReplyParams params: String) -> String? {
        guard let b64 = params.removingPercentEncoding,
              let data = Data(base64Encoded: b64.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")) else { return nil }
        let bytes = [UInt8](data)
        var i = 0
        func varint() -> Int? {
            var v = 0, shift = 0
            while i < bytes.count { let b = bytes[i]; i += 1; v |= Int(b & 0x7f) << shift; if b & 0x80 == 0 { return v }; shift += 7 }
            return nil
        }
        while i < bytes.count, let tag = varint() {
            switch tag & 7 {
            case 0: _ = varint()
            case 2:
                guard let len = varint(), i + len <= bytes.count else { return nil }
                if tag >> 3 == 4 { return String(bytes: bytes[i..<i + len], encoding: .utf8) }
                i += len
            case 1: i += 8
            case 5: i += 4
            default: return nil
            }
        }
        return nil
    }

    @MainActor
    static func postComment(_ text: String, params: String, store: WKWebsiteDataStore) async -> Bool {
        guard let data = try? await HomeFeed.signedPOST("comment/create_comment", body: [
            "createCommentParams": params.removingPercentEncoding ?? params, "commentText": text,
        ], store: store), let s = String(data: data, encoding: .utf8) else { return false }
        return s.contains("STATUS_SUCCEEDED")
    }

    @MainActor
    static func postReply(_ text: String, params: String, store: WKWebsiteDataStore) async -> Bool {
        guard let data = try? await HomeFeed.signedPOST("comment/create_comment_reply", body: [
            "createReplyParams": params.removingPercentEncoding ?? params, "commentText": text,
        ], store: store), let s = String(data: data, encoding: .utf8) else { return false }
        return s.contains("STATUS_SUCCEEDED")
    }

    // MARK: Histórico

    struct HistoryControls: Sendable {
        var paused: Bool          // o botão diz "Ativar" em vez de "Pausar"
        var label: String         // texto do botão no YouTube
        var toggleToken: String   // pausar/retomar
        var removeTokens: [String: String]   // videoId → token "Remover do histórico"
    }

    /// Lê a página do histórico com a sessão: o botão pausar/retomar e o token de remoção de cada vídeo.
    @MainActor
    static func historyControls(store: WKWebsiteDataStore) async -> HistoryControls? {
        let (cookie, loggedIn) = await HomeFeed.cookieHeader(from: store)
        guard loggedIn, let root = try? await HomeFeed.fetchRoot(path: "/feed/history", cookie: cookie) else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> HistoryControls? in
            var tokens: [String: String] = [:]
            for case let f as [String: Any] in J.all("feedbackEndpoint", in: root) {
                if let id = f["contentId"] as? String, let t = f["feedbackToken"] as? String,
                   ((f["uiActions"] as? [String: Any])?["hideEnclosingContainer"] as? Bool) == true { tokens[id] = t }
            }
            // botão pausar/retomar: o que tem ícone de pausa/play e confirma com um feedbackEndpoint
            for case let a as [String: Any] in J.all("browseFeedActionsRenderer", in: root) {
                for case let c as [String: Any] in a["contents"] as? [Any] ?? [] {
                    guard let b = c["buttonRenderer"] as? [String: Any],
                          let icon = (b["icon"] as? [String: Any])?["iconType"] as? String,
                          icon.contains("PAUSE") || icon.contains("PLAY"),
                          let t = (J.first("confirmEndpoint", in: b) as? [String: Any]).flatMap({ J.first("feedbackToken", in: $0) as? String })
                    else { continue }
                    return HistoryControls(paused: !icon.contains("PAUSE"), label: J.runs(b["text"]), toggleToken: t, removeTokens: tokens)
                }
            }
            return HistoryControls(paused: false, label: "", toggleToken: "", removeTokens: tokens)
        }.value
    }

    /// Envia um "feedback" do YouTube (remover do histórico, pausar/retomar o histórico)
    @MainActor
    static func sendFeedback(_ token: String, store: WKWebsiteDataStore) async -> Bool {
        guard let data = try? await HomeFeed.signedPOST("feedback", body: [
            "feedbackTokens": [token], "isFeedbackTokenUnencrypted": false, "shouldMerge": false,
        ], store: store), let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        let r = (o["feedbackResponses"] as? [[String: Any]])?.first
        return (r?["isProcessed"] as? Bool) == true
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
