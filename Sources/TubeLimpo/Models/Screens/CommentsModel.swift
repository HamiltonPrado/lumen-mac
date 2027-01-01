import SwiftUI
import WebKit

@MainActor
final class CommentsModel: ObservableObject {
    enum Phase: Equatable { case idle, loading, loaded, disabled, failed }

    @Published var phase: Phase = .idle
    @Published var comments: [Comment] = []
    @Published var count = ""
    @Published var sortTitles: [String] = []
    @Published var sortIndex = 0
    @Published var loadingMore = false
    @Published var replies: [String: [Comment]] = [:]
    @Published var loadingReplies: Set<String> = []
    /// Descrição, capítulos, visualizações e data do vídeo atual
    @Published var info = WatchInfo()

    /// Parâmetros para publicar (pedidos só quando se começa a escrever)
    @Published var posting: AccountAPI.CommentPosting?
    @Published var preparingPosting = false

    private var videoId = ""
    private var panel: CommentsAPI.Panel?
    private var nextToken: String?
    private var generation = 0

    private var playlistId: String?

    func load(videoId: String, playlistId: String? = nil) {
        guard videoId != self.videoId || playlistId != self.playlistId || phase == .failed
            || info.unplayableReason != nil else { return }   // uma estreia pode já ter começado
        self.playlistId = playlistId
        self.videoId = videoId
        generation += 1
        let gen = generation
        phase = .loading; comments = []; count = ""; sortTitles = []; sortIndex = 0
        loadingMore = false
        replies = [:]; nextToken = nil; panel = nil; info = WatchInfo(); posting = nil
        Task {
            do {
                var (pOpt, i) = try await CommentsAPI.watchPage(videoId: videoId, playlistId: playlistId)
                if CommentsAPI.isIncomplete(pOpt, i) {   // o YouTube às vezes manda a página sem os dados: tenta outra vez
                    try await Task.sleep(for: .seconds(1))
                    guard gen == generation else { return }
                    (pOpt, i) = try await CommentsAPI.watchPage(videoId: videoId, playlistId: playlistId)
                    if CommentsAPI.isIncomplete(pOpt, i) { throw URLError(.cannotParseResponse) }
                }
                if gen == generation { withAnimation(.easeOut(duration: 0.2)) { info = i } }
                guard let p = pOpt else {
                    if gen == generation { phase = .disabled }
                    return
                }
                guard gen == generation else { return }
                panel = p
                count = p.count
                sortTitles = p.sorts.map(\.title)
                await fetchFirstPage(gen: gen)
            } catch {
                if gen == generation { phase = .failed }
            }
        }
    }

    // MARK: Publicar

    /// Ao começar a escrever: vai buscar os parâmetros para publicar (com a sessão)
    func preparePosting(store: WKWebsiteDataStore) {
        guard posting == nil, !preparingPosting, let t = currentSortToken else { return }
        preparingPosting = true
        let id = videoId
        Task {
            let p = await AccountAPI.commentPosting(sortToken: t, store: store)
            preparingPosting = false
            if id == videoId { posting = p ?? AccountAPI.CommentPosting(createParams: nil, replyParams: [:]) }
        }
    }

    /// Os parâmetros deste vídeo. Só ficam guardados se ainda for o mesmo: chegando depois de mudar de vídeo,
    /// o comentário seguinte ia para o vídeo anterior.
    private func postingParams(_ store: WKWebsiteDataStore) async -> AccountAPI.CommentPosting? {
        if let posting { return posting }
        guard let t = currentSortToken else { return nil }
        let id = videoId
        let p = await AccountAPI.commentPosting(sortToken: t, store: store)
        if id == videoId { posting = p }
        return p
    }

    /// Publica um comentário no vídeo; se correr bem, aparece logo no topo.
    func post(_ text: String, store: WKWebsiteDataStore) async -> Bool {
        let id = videoId
        guard let params = await postingParams(store)?.createParams else { return false }
        guard await AccountAPI.postComment(text, params: params, store: store) else { return false }
        guard id == videoId else { return true }
        withAnimation(.smooth(duration: 0.25)) { comments.insert(Self.mine(text), at: 0) }
        return true
    }

    func canReply(to c: Comment) -> Bool { posting == nil || posting?.replyParams[c.id] != nil }

    func reply(to c: Comment, _ text: String, store: WKWebsiteDataStore) async -> Bool {
        let id = videoId
        guard let params = await postingParams(store)?.replyParams[c.id] else { return false }
        guard await AccountAPI.postReply(text, params: params, store: store) else { return false }
        guard id == videoId else { return true }
        withAnimation(.smooth(duration: 0.25)) { replies[c.id, default: []].append(Self.mine(text)) }
        return true
    }

    private static func mine(_ text: String) -> Comment {
        Comment(id: UUID().uuidString, author: L("Tu"), avatar: nil, text: text, time: L("agora"), likes: "",
                replyCount: 0, replyToken: nil, verified: false, creator: false)
    }

    /// Token da primeira página na ordem escolhida (para pedir os comentários com sessão)
    var currentSortToken: String? {
        guard let panel, panel.sorts.indices.contains(sortIndex) else { return nil }
        return panel.sorts[sortIndex].token
    }

    func retry() { let id = videoId; videoId = ""; load(videoId: id, playlistId: playlistId) }

    func setSort(_ i: Int) {
        guard i != sortIndex, let panel, panel.sorts.indices.contains(i) else { return }
        sortIndex = i
        generation += 1
        let gen = generation
        phase = .loading; comments = []; replies = [:]; nextToken = nil; loadingMore = false
        Task { await fetchFirstPage(gen: gen) }
    }

    private func fetchFirstPage(gen: Int) async {
        guard let panel, panel.sorts.indices.contains(sortIndex) else { phase = .disabled; return }
        do {
            let (c, next) = try await CommentsAPI.page(token: panel.sorts[sortIndex].token, clientVersion: panel.clientVersion)
            guard gen == generation else { return }
            withAnimation(.easeOut(duration: 0.2)) { comments = c; phase = c.isEmpty ? .disabled : .loaded }
            nextToken = next
        } catch {
            if gen == generation { phase = .failed }
        }
    }

    /// Mais comentários quando se chega ao fim da lista.
    func loadMore() {
        guard !loadingMore, let token = nextToken, let panel else { return }
        loadingMore = true
        let gen = generation
        Task {
            defer { if gen == generation { loadingMore = false } }
            guard let (c, next) = try? await CommentsAPI.page(token: token, clientVersion: panel.clientVersion),
                  gen == generation else { return }
            let known = Set(comments.map(\.id))
            comments += c.filter { !known.contains($0.id) }
            nextToken = next
        }
    }

    var hasMore: Bool { nextToken != nil }

    func toggleReplies(_ c: Comment) {
        if replies[c.id] != nil { withAnimation(.smooth(duration: 0.2)) { _ = replies.removeValue(forKey: c.id) }; return }
        guard let token = c.replyToken, let panel, !loadingReplies.contains(c.id) else { return }
        loadingReplies.insert(c.id)
        Task {
            defer { loadingReplies.remove(c.id) }
            guard let (r, _) = try? await CommentsAPI.page(token: token, clientVersion: panel.clientVersion) else { return }
            withAnimation(.smooth(duration: 0.2)) { replies[c.id] = r }
        }
    }
}
