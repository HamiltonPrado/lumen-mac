import SwiftUI

/// Painel "Ver na TV": AirPlay, TVs com YouTube na rede e "Associar com código de TV".
@MainActor
final class PairState: ObservableObject {
    @Published var code = ""
    @Published var busy = false
    @Published var error: String?
}

struct CastPanel: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var link: TVLink
    @ObservedObject var player: PlayerState
    @StateObject private var pair = PairState()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(browser.lightVideo == nil ? L("Ligar à TV") : L("Ver na TV")).font(.system(size: 17, weight: .semibold))

            if let tv = browser.castingTo {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: "tv.fill").foregroundStyle(Color.accentColor)
                        Text("A ver em \(tv.name)").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button("Parar") { browser.stopCasting(); browser.showCastPanel = false }
                    }
                    CastVolume(link: browser.tv)
                }
                .padding(10)
                .background(Color.fieldFill, in: .rect(cornerRadius: 10))
            }

            // AirPlay: o Mac manda o vídeo (Apple TV e muitas Smart TVs); sem vídeo aberto não há o que mandar
            if browser.lightVideo != nil {
                Button {
                    browser.showCastPanel = false; browser.showTVRemote = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { browser.showAirPlayPicker() }
                } label: {
                    row(symbol: "airplay.video", title: player.airplayActive ? L("AirPlay (ligado)") : L("AirPlay"))
                }
                .buttonStyle(.plain)
                .disabled(!player.airplayAvailable && !player.airplayActive)

                Divider()
            }

            HStack {
                Text("YouTube na TV").font(.system(size: 13, weight: .semibold))
                Spacer()
                if link.scanning {
                    ProgressView().controlSize(.small)
                    Text("A procurar…").font(.system(size: 11)).foregroundStyle(.secondary)
                } else {
                    Button("Procurar de novo") { browser.scanTVs(force: true) }
                        .buttonStyle(.borderless).font(.system(size: 12))
                }
            }

            if link.networkBlocked {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("O macOS não deixa o Lumen ver a rede local.")
                            .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        Button("Abrir as Definições do Sistema") {
                            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") { NSWorkspace.shared.open(u) }
                        }
                    }
                }
            } else if link.targets.isEmpty, !link.scanning {
                Text("Nenhuma TV encontrada. Liga-a na mesma rede Wi-Fi ou usa o código.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(link.targets) { tv in
                Button { browser.castTo(tv, remoteOnly: browser.lightVideo == nil) } label: {
                    HStack {
                        row(symbol: browser.castingTo?.id == tv.id ? "tv.fill" : "tv", title: tv.name,
                            detail: detail(tv))
                        // ponto verde: ligada e com o YouTube aberto
                        if let on = tv.screenId.flatMap({ link.online[$0] }), link.connecting != tv.id {
                            Circle().fill(on ? Color.green : Color.secondary.opacity(0.4)).frame(width: 8, height: 8).accessibilityHidden(true)
                        }
                        if link.connecting == tv.id { ProgressView().controlSize(.small) }
                    }
                }
                .buttonStyle(.plain)
                .disabled(link.connecting != nil)
                .contextMenu {
                    Button("Mudar o nome…") { browser.renameTV(tv) }
                    Button("Esquecer esta TV", role: .destructive) { browser.forgetTV(tv) }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Associar com código de TV").font(.system(size: 13, weight: .semibold))
                Text("Na TV: YouTube → Definições")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    TextField("123 456 789 012", text: $pair.code)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13).monospacedDigit())
                        .onSubmit { submitCode() }
                    Button("Associar") { submitCode() }
                        .disabled(pair.code.filter(\.isNumber).count < 12 || pair.busy)
                    if pair.busy { ProgressView().controlSize(.small) }
                }
                if let e = pair.error { Text(e).font(.system(size: 11)).foregroundStyle(.red) }
            }
        }
        .padding(16)
        .frame(width: 340)
        .onAppear { browser.scanTVs() }
    }

    /// Só o que ajuda a escolher; nada quando basta carregar na TV
    private func detail(_ tv: CastScreen) -> String {
        if link.connecting == tv.id { return L("A ligar…") }
        if tv.screenId.flatMap({ link.online[$0] }) == true { return L("Pronta") }
        if tv.canOpenYouTube { return "" }   // abre-se ao escolher
        return tv.screenId == nil || link.online[tv.screenId!] == false ? L("Abre o YouTube na TV") : ""
    }

    private func row(symbol: String, title: String, detail: String = "") -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 16)).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                if !detail.isEmpty { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func submitCode() {
        guard pair.code.filter(\.isNumber).count >= 12, !pair.busy else { return }
        pair.busy = true; pair.error = nil
        Task {
            let ok = await browser.pairTV(code: pair.code)
            pair.busy = false
            if ok { pair.code = ""; browser.showToast(L("TV associada")) }
            else { pair.error = L("Código errado ou expirado. Confirma os 12 números na TV.") }
        }
    }
}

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
