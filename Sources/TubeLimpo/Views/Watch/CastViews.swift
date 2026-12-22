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
    @ObservedObject var player: PlayerState
    @StateObject private var pair = PairState()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Ver na TV").font(.system(size: 17, weight: .semibold))

            if let tv = browser.castingTo {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: "tv.fill").foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("A ver em \(tv.name)").font(.system(size: 13, weight: .semibold))
                            Text("Os controlos do Lumen comandam a TV").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Parar") { browser.stopCasting(); browser.showCastPanel = false }
                    }
                    CastVolume()
                }
                .padding(10)
                .background(Color.fieldFill, in: .rect(cornerRadius: 10))
            }

            // AirPlay: o Mac manda o vídeo (Apple TV e muitas Smart TVs)
            Button {
                browser.showCastPanel = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { browser.showAirPlayPicker() }
            } label: {
                row(symbol: "airplay.video", title: player.airplayActive ? L("AirPlay (ligado)") : L("AirPlay"),
                    detail: L("Apple TV e televisões com AirPlay · o Mac envia o vídeo"))
            }
            .buttonStyle(.plain)
            .disabled(!player.airplayAvailable && !player.airplayActive)

            Divider()

            HStack {
                Text("YouTube na TV").font(.system(size: 13, weight: .semibold))
                Spacer()
                if browser.scanningTV {
                    ProgressView().controlSize(.small)
                    Text("A procurar…").font(.system(size: 11)).foregroundStyle(.secondary)
                } else {
                    Button("Procurar de novo") { browser.scanTVs(force: true) }
                        .buttonStyle(.borderless).font(.system(size: 12))
                }
            }

            if browser.tvNetworkBlocked {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("O macOS não deixa o Lumen ver a rede local, e por isso não encontra TVs novas.")
                            .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        Button("Abrir as Definições do Sistema") {
                            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") { NSWorkspace.shared.open(u) }
                        }
                    }
                }
            } else if browser.castTargets.isEmpty, !browser.scanningTV {
                Text("Nenhuma TV encontrada. A TV tem de estar ligada (não em espera), com a app do YouTube aberta e na mesma rede Wi-Fi. Se mesmo assim não aparecer, associa com o código da TV (em baixo).")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(browser.castTargets) { tv in
                Button { browser.castTo(tv) } label: {
                    HStack {
                        row(symbol: browser.castingTo?.id == tv.id ? "tv.fill" : "tv", title: tv.name,
                            detail: detail(tv))
                        // ponto verde: ligada e com o YouTube aberto
                        if let on = tv.screenId.flatMap({ browser.castOnline[$0] }), browser.castConnecting != tv.id {
                            Circle().fill(on ? Color.green : Color.secondary.opacity(0.4)).frame(width: 8, height: 8).accessibilityHidden(true)
                        }
                        if browser.castConnecting == tv.id { ProgressView().controlSize(.small) }
                    }
                }
                .buttonStyle(.plain)
                .disabled(browser.castConnecting != nil)
                .contextMenu {
                    Button("Mudar o nome…") { browser.renameTV(tv) }
                    Button("Esquecer esta TV", role: .destructive) { browser.forgetTV(tv) }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Associar com código de TV").font(.system(size: 13, weight: .semibold))
                Text("Na TV: YouTube → Definições → Associar com código de TV. Basta uma vez: a TV fica guardada. Algumas TVs (por exemplo Hisense/VIDAA) só aparecem assim.")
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

    private func detail(_ tv: CastScreen) -> String {
        if browser.castConnecting == tv.id { return L("A ligar…") }
        guard let id = tv.screenId else { return L("Abre a app do YouTube na TV") }
        switch browser.castOnline[id] {
        case true?: return L("Pronta · YouTube aberto")
        case false?: return tv.appURL == nil ? L("Desligada ou com o YouTube fechado") : L("YouTube fechado · abre-se ao escolher")
        case nil: return tv.appURL == nil ? L("Guardada · clique direito para mudar o nome") : L("Na rede")
        }
    }

    private func row(symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 16)).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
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
                        if browser.castSilent {
                            Text("Confirma que a TV está ligada e com a app do YouTube aberta.")
                                .font(.system(size: 13)).opacity(0.8)
                        }
                        HStack(spacing: tight ? 12 : 18) {
                            button("backward.end.fill", L("Anterior")) { browser.playPrevious() }
                            button("gobackward.10", L("Recuar 10 segundos")) { browser.castSeek(by: -10) }
                            button(browser.castState.paused ? "play.fill" : "pause.fill", browser.castState.paused ? L("Reproduzir") : L("Pausa"), big: true) { browser.castTogglePlay() }
                            button("goforward.10", L("Avançar 10 segundos")) { browser.castSeek(by: 10) }
                            button("forward.end.fill", L("Seguinte")) { browser.playNext() }
                                .disabled(!browser.castHasNext)
                        }
                        CastProgress().frame(maxWidth: 520)
                        HStack(spacing: 16) {
                            CastVolume().tint(.white).frame(width: 150)
                            if browser.castState.canSkipAd { Button("Saltar anúncio") { browser.castSkipAd() }.buttonStyle(.glass) }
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

    private func button(_ symbol: String, _ label: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: big ? 26 : 18, weight: .semibold))
                .frame(width: big ? 60 : 44, height: big ? 60 : 44)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .help(label)
        .accessibilityLabel(label)
    }
}
