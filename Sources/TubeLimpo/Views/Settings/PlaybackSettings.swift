import SwiftUI

struct PlaybackSettings: View {
    @AppStorage(Pref.lightPlayer, store: TestMode.defaults) private var lightPlayer = true
    @AppStorage(Pref.autoplay, store: TestMode.defaults) private var autoplay = true
    @AppStorage(Pref.preferredQuality, store: TestMode.defaults) private var quality = "auto"
    @AppStorage(Pref.miniPlayer, store: TestMode.defaults) private var miniPlayer = true
    @AppStorage(Pref.hoverVideo, store: TestMode.defaults) private var hoverVideo = true
    @AppStorage(Pref.originalAudio, store: TestMode.defaults) private var originalAudio = true
    @AppStorage(Pref.pauseOnLock, store: TestMode.defaults) private var pauseOnLock = true
    @AppStorage(Pref.pauseOnUnplug, store: TestMode.defaults) private var pauseOnUnplug = true
    @AppStorage(Pref.pipOnMinimize, store: TestMode.defaults) private var pipOnMinimize = true

    var body: some View {
        Section {
            Picker(selection: $quality) {
                Text("Automática").tag("auto")
                Text("2160p (4K)").tag("hd2160")
                Text("1440p").tag("hd1440")
                Text("1080p").tag("hd1080")
                Text("720p").tag("hd720")
                Text("480p").tag("large")
            } label: {
                Text("Qualidade preferida")
                Text("Em Baixo consumo, 720p no máximo.")
            }
            .help("A qualidade escolhida é o máximo: se o vídeo não a tiver, usa a melhor abaixo. Em Baixo consumo os vídeos ficam no máximo em 720p (H.264), as imagens carregam mais leves e o destaque do Início não roda sozinho, para gastar menos bateria.")
        }
        Section {
            Toggle("Reprodução automática", isOn: $autoplay)
            Toggle("Continuar num mini-leitor ao sair do vídeo", isOn: $miniPlayer)
            Toggle("Áudio original em vez da dobragem", isOn: $originalAudio)
            Toggle("Imagem em imagem ao minimizar a janela", isOn: $pipOnMinimize)
            Toggle("Pausar ao bloquear o Mac", isOn: $pauseOnLock)
                .help("A música e o «Só áudio» continuam a tocar.")
            Toggle("Pausar ao desligar os auscultadores", isOn: $pauseOnUnplug)
            Toggle("Pré-visualizar vídeos ao parar o rato", isOn: $hoverVideo)
        }
        Section {
            Toggle(isOn: $lightPlayer) {
                Text("Leitor leve")
                Text("Usa cerca de 3× menos memória.")
            }
            .help("Usa cerca de 3× menos memória: os vídeos abrem só com o leitor, sem o site completo.")
        }
    }
}
