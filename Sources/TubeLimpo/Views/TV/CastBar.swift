import SwiftUI

/// "A ver na TV" em qualquer página: capa, título e comandos em baixo, no lugar do mini-leitor.
struct CastBar: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var link: TVLink
    let tv: CastScreen
    let width: CGFloat
    private var video: Video? { link.video }

    var body: some View {
        HStack(spacing: 14) {
            Button { browser.showCastVideo() } label: {
                HStack(spacing: 12) {
                    Group {
                        if let video { RemoteImage(urls: video.thumbnailURLs, maxPixel: 200) }
                        else { Image(systemName: "tv").font(.system(size: 20, weight: .light)).frame(maxWidth: .infinity, maxHeight: .infinity).background(.primary.opacity(0.08)) }
                    }
                    .frame(width: 85, height: 48)
                    .clipShape(.rect(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(video.map { $0.title.isEmpty ? L("Vídeo na TV") : $0.title } ?? L("Nada a tocar na TV"))
                            .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Label(CastStatus.text(browser), systemImage: "tv")
                            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(video == nil)
            .help("Abrir o vídeo no Mac, sem o parar na TV")

            HStack(spacing: 4) {
                if link.state.canSkipAd {
                    Button("Saltar anúncio") { browser.castSkipAd() }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
                if width > 700 { CastButton(symbol: "gobackward.10", label: L("Recuar 10 segundos")) { browser.castSeek(by: -10) } }
                CastButton.play(browser, size: 18)
                if width > 700 { CastButton(symbol: "goforward.10", label: L("Avançar 10 segundos")) { browser.castSeek(by: 10) } }
                if browser.castHasNext { CastButton(symbol: "forward.end.fill", label: L("Seguinte")) { browser.castNext() } }
            }
            .disabled(video == nil)
            if width > 820 { CastVolume(link: browser.tv).frame(width: 120) }
            Menu {
                Button("Parar na TV", systemImage: "stop.fill") { browser.stopCasting(continueHere: false) }
                Button("Desligar o comando e deixar a tocar", systemImage: "eject") { browser.leaveTV() }
            } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .frame(width: 26, height: 26)
            .background(.primary.opacity(0.08), in: Circle())
            .help("Parar ou desligar da TV")
            .accessibilityLabel("Parar ou desligar da TV")
        }
        .padding(.leading, 10).padding(.trailing, 14).padding(.top, 10).padding(.bottom, 14)
        .overlay(alignment: .bottom) { CastProgress(link: browser.tv, slim: true).padding(.horizontal, 16).padding(.bottom, 3) }
        .frame(width: min(820, width - 48))
        // opaco, como a barra "Continuar": em vidro, o texto não se lia por cima das miniaturas
        .background(.thickMaterial, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("A ver em %@", tv.name))
    }
}

/// O estado da TV numa linha
@MainActor
enum CastStatus {
    static func text(_ b: Browser) -> String {
        let name = b.castingTo?.name ?? "TV"
        if b.tv.silent { return L("%@ não dá sinal", name) }
        switch b.tv.state.status {
        case .waiting: return L("À espera de %@…", name)
        case .ad: return L("Anúncio em %@", name)
        case .paused: return L("Em pausa em %@", name)
        case .buffering: return L("A carregar em %@…", name)
        case .stopped where b.tv.video == nil: return L("A comandar %@", name)
        case .stopped: return L("Parado em %@", name)
        case .playing: return L("A ver em %@", name)
        }
    }
}
