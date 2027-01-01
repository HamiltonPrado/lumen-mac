import SwiftUI

/// Controlo na barra de menus (ao lado do relógio): só aparece com um vídeo aberto.
/// Dá para pausar, saltar e passar ao seguinte com a janela escondida ou noutro ecrã.
struct MenuBarPlayer: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    @ObservedObject var link: TVLink
    private var onTV: Bool { browser.isCastingYouTube }

    var body: some View {
        if let v = onTV ? link.video : browser.lightVideo {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    RemoteImage(urls: v.thumbnailURLs, maxPixel: 200)
                        .frame(width: 96, height: 54)
                        .clipShape(.rect(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(v.title.isEmpty ? "A carregar…" : v.title)
                            .font(.system(size: 13, weight: .semibold)).lineLimit(2)
                        Text(onTV ? CastStatus.text(browser) : v.channel).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }

                if onTV {
                    CastProgress(link: link)
                } else if !player.live, player.duration > 0 {
                    VStack(spacing: 4) {
                        ProgressView(value: min(player.time, player.duration), total: player.duration)
                            .progressViewStyle(.linear)
                        HStack {
                            Text(PlayerState.clock(player.time))
                            Spacer()
                            Text(PlayerState.clock(player.duration))
                        }
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                } else if player.live {
                    Label("Em direto", systemImage: "dot.radiowaves.left.and.right")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.red)
                }

                HStack(spacing: 4) {
                    control("backward.end.fill", "Anterior", enabled: onTV || browser.hasPrevious || player.time > 5) { browser.playPrevious() }
                    control("gobackward.10", "Recuar 10 segundos", enabled: onTV || !player.live || player.canRewindLive) { browser.seek(by: -10) }
                    control(paused ? "play.fill" : "pause.fill", paused ? "Reproduzir" : "Pausar", big: true) { browser.togglePlay() }
                    control("goforward.10", "Avançar 10 segundos", enabled: onTV || !player.live || !player.atLive && player.canRewindLive) { browser.seek(by: 10) }
                    control("forward.end.fill", "Seguinte", enabled: onTV || browser.nextVideo != nil) { browser.playNext() }
                }
                .frame(maxWidth: .infinity)

                Divider()
                HStack {
                    Button("Abrir o Lumen") { showWindow() }
                    Spacer()
                    if !onTV {
                        Toggle("Só áudio", isOn: Binding(get: { browser.audioOnly }, set: { _ in browser.toggleAudioOnly() }))
                            .toggleStyle(.switch).controlSize(.mini)
                    }
                }
                .font(.system(size: 12))
            }
            .padding(16)
            .frame(width: 300)
        } else if onTV {
            Text("Nada a tocar na TV").font(.system(size: 13)).foregroundStyle(.secondary).padding(16)
        }
    }

    private var paused: Bool { onTV ? link.state.paused : player.paused }

    private func control(_ symbol: String, _ label: String, enabled: Bool = true, big: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: big ? 22 : 15, weight: .semibold))
                .frame(width: big ? 48 : 40, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(label)
        .accessibilityLabel(label)
    }

    private func showWindow() {
        BackgroundLaunch.shared?.show()
    }
}

/// Ícone na barra: onda a mexer enquanto toca
struct MenuBarIcon: View {
    @ObservedObject var player: PlayerState
    var onTV = false
    var body: some View {
        Image(systemName: onTV ? "tv" : player.paused ? "play.rectangle" : "waveform")
    }
}
