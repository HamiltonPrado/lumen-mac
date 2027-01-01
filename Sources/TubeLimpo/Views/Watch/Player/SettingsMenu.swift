import SwiftUI

/// ⚙︎ do leitor: abre o painel de definições do vídeo.
struct SettingsMenu: View {
    @EnvironmentObject var browser: Browser
    @Environment(\.playerScale) private var k
    @ObservedObject var player: PlayerState

    var body: some View {
        Button { browser.showVideoSettings = true } label: {
            HStack(spacing: 4) {
                Image(systemName: "gearshape.fill").font(.system(size: 15 * k, weight: .semibold))
                if !player.live, player.rate != 1 {
                    Text("\(player.rate.formatted())×").font(.system(size: 11 * k, weight: .bold).monospacedDigit())
                }
                if !player.qualities.isEmpty {
                    Text(PlayerState.short(player.quality))
                        .font(.system(size: 9 * k, weight: .heavy))
                        .fixedSize()
                        .padding(.horizontal, 3 * k)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.8), lineWidth: 1))
                }
            }
            .frame(minWidth: 36 * k, minHeight: 32 * k)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .help("Definições do vídeo")
        .accessibilityLabel("Definições do vídeo")
        .popover(isPresented: $browser.showVideoSettings, arrowEdge: .top) {
            VideoSettingsPanel(player: player).environmentObject(browser)
        }
    }
}

/// Definições do vídeo: interruptores em cima, escolhas ao meio (abrem dentro do painel) e o que se faz com este momento em baixo.
struct VideoSettingsPanel: View {
    enum Page: String { case audio, captions, quality, speed, sleep, section, chat }

    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    @StateObject private var nav = PanelNav()
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Pref.autoplay, store: TestMode.defaults) private var autoplay = true
    @AppStorage(Pref.captionSize, store: TestMode.defaults) private var captionSize = CaptionStyle.Size.normal
    @AppStorage(Pref.captionBackground, store: TestMode.defaults) private var captionBackground = CaptionStyle.Background.youtube
    @AppStorage(Pref.chatTextSize, store: TestMode.defaults) private var chatSize = ChatTextSize.normal

    var body: some View {
        Group {
            if let page = nav.page { subpage(page) } else { main }
        }
        .padding(8)
        .frame(width: 280)
        // sempre escuro, como a barra: no tema claro o vidro ficava claro e as letras brancas não se liam
        .background(Color.black.opacity(0.6).ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    // MARK: Primeira página

    private var main: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                PanelTile(symbol: "headphones", title: L("Só áudio"), on: browser.audioOnly) { browser.toggleAudioOnly() }
                PanelTile(symbol: "forward.end.fill", title: L("Automático"), on: autoplay, help: L("Reprodução automática")) { autoplay.toggle() }
                if !player.live { PanelTile(symbol: "repeat", title: L("Repetir"), on: player.loop, help: L("Repetir vídeo")) { player.loop.toggle() } }
            }
            VStack(spacing: 0) {
                if !player.audioTracks.isEmpty { link(.audio, "waveform", audioName) }
                if !player.captionTracks.isEmpty { link(.captions, "captions.bubble", captionName) }
                if !player.qualities.isEmpty { link(.quality, "sparkles.tv", PlayerState.label(player.quality)) }
                if !player.live { link(.speed, "gauge.with.dots.needle.50percent", rateName(player.rate)) }
                link(.sleep, "moon.zzz", browser.sleepTimerLabel ?? L("Desligado"))
                if !player.live { link(.section, "repeat.1", player.loopRange ?? player.loopStart.map { PlayerState.clock($0) + " –" } ?? L("Desligado")) }
                // na janela, o tamanho das letras está no próprio painel do chat
                if browser.hasChat && browser.playerFullscreen { link(.chat, "textformat.size", L(chatSize.title)) }
            }
            Divider().padding(.horizontal, 8)
            if !player.live {
                HStack(spacing: 4) {
                    PanelTile(symbol: "camera", title: L("Copiar imagem"), help: L("Copiar imagem deste momento")) { close { browser.captureFrame(save: false) } }
                    PanelTile(symbol: "square.and.arrow.down", title: L("Guardar imagem"), help: L("Guardar imagem deste momento…")) { close { browser.captureFrame(save: true) } }
                    PanelTile(symbol: "link", title: L("Copiar link"), help: L("Copiar link neste momento")) { close { browser.copyLinkAtTime() } }
                }
            }
            PanelRow(symbol: "gearshape", title: L("Mais definições…")) { close { SettingsPage.playback.showNext(); openSettings() } }
        }
    }

    private func link(_ page: Page, _ symbol: String, _ value: String) -> some View {
        PanelRow(symbol: symbol, title: title(page), value: value, chevron: true) { go(page) }
    }

    // MARK: Escolhas

    private func subpage(_ page: Page) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { go(nil) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).frame(width: 20)
                    Text(title(page)).font(.system(size: 13, weight: .semibold))
                    Spacer()
                }
                .padding(.horizontal, 8)
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Voltar"))
            Divider().padding(.horizontal, 8)
            switch page {
            case .audio:
                options(player.audioTracks, id: \.id, name: \.name, on: { player.audioTrack == $0.id }) { browser.setAudioTrack($0.id) }
            case .captions: captions
            case .quality:
                options(player.qualities, id: \.self, name: PlayerState.label, on: { player.quality == $0 }) { browser.setQuality($0) }
            case .speed:
                options(Browser.rates, id: \.self, name: rateName, on: { player.rate == $0 }) { browser.setRate($0) }
            case .sleep: sleep
            case .section: section
            case .chat:
                options(ChatTextSize.allCases, id: \.self, name: { L($0.title) }, on: { chatSize == $0 }) { chatSize = $0 }
            }
        }
    }

    private var captions: some View {
        VStack(spacing: 8) {
            // "" = desligadas
            options([""] + player.captionTracks.map(\.code), id: \.self,
                    name: { code in code.isEmpty ? L("Desligadas") : player.captionTracks.first { $0.code == code }?.name ?? code },
                    on: { player.caption == $0 }) { browser.setCaptions($0) }
            Divider().padding(.horizontal, 8)
            VStack(spacing: 8) {
                choice(L("Tamanho"), $captionSize, CaptionStyle.Size.allCases) { L($0.title) }
                choice(L("Fundo"), $captionBackground, CaptionStyle.Background.allCases) { L($0.title) }
            }
            .padding(.horizontal, 8).padding(.bottom, 4)
        }
    }

    private func choice<T: Hashable>(_ title: String, _ value: Binding<T>, _ all: [T], name: @escaping (T) -> String) -> some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            Picker(title, selection: value) { ForEach(all, id: \.self) { Text(name($0)).tag($0) } }
                .labelsHidden().fixedSize()
        }
    }

    private var sleep: some View {
        let on = browser.sleepTimerEnd != nil || browser.sleepAtEndOfVideo
        return VStack(spacing: 0) {
            PanelRow(title: L("Desligado"), checked: !on) { if on { browser.cancelSleepTimer() }; go(nil) }
            ForEach([15, 30, 45, 60, 90], id: \.self) { m in
                PanelRow(title: L("%@ minutos", String(m)), checked: false) { browser.setSleepTimer(minutes: m); go(nil) }
            }
            PanelRow(title: L("No fim do vídeo"), checked: browser.sleepAtEndOfVideo) { browser.setSleepTimer(minutes: nil); go(nil) }
        }
    }

    /// Repetir um troço: fica aberto, porque se marca o início, se espera e se marca o fim
    private var section: some View {
        VStack(spacing: 0) {
            PanelRow(title: L("Marcar o início aqui"), value: player.loopStart.map(PlayerState.clock) ?? "", checked: player.loopStart != nil) { browser.markLoopStart() }
            PanelRow(title: L("Marcar o fim aqui"), value: player.loopEnd.map(PlayerState.clock) ?? "", checked: player.loopEnd != nil) { browser.markLoopEnd() }
                .disabled(player.loopStart == nil)
            PanelRow(title: L("Desligar"), checked: false) { browser.clearLoopSection(); go(nil) }
                .disabled(player.loopStart == nil)
        }
    }

    /// Lista com um visto na escolhida; escolher volta à primeira página. Comprida (legendas em muitas línguas), desliza
    private func options<T, ID: Hashable>(_ all: [T], id: KeyPath<T, ID>, name: @escaping (T) -> String,
                                          on: @escaping (T) -> Bool, pick: @escaping (T) -> Void) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(all, id: id) { x in PanelRow(title: name(x), checked: on(x)) { pick(x); go(nil) } }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(CGFloat(all.count), 9.5) * PanelRow.height)   // meia linha à vista: percebe-se que há mais
    }

    // MARK: Apoio

    private func title(_ page: Page) -> String {
        switch page {
        case .audio: L("Áudio")
        case .captions: L("Legendas")
        case .quality: L("Qualidade")
        case .speed: L("Velocidade")
        case .sleep: L("Temporizador")
        case .section: L("Repetir um troço")
        case .chat: L("Letras do chat")
        }
    }

    /// "Português (gerada automaticamente)" não cabia: na primeira página basta a língua
    private var captionName: String {
        guard let name = player.captionTracks.first(where: { $0.code == player.caption })?.name else { return L("Desligadas") }
        return name.components(separatedBy: " (").first ?? name
    }

    private var audioName: String {
        guard let t = player.audioTracks.first(where: { $0.id == player.audioTrack }) else { return "" }
        return t.isOriginal ? L("Original") : t.name.components(separatedBy: " (").first ?? t.name
    }

    private func rateName(_ r: Double) -> String { r == 1 ? "Normal" : "\(r.formatted())×" }

    private func go(_ page: Page?) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { nav.page = page }
    }

    /// Fecha primeiro: a janela de guardar e a das definições não podem abrir por trás do painel
    private func close(then action: @escaping () -> Void) {
        browser.showVideoSettings = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: action)
    }
}

private final class PanelNav: ObservableObject {
    @Published var page = TestMode.value("GEAR").flatMap(VideoSettingsPanel.Page.init)
}

/// Linha do painel: com ícone e valor na primeira página, com visto nas escolhas
private struct PanelRow: View {
    static let height: CGFloat = 32
    var symbol: String?
    let title: String
    var value = ""
    var chevron = false
    var checked: Bool?
    let action: () -> Void
    @StateObject private var hover = HoverState()
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Group {
                    if let symbol { Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.secondary) }
                    else { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).opacity(checked == true ? 1 : 0) }
                }
                .frame(width: 20)
                Text(title).layoutPriority(1)
                Spacer(minLength: 8)
                Text(value).foregroundStyle(.secondary).monospacedDigit()
                if chevron { Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary) }
            }
            .font(.system(size: 13))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: Self.height)
            .background(.primary.opacity(hover.on && enabled ? 0.08 : 0), in: .rect(cornerRadius: 8))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(checked == true ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }
}

/// Quadrado do painel. Com `on`, é um interruptor; sem ele, uma ação
private struct PanelTile: View {
    let symbol: String
    let title: String
    var on: Bool?
    var help: String?
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(height: 20)
                Text(title).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .foregroundStyle(on == true ? Color.black : Color.white)   // ligado: claro com letras escuras, como na Central de Controlo
            .padding(.horizontal, 1)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(Color.white.opacity(on == true ? (hover.on ? 1 : 0.9) : (hover.on ? 0.16 : (on == nil ? 0 : 0.08))), in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
        .help(help ?? title)
        .accessibilityLabel(help ?? title)
        .accessibilityAddTraits(on == nil ? [] : (on == true ? [.isToggle, .isSelected] : .isToggle))
    }
}
