import SwiftUI

/// Botão da TV na barra: liga a uma TV mesmo sem vídeo aberto e mostra o que lá está a passar, com os comandos.
struct TVButton: View {
    @EnvironmentObject var browser: Browser

    var body: some View {
        Button { browser.showTVRemote.toggle() } label: {
            Label("TV", systemImage: browser.isCastingYouTube ? "tv.fill" : "tv")
                .imageScale(.small)   // ao tamanho do «Explorar», ao lado
        }
        .help(browser.castingTo.map { L("A comandar %@", $0.name) } ?? L("Ligar à TV"))
        .accessibilityLabel(browser.isCastingYouTube ? L("Comandar a TV") : L("Ligar à TV"))
        .popover(isPresented: $browser.showTVRemote, arrowEdge: .bottom) {
            Group {
                if let tv = browser.castingTo { TVRemote(tv: tv) }
                else { CastPanel(player: browser.player) }
            }
            .environmentObject(browser)
        }
    }
}

/// O comando: o vídeo que está na TV (mesmo escolhido lá), tempo, botões e volume.
struct TVRemote: View {
    @EnvironmentObject var browser: Browser
    let tv: CastScreen
    private var video: Video? { browser.castVideo }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(CastStatus.text(browser), systemImage: "tv")
                    .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Menu {
                    Button("Parar na TV", systemImage: "stop.fill") { browser.stopCasting(continueHere: false) }
                    Button("Desligar o comando e deixar a tocar", systemImage: "eject") { browser.leaveTV() }
                } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .frame(width: 24, height: 24)
                .background(.primary.opacity(0.08), in: Circle())
                .help("Parar ou desligar da TV")
                .accessibilityLabel("Parar ou desligar da TV")
            }
            if let video {
                Button { browser.showTVRemote = false; browser.showCastVideo() } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        RemoteImage(urls: video.thumbnailURLs, maxPixel: 640)
                            .frame(width: 308, height: 173)
                            .clipShape(.rect(cornerRadius: 10))
                        Text(video.title.isEmpty ? L("Vídeo na TV") : video.title)
                            .font(.system(size: 15, weight: .semibold)).lineLimit(2)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        if !video.channel.isEmpty {
                            Text(video.channel).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Abrir o vídeo no Mac, sem o parar na TV")

                CastProgress()
                HStack(spacing: 8) {
                    icon("backward.end.fill", L("Anterior")) { browser.castPrevious() }
                    icon("gobackward.10", L("Recuar 10 segundos")) { browser.castSeek(by: -10) }
                    icon(browser.castState.paused ? "play.fill" : "pause.fill",
                         browser.castState.paused ? L("Reproduzir") : L("Pausa"), size: 26) { browser.castTogglePlay() }
                    icon("goforward.10", L("Avançar 10 segundos")) { browser.castSeek(by: 10) }
                    icon("forward.end.fill", L("Seguinte")) { browser.castNext() }
                        .disabled(!browser.castHasNext)
                }
                .frame(maxWidth: .infinity)
                if browser.castState.canSkipAd {
                    Button("Saltar anúncio") { browser.castSkipAd() }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).frame(maxWidth: .infinity)
                }
            } else {
                ContentUnavailableView {
                    Label("Nada a tocar na TV", systemImage: "tv")
                } description: {
                    Text("Escolhe um vídeo aqui ou na TV")
                }
                .frame(height: 173)
            }
            CastVolume()
        }
        .padding(16)
        .frame(width: 340)
    }

    private func icon(_ symbol: String, _ label: String, size: CGFloat = 16, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(CardPressStyle())
        .help(label).accessibilityLabel(label)
    }
}
