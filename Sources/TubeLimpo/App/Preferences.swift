import Foundation

/// Chaves das definições guardadas (UserDefaults / @AppStorage).
enum Pref {
    static let hideShorts = "hideShorts"
    static let sidebar = "sidebar"
    static let theater = "theater"                   // modo cinema: o vídeo na largura toda, o resto por baixo                   // barra lateral (Início, Biblioteca, canais); escondida por defeito
    static let hideComments = "hideComments"
    static let hideRelated = "hideRelated"
    static let lightPlayer = "lightPlayer"
    static let appearance = "appearance"
    static let autoplay = "autoplay"            // tocar o seguinte quando acaba
    static let preferredQuality = "preferredQuality" // "auto", "hd1080", "hd720", "large"…
    static let captionsDefault = "captionsDefault"   // "youtube" (como no YouTube) ou "off"
    static let captionSize = "captionSize"           // tamanho das legendas (CaptionStyle.Size)
    static let captionBackground = "captionBackground"   // fundo das legendas (CaptionStyle.Background)
    static let miniPlayer = "miniPlayer"             // continuar num mini-leitor ao sair do vídeo
    static let menuBarPlayer = "menuBarPlayer"       // controlo próprio na barra de menus (desligado: o macOS já tem "A tocar")
    static let spotlight = "spotlight"               // os vídeos desta pessoa na pesquisa do Spotlight
    static let checkUpdates = "checkUpdates"         // ver no GitHub se há versão nova (uma vez por dia)
    static let askProfile = "askProfile"             // "Quem está a ver?" ao abrir (com 2+ contas)
    static let shortsLoop = "shortsLoop"             // Shorts: repetir cada um em vez de passar ao seguinte
    static let cardSize = "cardSize"                 // tamanho dos cartões: small, medium, large (CardSize)
    static let listLayout = "listLayout"             // Subscrições e Histórico em lista em vez de grelha
    static let heroStyle = "heroStyle"               // destaque do Início: large, compact, off (HeroStyle)
    static let accent = "accent"                     // cor da app: "" = a do macOS, ou RRGGBB (AccentChoice)
    static let hoverVideo = "hoverVideo"             // o vídeo começa a dar, sem som, com o rato parado no cartão
    static let originalAudio = "originalAudio"       // o áudio original em vez da dobragem
    static let pauseOnLock = "pauseOnLock"           // pausa ao bloquear o Mac ou fechar a tampa
    static let pauseOnUnplug = "pauseOnUnplug"       // pausa quando os auscultadores se desligam
    static let pipOnMinimize = "pipOnMinimize"       // imagem em imagem ao minimizar a janela
    static let videoTint = "videoTint"               // cor da miniatura no fundo da página do vídeo
    static let hideWatched = "hideWatched"           // Subscrições e canais: esconder os vídeos já vistos
    static let subGroups = "subGroups"               // grupos de canais desta pessoa (só neste Mac)
    static let homeShelves = "homeShelves"           // filas do Início por ordem; "-" à frente = escondida
    static let chatTextSize = "chatTextSize"         // letras do chat (ChatTextSize)
    static let fullscreenChat = "fullscreenChat"     // chat ao lado do vídeo em ecrã inteiro (sem valor: como na janela)
    static let replayChat = "replayChat"             // chat gravado nas repetições dos diretos
    static let showLiveChat = "showLiveChat"         // chat na coluna da direita durante os diretos
    static let lyrics = "lyrics"                     // letra no modo música, em vez da lista
    static let lyricsAllowed = "lyricsAllowed"       // a pessoa aceitou enviar o nome da canção ao LRCLIB
    static let watchStats = "watchStats"           // contar o tempo visto (Estatísticas)
    static let notifyNewVideos = "notifyNewVideos"   // avisos de vídeos novos das subscrições
    static let sponsorBlock = "sponsorBlock"         // saltar partes marcadas (categorias: "skip.<categoria>")
}
