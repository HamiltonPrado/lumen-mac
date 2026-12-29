import SwiftUI

struct PlaybackSettings: View {
    @AppStorage(Pref.lightPlayer) private var lightPlayer = true
    @AppStorage(Pref.autoplay) private var autoplay = true
    @AppStorage(Pref.preferredQuality) private var quality = "auto"
    @AppStorage(Pref.captionsDefault) private var captions = "youtube"
    @AppStorage(Pref.captionSize, store: TestMode.defaults) private var captionSize = 0
    @AppStorage(Pref.captionBackground, store: TestMode.defaults) private var captionBackground = "youtube"
    @AppStorage(Pref.miniPlayer) private var miniPlayer = true
    @AppStorage(Pref.videoTint, store: TestMode.defaults) private var videoTint = true
    @AppStorage(Pref.hoverVideo, store: TestMode.defaults) private var hoverVideo = true

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $lightPlayer) {
                    Text("Leitor leve")
                    Text("Usa cerca de 3× menos memória: os vídeos abrem só com o leitor, sem o site completo.")
                }
                Toggle(isOn: $videoTint) {
                    Text("Cor do vídeo no fundo")
                    Text("A página do vídeo ganha um tom suave da miniatura.")
                }
                Toggle("Pré-visualizar vídeos ao parar o rato", isOn: $hoverVideo)
            } header: {
                SettingsHeader(title: "Leitor", symbol: "play.rectangle.fill", color: .green)
            }
            Section {
                Toggle("Reprodução automática", isOn: $autoplay)
                Toggle("Continuar num mini-leitor ao sair do vídeo", isOn: $miniPlayer)
                Picker("Qualidade preferida", selection: $quality) {
                    Text("Automática").tag("auto")
                    Text("2160p (4K)").tag("hd2160")
                    Text("1440p").tag("hd1440")
                    Text("1080p").tag("hd1080")
                    Text("720p").tag("hd720")
                    Text("480p").tag("large")
                }
                Picker("Legendas", selection: $captions) {
                    Text("Como no YouTube").tag("youtube")
                    Text("Desligadas por omissão").tag("off")
                }
                Picker("Tamanho das legendas", selection: $captionSize) {
                    ForEach(CaptionStyle.Size.allCases, id: \.rawValue) { Text(L($0.title)).tag($0.rawValue) }
                }
                Picker("Fundo das legendas", selection: $captionBackground) {
                    ForEach(CaptionStyle.Background.allCases, id: \.rawValue) { Text(L($0.title)).tag($0.rawValue) }
                }
            } header: {
                SettingsHeader(title: "Reprodução", symbol: "play.circle.fill", color: .orange)
            } footer: {
                Text("A qualidade escolhida é o máximo: se o vídeo não a tiver, usa a melhor abaixo. Em Baixo consumo os vídeos ficam no máximo em 720p (H.264), as imagens carregam mais leves e o destaque do Início não roda sozinho, para gastar menos bateria.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
