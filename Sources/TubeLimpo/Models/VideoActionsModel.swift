import SwiftUI
import WebKit

/// Gosto e subscrição do vídeo aberto (só aparece com sessão iniciada).
@MainActor
final class VideoActionsModel: ObservableObject {
    @Published private(set) var state: VideoAccountState?
    @Published private(set) var busy = false

    /// Vídeo cujo estado se pediu por último (respostas de vídeos anteriores são ignoradas)
    private var requested = ""

    func reset() { state = nil; requested = "" }

    func load(videoId: String, store: WKWebsiteDataStore) {
        guard state?.videoId != videoId || requested != videoId else { return }
        requested = videoId
        state = nil
        Task {
            let s = await AccountAPI.state(videoId: videoId, store: store)
            guard let s, requested == videoId, s.loggedIn else { return }
            withAnimation(.smooth(duration: 0.2)) { state = s }
        }
    }

    /// Muda já no ecrã e confirma com o YouTube; se falhar, volta atrás. Devolve false se falhou.
    func toggleLike(store: WKWebsiteDataStore) async -> Bool {
        guard var s = state, !busy else { return true }
        let old = s
        s.liked.toggle()
        busy = true
        withAnimation(.snappy) { state = s }
        let ok = await AccountAPI.setLike(s.liked, old, store: store)
        busy = false
        if !ok, state?.videoId == old.videoId { withAnimation(.snappy) { state = old } }
        return ok
    }

    func setSubscribed(_ on: Bool, store: WKWebsiteDataStore) async -> Bool {
        guard var s = state, !busy, s.channelId != nil else { return true }
        let old = s
        s.subscribed = on
        busy = true
        withAnimation(.snappy) { state = s }
        let ok = await AccountAPI.setSubscribed(on, old, store: store)
        busy = false
        if !ok, state?.videoId == old.videoId { withAnimation(.snappy) { state = old } }
        return ok
    }
}
