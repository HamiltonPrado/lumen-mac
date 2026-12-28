import AppKit
import SwiftUI

// MARK: - Barra de controlos

struct ControlBar: View {
    @AppStorage(Pref.theater, store: TestMode.defaults) private var theaterOn = false
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    @ObservedObject var ui: OverlayUI

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            VStack(spacing: 8) {
                if player.live {
                    LiveRow(player: player)
                } else {
                    Scrubber(player: player, ui: ui) { browser.seek(to: $0) }
                }

                HStack(spacing: 4) {
                    IconButton(symbol: "backward.end.fill", label: player.time > 5 || !browser.hasPrevious ? L("Recomeçar") : L("Vídeo anterior"),
                               shortcut: "⇧P") { browser.playPrevious() }
                    if !player.live {
                        IconButton(symbol: "gobackward.10", label: "Recuar 10 segundos", shortcut: "J") { browser.seek(by: -10) }
                    }
                    IconButton(symbol: player.paused ? "play.fill" : "pause.fill", size: 18,
                               label: player.paused ? "Reproduzir" : "Pausa", shortcut: "espaço", prominent: true) { browser.togglePlay() }
                        .padding(.horizontal, 2)
                        .contentTransition(.symbolEffect(.replace))
                    if !player.live {
                        IconButton(symbol: "goforward.10", label: "Avançar 10 segundos", shortcut: "L") { browser.seek(by: 10) }
                    }
                    if let next = browser.nextVideo {
                        IconButton(symbol: "forward.end.fill", label: "Seguinte: \(next.title)", shortcut: "⇧N") { browser.playNext() }
                    }
                    if !player.live {

                        ViewThatFits(in: .horizontal) {   // sem espaço: só o tempo atual
                            Text("\(PlayerState.clock(player.time)) / \(PlayerState.clock(player.duration))").fixedSize()
                            Text(PlayerState.clock(player.time)).fixedSize()
                        }
                            .layoutPriority(1)
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.leading, 8)
                            .accessibilityLabel("\(PlayerState.spoken(player.time)) de \(PlayerState.spoken(player.duration))")
                        if player.loopStart != nil {   // troço a repetir: carregar desliga
                            Button { browser.clearLoopSection() } label: {
                                ViewThatFits(in: .horizontal) {   // sem espaço: só o símbolo
                                    Label(player.loopRange ?? player.loopStart.map { PlayerState.clock($0) + " –" } ?? "", systemImage: "repeat.1").fixedSize()
                                    Image(systemName: "repeat.1").fixedSize()
                                }
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.55), in: Capsule())
                            }
                            .buttonStyle(PressScale())
                            .padding(.leading, 6)
                            .help("Desligar a repetição do troço")
                            .accessibilityLabel(L("A repetir %@", player.loopRange ?? ""))
                        } else if let ch = player.chapter(at: player.time), !ch.title.isEmpty {
                            Text("· \(ch.title)")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(1)
                                .help("Capítulo atual")
                        }
                    }

                    Spacer(minLength: 8)

                    VolumeControl(player: player)

                    if !player.captionTracks.isEmpty || !player.caption.isEmpty {
                        IconButton(symbol: player.caption.isEmpty ? "captions.bubble" : "captions.bubble.fill",
                                   label: player.caption.isEmpty ? L("Ativar legendas") : L("Desativar legendas"), shortcut: "C") {
                            browser.setCaptions(player.caption.isEmpty ? (player.captionTracks.first?.code ?? "") : "")
                        }
                    }

                    SettingsMenu(player: player, ui: ui)

                    IconButton(symbol: browser.isCastingYouTube || player.airplayActive ? "tv.fill" : "tv",
                               label: "Ver na TV", shortcut: nil) { browser.showCastPanel = true }
                        .popover(isPresented: $browser.showCastPanel, arrowEdge: .top) {
                            CastPanel(player: player).environmentObject(browser)
                        }
                    if browser.musicAvailable {
                        IconButton(symbol: "music.note", label: "Modo música", shortcut: "V") { browser.setMusicMode(true) }
                    }
                    if !browser.playerFullscreen && !browser.shortsMode {
                        IconButton(symbol: theaterOn ? "rectangle.inset.filled" : "rectangle",
                                   label: theaterOn ? "Sair do modo cinema" : "Modo cinema", shortcut: "T") {
                            withAnimation(.smooth(duration: 0.3)) { theaterOn.toggle() }
                        }
                    }
                    IconButton(symbol: "pip.enter", label: "Imagem em imagem", shortcut: nil) { browser.pictureInPicture() }
                    IconButton(symbol: browser.playerFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                               label: browser.playerFullscreen ? L("Sair do ecrã inteiro") : L("Ecrã inteiro"), shortcut: "F") {
                        browser.toggleFullscreen()
                    }
                }
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
            .environment(\.colorScheme, .dark)
        }
        .frame(maxWidth: 960)
        .onHover { ui.keepOpen = $0; if !$0 { ui.hideSoon() } }
    }
}

/// Direto: etiqueta vermelha e botão para voltar ao momento atual da emissão.
struct LiveRow: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState

    var body: some View {
        HStack(spacing: 12) {
            Text("EM DIRETO")
                .font(.system(size: 11, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.red, in: Capsule())
            Button("Ir para o direto", systemImage: "forward.end.fill") { browser.goLive() }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .help("Saltar para o momento atual da emissão")
            Spacer()
        }
        .frame(height: 24)
    }
}

struct IconButton: View {
    let symbol: String
    var size: CGFloat = 15
    let label: String
    let shortcut: String?
    /// Botão principal (reproduzir/pausa): num círculo claro, maior que os outros
    var prominent = false
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: prominent ? 40 : 34, height: prominent ? 40 : 32)
                .background {
                    if prominent {
                        Circle().fill(.white.opacity(hover.on ? 0.26 : 0.18))
                    } else {
                        Capsule().fill(.white.opacity(hover.on ? 0.14 : 0))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .help(shortcut.map { "\(L(label)) (\(L($0)))" } ?? L(label))   // os nomes chegam em português: traduzidos aqui
        .accessibilityLabel(L(label))
    }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Volume (sempre visível)

struct VolumeControl: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState

    private var level: Double { player.muted ? 0 : player.volume }
    private var symbol: String {
        if level == 0 { return "speaker.slash.fill" }
        return level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    var body: some View {
        HStack(spacing: 2) {
            IconButton(symbol: symbol, label: player.muted ? L("Ativar som") : L("Silenciar"), shortcut: "M") { browser.toggleMute() }
            Slider(value: Binding(get: { level }, set: { browser.setVolume($0) }), in: 0...1)
                .controlSize(.mini)
                .tint(.white)
                .frame(width: 80)
                .help(L("Volume: %lld %% (↑/↓)", Int(level * 100)))
                .accessibilityLabel("Volume")
                .accessibilityValue("\(Int(level * 100)) por cento")
        }
    }
}
