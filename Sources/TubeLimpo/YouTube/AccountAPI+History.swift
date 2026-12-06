import Foundation
import WebKit

/// Histórico do YouTube (remover vídeos, pausar/retomar) e "feedback" (Sem interesse, Não recomendar canal).
extension AccountAPI {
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
}
