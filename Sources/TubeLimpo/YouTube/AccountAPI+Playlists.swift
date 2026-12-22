import Foundation
import WebKit

/// Playlists da conta: ler, guardar/tirar um vídeo, mudar a ordem e criar.
extension AccountAPI {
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

    /// Tira vários vídeos de uma vez
    @MainActor
    static func removeFromPlaylist(_ playlistId: String, videoIds: [String], store: WKWebsiteDataStore) async -> Bool {
        let actions = videoIds.map { ["action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID", "removedVideoId": $0] }
        guard let data = try? await HomeFeed.signedPOST("browse/edit_playlist",
                                                        body: ["playlistId": playlistId, "actions": actions], store: store),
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
}
