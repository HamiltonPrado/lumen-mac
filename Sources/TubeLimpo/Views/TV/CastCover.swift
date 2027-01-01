import SwiftUI

/// Por cima do leitor enquanto o vídeo está na TV: capa, nome da TV e comandos.
struct CastCover: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var link: TVLink
    let video: Video
    let tvName: String
    /// AirPlay: os controlos normais continuam a funcionar (é o Mac que toca), por isso aqui só se informa
    let airplay: Bool

    var body: some View {
        let thumb = video.thumbnailURLs
        GeometryReader { geo in
            let tight = geo.size.height < 340
            ZStack {
                Color.black
                RemoteImage(urls: thumb, maxPixel: 320)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped().blur(radius: 40).opacity(0.5)
                VStack(spacing: tight ? 10 : 16) {
                    if !tight || airplay {
                        Image(systemName: airplay ? "airplay.video" : "tv")
                            .font(.system(size: 40, weight: .light))
                    }
                    Text(airplay ? L("A tocar por AirPlay") : CastStatus.text(browser))
                        .font(.system(size: 17, weight: .semibold))
                    if !airplay {
                        if link.silent {
                            Text("Confirma que a TV está ligada e com a app do YouTube aberta.")
                                .font(.system(size: 13)).opacity(0.8)
                        }
                        HStack(spacing: tight ? 12 : 18) {
                            CastButton(symbol: "backward.end.fill", label: L("Anterior"), size: 18, side: 44, glass: true) { browser.playPrevious() }
                            CastButton(symbol: "gobackward.10", label: L("Recuar 10 segundos"), size: 18, side: 44, glass: true) { browser.castSeek(by: -10) }
                            CastButton.play(browser, size: 26, side: 60, glass: true)
                            CastButton(symbol: "goforward.10", label: L("Avançar 10 segundos"), size: 18, side: 44, glass: true) { browser.castSeek(by: 10) }
                            CastButton(symbol: "forward.end.fill", label: L("Seguinte"), size: 18, side: 44, glass: true) { browser.playNext() }
                                .disabled(!browser.castHasNext)
                        }
                        CastProgress(link: browser.tv).frame(maxWidth: 520)
                        HStack(spacing: 16) {
                            CastVolume(link: browser.tv).tint(.white).frame(width: 150)
                            if link.state.canSkipAd { Button("Saltar anúncio") { browser.castSkipAd() }.buttonStyle(.glass) }
                            Button("Parar e continuar no Mac") { browser.stopCasting() }.buttonStyle(.glass)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .environment(\.colorScheme, .dark)
                .foregroundStyle(.white)
            }
        }
    }
}
