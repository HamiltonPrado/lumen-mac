import SwiftUI

/// Estado do leitor leve, relatado pelo iframe (≈4×/s).
@MainActor
final class PlayerState: ObservableObject {
    @Published var time = 0.0
    @Published var duration = 0.0
    @Published var buffered = 0.0
    @Published var paused = true
    @Published var ended = false
    /// Já há imagem a andar (até lá mostra-se a miniatura)
    @Published var started = false
    /// À espera que comece: mostra a rodinha em vez do botão de reproduzir
    @Published var starting = false
    private var startTask: Task<Void, Never>?

    /// Se passados 6 s ainda estiver em pausa, volta o botão de reproduzir (o arranque automático foi recusado)
    func waitForStart() {
        starting = true
        startTask?.cancel()
        startTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { self?.starting = false }
        }
    }
    @Published var volume = 1.0
    @Published var muted = false
    @Published var rate = 1.0
    /// Com o botão do rato em baixo o vídeo vai a 2×; ao largar volta a esta velocidade
    @Published private(set) var rateBeforeBoost: Double?
    var boosting: Bool { rateBeforeBoost != nil }
    /// Num direto não há para onde acelerar, e a 2× ou mais já não se ganha nada
    var canBoost: Bool { !boosting && !paused && !ended && !live && duration > 0 && rate < 2 }
    func startBoost() { rateBeforeBoost = rate; rate = 2 }
    func stopBoost() -> Double? {
        guard let r = rateBeforeBoost else { return nil }
        rateBeforeBoost = nil; rate = r
        return r
    }
    @Published var waiting = false
    @Published var qualities: [String] = []
    @Published var quality = ""
    /// Emissão em direto (sem duração fixa)
    @Published var live = false
    /// Direto: segundos que se pode recuar (0 = o canal não deixa) e atraso em relação à emissão
    @Published var liveWindow = 0.0
    @Published var liveBehind = 0.0
    @Published private var atLiveHead = true
    private var rewound = false   // foi a pessoa que recuou
    /// Uma emissão em direto anda sempre atrasada (às vezes 20 ou 30 s, quando carrega): só conta como atraso
    /// se for grande, ou se foi pedido
    var atLive: Bool { atLiveHead || liveBehind < (rewound ? 12 : 45) }
    var canRewindLive: Bool { live && liveWindow >= 30 }
    /// Até quando ignorar o atraso que vem da página (acabou de se saltar)
    var liveHeldUntil = Date.distantPast
    private var liveFromVideo = false   // duração infinita no <video>
    private var liveFromAPI = false     // o leitor do YouTube diz que é direto
    /// Legendas disponíveis (código, nome) e a ativa ("" = desligadas)
    /// Faixas de áudio (dobragens e original) e a que toca; vazio quando o vídeo só tem uma
    struct AudioTrack: Equatable, Identifiable {
        let id: String, name: String
        var isOriginal: Bool { id.hasSuffix(".4") }
    }
    @Published var audioTracks: [AudioTrack] = []
    @Published var audioTrack = ""
    @Published var captionTracks: [(code: String, name: String)] = []
    @Published var caption = ""
    /// Capítulos do vídeo atual (vêm da página do vídeo)
    @Published var chapters: [WatchInfo.Chapter] = []

    func chapter(at t: Double) -> WatchInfo.Chapter? { chapters.last { $0.start <= t } }
    /// AirPlay: há destinos na rede / o vídeo está a tocar noutro aparelho
    @Published var airplayAvailable = false
    @Published var airplayActive = false
    /// Miniaturas para mostrar ao passar pela barra de tempo
    @Published var storyboard: Storyboard?
    /// Partes marcadas no SponsorBlock (patrocínios, etc.)
    @Published var segments: [SponsorBlock.Segment] = []

    /// Repetir este vídeo (só nesta sessão)
    @Published var loop = false
    /// Repetir só um troço (A-B): início e fim, em segundos
    @Published var loopStart: Double?
    @Published var loopEnd: Double?
    var loopRange: String? {
        guard let a = loopStart, let b = loopEnd else { return nil }
        return "\(PlayerState.clock(a)) – \(PlayerState.clock(b))"
    }
    /// Enquanto se arrasta a barra de tempo, ignora o tempo relatado (evita saltos)
    var scrubbing = false
    /// Até quando ignorar o volume que vem da página (a pessoa acabou de mexer; o leitor ainda não aplicou)
    var volumeHeldUntil = Date.distantPast

    /// Nenhum vídeo dura tanto (uns 11 dias). Um tempo absurdo, vindo de um link ou da rede, fechava a app ao passar a Int
    nonisolated static let maxTime = 1e6

    func reset() {
        time = 0; duration = 0; buffered = 0; paused = true; ended = false; waiting = false
        qualities = []; quality = ""; live = false; liveFromVideo = false; liveFromAPI = false
        liveWindow = 0; liveBehind = 0; atLiveHead = true; rewound = false
        captionTracks = []; caption = ""; audioTracks = []; audioTrack = ""; segments = []; storyboard = nil
        loopStart = nil; loopEnd = nil; rateBeforeBoost = nil
    }

    func apply(_ d: [String: Any]) {
        let before = time
        if !scrubbing, let t = d["t"] as? Double, abs(t) < 1e9 { time = t }
        if let v = d["d"] as? Double, abs(v) < 1e9 { duration = v }
        if let v = d["buf"] as? Double, abs(v) < 1e9 { buffered = v }
        if let v = d["paused"] as? Bool { paused = v }
        if let v = d["ended"] as? Bool { ended = v }
        if Date() >= volumeHeldUntil {
            if let v = d["vol"] as? Double, abs(v - volume) > 0.005 { volume = v }
            if let v = d["muted"] as? Bool, v != muted { muted = v }
        }
        if let v = d["rate"] as? Double, !boosting { rate = v }
        if let v = d["waiting"] as? Bool { waiting = v }
        // o tempo andou um pouco (um salto não conta: a imagem desse ponto ainda não chegou)
        if !started, !paused, !waiting, time > before, time - before < 2 { started = true; starting = false; TestMode.log("COMEÇOU t=\(time)") }
        if let v = d["live"] as? Bool { liveFromVideo = v; live = liveFromVideo || liveFromAPI }
        if let v = d["dvr"] as? String { applyLive(v) }
        if let v = d["air"] as? Bool, v != airplayActive { airplayActive = v }
        if let v = d["airAvail"] as? Bool, v != airplayAvailable { airplayAvailable = v }
    }

    /// "43186,12.4,0": janela, atraso, está no momento atual
    func applyLive(_ s: String) {
        let p = s.split(separator: ",").compactMap { Double($0) }.filter { abs($0) < 1e9 }
        guard p.count == 3 else { return }
        if liveWindow != p[0] { liveWindow = max(0, p[0]) }
        guard !scrubbing, Date() >= liveHeldUntil else { return }
        if liveBehind != p[1] { liveBehind = max(0, p[1]) }
        if atLiveHead != (p[2] == 1) { atLiveHead = p[2] == 1 }
    }

    /// Resposta imediata a um salto num direto
    func holdLive(behind: Double) {
        liveBehind = behind; atLiveHead = behind < 1; rewound = behind >= 1
        liveHeldUntil = Date().addingTimeInterval(1.5)
    }

    func applyCaptions(_ json: String) {
        guard let data = json.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        var seen = Set<String>()
        captionTracks = (o["tracks"] as? [[String: Any]] ?? []).compactMap { t in
            guard let c = t["code"] as? String, !c.isEmpty, seen.insert(c).inserted else { return nil }
            return (c, (t["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? c)
        }
        caption = o["current"] as? String ?? ""
    }

    func applyAudio(_ json: String) {
        guard let data = json.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        var seen = Set<String>()
        let all = (o["tracks"] as? [[String: Any]] ?? []).prefix(100).compactMap { t -> AudioTrack? in
            guard let id = t["id"] as? String, !id.isEmpty, id.count < 40, seen.insert(id).inserted else { return nil }
            return AudioTrack(id: id, name: (t["name"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(80)) } ?? id)
        }
        // o original primeiro: é o que se procura numa lista de vinte línguas
        audioTracks = all.count > 1 ? all.filter(\.isOriginal) + all.filter { !$0.isOriginal } : []
        audioTrack = o["current"] as? String ?? ""
        TestMode.log("AUDIO faixas=\(audioTracks.count) atual=\(audioTrack)")
    }

    func applyQuality(_ json: String) {
        guard let data = json.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        qualities = (o["levels"] as? [String] ?? []).filter { $0 != "auto" }
        quality = o["current"] as? String ?? ""
        liveFromAPI = o["live"] as? Bool == true
        live = liveFromVideo || liveFromAPI
    }

    static func label(_ q: String) -> String {
        switch q {
        case "highres": L("4K+")
        case "hd2160": L("2160p (4K)")
        case "hd1440": "1440p"
        case "hd1080": "1080p"
        case "hd720": "720p"
        case "large": "480p"
        case "medium": "360p"
        case "small": "240p"
        case "tiny": "144p"
        default: q
        }
    }

    static func short(_ q: String) -> String {
        switch q {
        case "highres", "hd2160": L("4K")
        case "hd1440", "hd1080", "hd720": "HD"
        default: "SD"
        }
    }

    /// Tempo para o VoiceOver: "3 minutos e 56 segundos"
    static func spoken(_ s: Double) -> String {
        guard s.isFinite, s > 0 else { return L("0 segundos") }
        let f = DateComponentsFormatter()
        f.allowedUnits = s >= 3600 ? [.hour, .minute, .second] : [.minute, .second]
        f.unitsStyle = .full
        var cal = Calendar.current; cal.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "pt-PT"); f.calendar = cal
        return f.string(from: s) ?? clock(s)
    }

    /// "12:34" ou "1:02:03" → segundos (a duração escrita nos cartões)
    nonisolated static func seconds(clock: String) -> Double? {
        let p = clock.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard (2...3).contains(p.count), !p.contains(nil) else { return nil }
        let s = p.compactMap { $0 }.reduce(0.0) { $0 * 60 + Double($1) }
        return s < maxTime ? s : nil
    }

    static func clock(_ s: Double) -> String {
        guard s >= 0, s < 1e9 else { return "0:00" }
        let t = Int(s)
        let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
