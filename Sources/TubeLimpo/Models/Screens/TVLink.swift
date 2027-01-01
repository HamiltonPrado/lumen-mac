import Foundation

/// O que se sabe das TVs e da que se está a comandar. Fica fora do Browser porque muda várias vezes por segundo
/// (tempo, volume): dentro dele, cada aviso da TV redesenhava a janela toda. As vistas que mostram isto
/// observam-no à parte; `castingTo` (ligado ou não) continua no Browser, porque muda o ecrã inteiro.
@MainActor
final class TVLink: ObservableObject {
    @Published var targets: [CastScreen] = []
    @Published var scanning = false
    @Published var connecting: String?            // id da TV a que se está a ligar
    @Published var state = TVState()              // o que a TV diz que está a fazer
    @Published var video: Video? {                // o vídeo que está na TV (mesmo com outra página aberta no Mac)
        didSet { if oldValue?.id != video?.id { tracks = nil; state.caption = nil; state.audioTrack = ""; segments = []; segmentsFor = nil; skipped = [] } }
    }
    @Published var tracks: VideoTracks?           // legendas e áudio que esse vídeo tem (lidos ao abrir o comando)
    @Published var segments: [SponsorBlock.Segment] = []
    @Published var sleepLabel: String?            // o que falta do temporizador: muda de minuto a minuto
    @Published var pad = false                    // setas do comando à vista
    @Published var silent = false                 // ligado, mas a TV não dá sinal
    @Published var online: [String: Bool] = [:]   // screenId → ligada?
    @Published var networkBlocked = false

    var queue: [Video] = []                       // a lista que a TV tem
    var session: LoungeSession?
    var key: UUID?                                // sessão atual: os avisos de uma anterior ignoram-se
    var expected: (id: String, until: Date)?      // vídeo mandado e ainda não confirmado
    var remoteOpen = false                        // painel do comando aberto: as teclas são dele
    var endedId: String?
    var played: [Video] = []                      // o que já passou na TV sem vídeo aberto no Mac (para o Anterior)
    /// Reproduzir/pausa acabado de pedir: um aviso atrasado da TV não troca o botão (o clique seguinte repetia o comando)
    var held: (status: TVState.Status, until: Date, denied: TVState.Status?)?
    var following = false                         // o Mac acompanha a TV: abrir sem voltar a mandar
    var volumeHeldUntil = Date.distantPast
    var volumeTask: Task<Void, Never>?
    var volumeBeforeMute: Int?
    var tokens: [String: String] = [:]            // screenId → loungeToken
    var lastScan: Date?
    var segmentsFor: String?                      // vídeo de que já se pediram as partes a saltar
    var skipped: Set<String> = []                 // saltadas uma vez: quem volta atrás quer ver
    var watchTask: Task<Void, Never>?             // segue o tempo da TV (Browser+CastWatch)
    var activity: TVActivity?
    let keys = TVMediaKeys()
    var timeTask: Task<Void, Never>?              // conta o tempo visto na TV
}
