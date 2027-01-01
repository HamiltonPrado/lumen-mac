import Foundation

/// Um aviso da TV: [número, [nome, dados]]
struct LoungeMessage {
    let id: Int
    let name: String
    let args: [Any]
    var info: [String: Any] { args.first as? [String: Any] ?? [:] }
}

/// Separa os avisos à medida que os bytes chegam. O YouTube manda "tamanho\n[[…]]" numa resposta que
/// nunca acaba; contam-se os parênteses (fora de textos) em vez de confiar no tamanho, que pode vir cortado.
struct LoungeStream {
    private var buffer: [UInt8] = []
    /// Um aviso normal tem poucos KB: acima disto a resposta está estragada e a ligação refaz-se
    static let maxMessage = 2_000_000
    private(set) var tooLong = false
    private var depth = 0, inString = false, escaped = false

    mutating func feed(_ b: UInt8) -> [LoungeMessage] {
        guard !tooLong else { return [] }
        if depth == 0 {
            guard b == UInt8(ascii: "[") else { return [] }   // o tamanho e as mudanças de linha
            buffer = [b]; depth = 1; inString = false; escaped = false
            return []
        }
        buffer.append(b)
        if buffer.count > Self.maxMessage { tooLong = true; buffer = []; return [] }
        if escaped { escaped = false; return [] }
        if inString {
            if b == UInt8(ascii: "\\") { escaped = true } else if b == UInt8(ascii: "\"") { inString = false }
            return []
        }
        switch b {
        case UInt8(ascii: "\""): inString = true
        case UInt8(ascii: "["), UInt8(ascii: "{"): depth += 1
        case UInt8(ascii: "]"), UInt8(ascii: "}"): depth -= 1
        default: break
        }
        guard depth == 0 else { return [] }
        defer { buffer = [] }
        let list = try? JSONSerialization.jsonObject(with: Data(buffer)) as? [[Any]]
        return (list ?? []).compactMap { m in
            guard m.count > 1, let id = m[0] as? Int, let body = m[1] as? [Any], let name = body.first as? String else { return nil }
            return LoungeMessage(id: id, name: name, args: Array(body.dropFirst()))
        }
    }

    static func parse(_ text: String) -> [LoungeMessage] {
        var s = LoungeStream()
        return text.utf8.flatMap { s.feed($0) }
    }
}

/// O que a TV diz que está a fazer.
struct TVState {
    enum Status { case waiting, playing, paused, buffering, ad, stopped }
    var status = Status.waiting
    var videoId: String?
    var position = 0.0
    var duration = 0.0
    var volume: Int?            // 0…100; nil = a TV ainda não disse
    var canSkipAd = false
    var hasNext = false         // a lista da própria TV tem seguinte / anterior
    var hasPrevious = false
    var rate = 1.0
    /// Legendas ligadas na TV: a língua e "asr" se forem automáticas (nil = desligadas)
    var caption: (code: String, kind: String)?
    var audioTrack = ""
    var closed = false          // a app do YouTube fechou-se na TV
    private(set) var updated = Date()

    var paused: Bool { status == .paused || status == .stopped }

    /// Posição agora: a TV só avisa quando algo muda; pelo meio conta-se o tempo
    func time(at now: Date = Date()) -> Double {
        let t = status == .playing ? position + now.timeIntervalSince(updated) * rate : position
        return duration > 0 ? min(max(0, t), duration) : max(0, t)
    }

    /// Resposta imediata a um botão do Mac; a TV confirma a seguir
    mutating func set(_ s: Status? = nil, position p: Double? = nil, now: Date = Date()) {
        position = p ?? time(at: now); updated = now
        if let s { status = s }
    }

    mutating func apply(_ m: LoungeMessage, now: Date = Date()) {
        let d = m.info
        // os números vêm como texto
        func number(_ k: String) -> Double? { ((d[k] as? String).flatMap(Double.init) ?? d[k] as? Double).flatMap { abs($0) < 1e9 ? $0 : nil } }   // (um número absurdo fechava a app ao passar a Int)
        func flag(_ k: String) -> Bool { d[k] as? Bool ?? (d[k] as? String == "true") }
        switch m.name {
        case "nowPlaying":
            videoId = (d["videoId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            guard videoId != nil else { status = .stopped; position = 0; duration = 0; updated = now; return }
            fallthrough
        case "onStateChange":
            position = number("currentTime") ?? time(at: now); updated = now
            if let v = number("duration"), v > 0 { duration = v }
            canSkipAd = false
            switch number("state").map({ Int($0) }) {
            case 1: status = .playing
            case 2: status = .paused
            case 0, 3: status = duration > 0 && position >= duration - 2 ? .stopped : .buffering
            case 1081: status = .ad
            case -1: status = .stopped
            default: break
            }
        case "adPlaying":
            if status != .ad { set(.ad, now: now) }
            canSkipAd = flag("isSkipEnabled") || flag("isSkippable")
        case "onVolumeChanged":
            if let v = number("volume") { volume = flag("muted") ? 0 : Int(min(100, max(0, v))) }
        case "onHasPreviousNextChanged":
            hasNext = flag("hasNext"); hasPrevious = flag("hasPrevious")
        case "onPlaybackSpeedChanged":
            if let r = number("playbackSpeed"), (0.1...4).contains(r) { rate = r }
        case "onSubtitlesTrackChanged":
            if let id = d["videoId"] as? String, let videoId, id != videoId { return }   // ainda do vídeo anterior
            caption = (d["languageCode"] as? String).flatMap { $0.isEmpty ? nil : ($0, d["kind"] as? String ?? "") }
        case "loungeScreenDisconnected":
            closed = true
        default: break
        }
    }
}
