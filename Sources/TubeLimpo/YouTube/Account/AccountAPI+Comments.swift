import Foundation
import WebKit

/// Publicar comentários e respostas com a sessão.
extension AccountAPI {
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
                guard let len = varint(), len >= 0, len <= bytes.count - i else { return nil }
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
}
