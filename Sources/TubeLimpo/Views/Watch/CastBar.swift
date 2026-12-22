import SwiftUI

/// "A ver na TV" em qualquer página: capa, título e comandos em baixo, no lugar do mini-leitor.
struct CastBar: View {
    @EnvironmentObject var browser: Browser
    let tv: CastScreen
    let width: CGFloat
    private var video: Video? { browser.castVideo }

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
                if browser.castState.canSkipAd {
                    Button("Saltar anúncio") { browser.castSkipAd() }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
                if width > 700 { icon("gobackward.10", L("Recuar 10 segundos")) { browser.castSeek(by: -10) } }
                icon(browser.castState.paused ? "play.fill" : "pause.fill", browser.castState.paused ? L("Reproduzir") : L("Pausa"), size: 18) { browser.castTogglePlay() }
                if width > 700 { icon("goforward.10", L("Avançar 10 segundos")) { browser.castSeek(by: 10) } }
                if browser.castHasNext { icon("forward.end.fill", L("Seguinte")) { browser.castNext() } }
            }
            .disabled(video == nil)
            if width > 820 { CastVolume().frame(width: 120) }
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
        .overlay(alignment: .bottom) { CastProgress(slim: true).padding(.horizontal, 16).padding(.bottom, 3) }
        .frame(width: min(820, width - 48))
        // opaco, como a barra "Continuar": em vidro, o texto não se lia por cima das miniaturas
        .background(.thickMaterial, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("A ver em %@", tv.name))
    }

    private func icon(_ symbol: String, _ label: String, size: CGFloat = 14, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: 34, height: 34).contentShape(Circle())
        }
        .buttonStyle(CardPressStyle())
        .help(label).accessibilityLabel(label)
    }
}

/// O estado da TV numa linha
@MainActor
enum CastStatus {
    static func text(_ b: Browser) -> String {
        let name = b.castingTo?.name ?? "TV"
        if b.castSilent { return L("%@ não dá sinal", name) }
        switch b.castState.status {
        case .waiting: return L("À espera de %@…", name)
        case .ad: return L("Anúncio em %@", name)
        case .paused: return L("Em pausa em %@", name)
        case .buffering: return L("A carregar em %@…", name)
        case .stopped where b.castVideo == nil: return L("A comandar %@", name)
        case .stopped: return L("Parado em %@", name)
        case .playing: return L("A ver em %@", name)
        }
    }
}

@MainActor
private final class CastDrag: ObservableObject { @Published var value: Double? }

/// Barra de tempo da TV: clicar ou arrastar salta. O tempo avança sozinho entre os avisos da TV.
struct CastProgress: View {
    @EnvironmentObject var browser: Browser
    /// Fina e sem os tempos (na barra de baixo)
    var slim = false
    @StateObject private var drag = CastDrag()

    var body: some View {
        let total = browser.castState.duration
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let now = drag.value ?? browser.castTime
            HStack(spacing: 10) {
                if !slim { time(now) }
                GeometryReader { geo in
                    let w = max(1, geo.size.width)
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.18))
                        Capsule().fill(.primary).frame(width: total > 0 ? w * min(1, now / total) : 0)
                    }
                    .frame(height: slim ? 3 : 5)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { g in if total > 0 { drag.value = total * min(1, max(0, g.location.x / w)) } }
                        .onEnded { _ in if let v = drag.value { browser.castSeek(to: v) }; drag.value = nil })
                }
                .frame(height: slim ? 9 : 20)
                if !slim { time(total) }
            }
        }
        .opacity(total > 0 ? 1 : 0.4)
        .accessibilityElement()
        .accessibilityLabel("Tempo na TV")
        .accessibilityValue(L("%@ de %@", PlayerState.spoken(browser.castTime), PlayerState.spoken(total)))
        .accessibilityAdjustableAction { d in browser.castSeek(by: d == .increment ? 10 : -10) }
    }

    private func time(_ t: Double) -> some View {
        Text(PlayerState.clock(t)).font(.system(size: 12, weight: .medium).monospacedDigit()).opacity(0.85).fixedSize()
    }
}

/// Volume da TV (só quando ela já o disse)
struct CastVolume: View {
    @EnvironmentObject var browser: Browser

    var body: some View {
        if let v = browser.castState.volume {
            HStack(spacing: 6) {
                Button { browser.castToggleMute() } label: {
                    Image(systemName: v == 0 ? "speaker.slash.fill" : v < 50 ? "speaker.wave.1.fill" : "speaker.wave.3.fill")
                        .font(.system(size: 13, weight: .semibold)).frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(v == 0 ? L("Ativar som") : L("Silenciar"))
                .accessibilityLabel(v == 0 ? L("Ativar som") : L("Silenciar"))
                Slider(value: Binding(get: { Double(v) }, set: { browser.castSetVolume(Int($0.rounded())) }), in: 0...100)
                    .controlSize(.mini)
                    .help(L("Volume da TV: %lld %%", v))
                    .accessibilityLabel("Volume da TV")
            }
        }
    }
}
