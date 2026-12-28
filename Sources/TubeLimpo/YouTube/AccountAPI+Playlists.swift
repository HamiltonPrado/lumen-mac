import Foundation
import WebKit

/// Playlists da conta: ler, guardar/tirar um vídeo, mudar a ordem e criar.
extension AccountAPI {
    struct PlaylistOption: Identifiable, Sendable, Equatable {
        let id: String          // playlistId
        let title: String
        let privacy: String     // PRIVATE, UNLISTED, PUBLIC
        /// Dos vídeos perguntados, os que lá estão
        var has: Set<String>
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
                                  has: (p["containsSelectedVideos"] as? String) == "ALL" ? [videoId] : [])
        }
    }

    /// O mesmo para vários vídeos. O YouTube recusa o pedido com mais do que um: pergunta-se por cada, seis de cada vez.
    /// nil se faltar a resposta de algum (sem ela podia-se juntar um vídeo repetido).
    @MainActor
    static func playlists(for videoIds: [String], store: WKWebsiteDataStore) async -> [PlaylistOption]? {
        var all: [PlaylistOption] = []
        for part in videoIds.chunked(6) {
            let answers = await withTaskGroup(of: [PlaylistOption]?.self) { group in
                for id in part {
                    group.addTask {
                        if let o = await playlists(for: id, store: store) { return o }
                        return await playlists(for: id, store: store)   // uma falha de rede não deita fora as outras
                    }
                }
                var out: [[PlaylistOption]?] = []
                for await a in group { out.append(a) }
                return out
            }
            for a in answers {
                guard let a else { return nil }
                all = merge(all, a)
            }
        }
        return all
    }

    static func merge(_ all: [PlaylistOption], _ more: [PlaylistOption]) -> [PlaylistOption] {
        var out = all
        for o in more {
            if let i = out.firstIndex(where: { $0.id == o.id }) { out[i].has.formUnion(o.has) } else { out.append(o) }
        }
        return out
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

    /// Junta vários vídeos de uma vez, pela ordem dada
    @MainActor
    static func addToPlaylist(_ playlistId: String, videoIds: [String], store: WKWebsiteDataStore) async -> Bool {
        let actions = videoIds.map { ["action": "ACTION_ADD_VIDEO", "addedVideoId": $0] }
        guard let data = try? await HomeFeed.signedPOST("browse/edit_playlist",
                                                        body: ["playlistId": playlistId, "actions": actions], store: store),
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

    /// Cria uma playlist já com os vídeos. Devolve o id novo.
    @MainActor
    static func createPlaylist(title: String, privacy: String, videoIds: [String], store: WKWebsiteDataStore) async -> String? {
        guard let data = try? await HomeFeed.signedPOST("playlist/create",
                                                        body: ["title": title, "privacyStatus": privacy, "videoIds": videoIds], store: store),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return o["playlistId"] as? String
    }
}
