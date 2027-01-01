import Foundation

/// Legendas, faixas de áudio e capítulos de um vídeo, lidos da página dele: a TV não diz quais tem.
struct VideoTracks: Sendable {
    struct Caption: Identifiable, Hashable, Sendable {
        let id: String, code: String, kind: String, name: String, trackName: String
    }
    var captions: [Caption] = []
    var audio: [PlayerState.AudioTrack] = []
    var chapters: [WatchInfo.Chapter] = []

    static func load(_ videoId: String) async -> VideoTracks? {
        guard let html = try? await CommentsAPI.watchHTML(videoId: videoId) else { return nil }
        return await Task.detached(priority: .userInitiated) {
            var t = parse(html)
            t?.chapters = CommentsAPI.parseWatchPage(html, videoId: videoId).info.chapters
            return t
        }.value
    }

    static func parse(_ html: String) -> VideoTracks? {
        guard let o = J.object(after: "ytInitialPlayerResponse = ", in: html) else { return nil }
        var t = VideoTracks(), seen = Set<String>()
        for c in (J.first("captionTracks", in: o["captions"] ?? [:]) as? [[String: Any]] ?? []).prefix(200) {
            guard let code = c["languageCode"] as? String, code.wholeMatch(of: #/[A-Za-z0-9-]{1,40}/#) != nil else { continue }
            let id = (c["vssId"] as? String ?? code).prefix(80)
            guard seen.insert(String(id)).inserted else { continue }
            let name = J.runs(c["name"])
            t.captions.append(Caption(id: String(id), code: code, kind: c["kind"] as? String == "asr" ? "asr" : "",
                                      name: name.isEmpty ? code : String(name.prefix(80)), trackName: String((c["trackName"] as? String ?? "").prefix(80))))
        }
        // cada formato repete a sua faixa
        var ids = Set<String>(), all: [PlayerState.AudioTrack] = []
        for f in (o["streamingData"] as? [String: Any])?["adaptiveFormats"] as? [[String: Any]] ?? [] {
            guard let a = f["audioTrack"] as? [String: Any], let id = a["id"] as? String,
                  id.wholeMatch(of: #/[A-Za-z0-9.-]{1,40}/#) != nil, ids.insert(id).inserted else { continue }
            all.append(.init(id: id, name: String((a["displayName"] as? String ?? id).prefix(80))))
        }
        if all.count > 1 { t.audio = all.filter(\.isOriginal) + all.filter { !$0.isOriginal } }
        return t
    }
}
