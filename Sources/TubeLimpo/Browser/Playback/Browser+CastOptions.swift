import Foundation

/// O que se muda no vídeo que está na TV: legendas, áudio, velocidade e as setas do comando.
/// A qualidade não tem comando (nem o do próprio YouTube a muda): com as setas chega-se ao menu da TV.
extension Browser {
    enum TVKey: String { case up = "UP", down = "DOWN", left = "LEFT", right = "RIGHT", ok = "ENTER", back = "BACK" }

    func loadTVTracks() async {
        guard tv.tracks == nil, let id = tv.video?.id, Self.isVideoId(id) else { return }
        let t = await VideoTracks.load(id)
        if let t, tv.video?.id == id { tv.tracks = t }
    }

    /// nil desliga
    func castCaption(_ c: VideoTracks.Caption?) {
        guard let s = tv.session, let id = tv.video?.id else { return }
        tv.state.caption = c.map { ($0.code, $0.kind) }
        var args = ["videoId": id, "languageCode": c?.code ?? ""]
        if let c { args.merge(["trackName": c.trackName, "languageName": c.name, "kind": c.kind, "sourceLanguageCode": ""]) { $1 } }
        Task { await s.send("setSubtitlesTrack", args) }
    }

    /// Tecla C: liga as primeiras ou desliga
    func castToggleCaptions() {
        if tv.state.caption != nil { castCaption(nil); return }
        Task {
            await loadTVTracks()
            if let c = tv.tracks?.captions.first { castCaption(c) }
        }
    }

    func castAudio(_ id: String) {
        guard let s = tv.session, let video = tv.video?.id else { return }
        tv.state.audioTrack = id
        Task { await s.send("setAudioTrack", ["videoId": video, "audioTrackId": id]) }
    }

    func castRate(_ r: Double) {
        guard let s = tv.session else { return }
        tv.state.set()   // conta o tempo até aqui com a velocidade antiga
        tv.state.rate = r
        Task { await s.send("setPlaybackSpeed", ["playbackSpeed": String(r)]) }
    }

    func castKey(_ k: TVKey) {
        guard let s = tv.session else { return }
        Task { await s.send("dpadCommand", ["key": k.rawValue]) }
    }
}
