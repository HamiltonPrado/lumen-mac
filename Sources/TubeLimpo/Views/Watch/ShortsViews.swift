import SwiftUI

/// Tamanho do leitor vertical dos Shorts: ocupa a altura da janela, em 9:16
enum ShortsLayout {
    static let sidePanelWidth: CGFloat = 300
    static func playerSize(in size: CGSize) -> CGSize {
        let h = max(360, size.height - 32)
        let maxW = max(240, size.width - 64 - 24 - sidePanelWidth)
        let w = min(h * 9 / 16, maxW)
        return CGSize(width: w, height: w * 16 / 9)
    }
}

/// Por cima do leitor vertical: clicar pausa/retoma, barra de tempo fina em baixo e som no canto.
struct ShortsOverlay: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState

    var body: some View {
        ZStack {
            // toda a área: pausa e retoma (como na app do YouTube)
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { browser.togglePlay() }
                .accessibilityLabel(player.paused ? L("Reproduzir") : L("Pausa"))
                .accessibilityAddTraits(.isButton)

            if player.paused && player.duration > 0 {
                Image(systemName: "play.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(.black.opacity(0.45), in: Circle())
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
            if player.waiting && !player.paused {
                ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
            }

            VStack {
                HStack {
                    Spacer()
                    Button { browser.toggleMute() } label: {
                        Image(systemName: player.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(.black.opacity(0.45), in: Circle())
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(CardPressStyle())
                    .help(player.muted ? L("Ligar o som (M)") : L("Sem som (M)"))
                }
                .padding(12)
                Spacer()
                ShortsProgress(player: player)
            }
        }
        .animation(.smooth(duration: 0.2), value: player.paused)
    }
}

/// Barra de tempo fina; clicar ou arrastar muda o ponto do Short
private struct ShortsProgress: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState

    var body: some View {
        GeometryReader { g in
            let f = player.duration > 0 ? min(1, max(0, player.time / player.duration)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.3))
                Capsule().fill(.white).frame(width: g.size.width * f)
            }
            .frame(height: 3)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                guard player.duration > 0 else { return }
                browser.seek(to: player.duration * min(1, max(0, v.location.x / g.size.width)))
            })
        }
        .frame(height: 18)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .accessibilityElement()
        .accessibilityLabel(L("Posição"))
        .accessibilityValue("\(PlayerState.clock(player.time)) / \(PlayerState.clock(player.duration))")
    }
}

/// Ao lado do leitor: título, canal, gosto, link e os botões para mudar de Short
struct ShortsSidePanel: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var shorts: ShortsModel
    let video: Video
    let height: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Shorts", systemImage: "play.rectangle.on.rectangle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button { browser.exitShorts() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .help(L("Sair dos Shorts (Esc)"))
                .accessibilityLabel(L("Sair dos Shorts"))
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 10) {
                Text(video.title.isEmpty ? " " : video.title)
                    .font(.system(size: 19, weight: .bold))
                    .lineLimit(4)
                    .redacted(reason: video.title.isEmpty ? .placeholder : [])
                if !video.channel.isEmpty {
                    Button {
                        if let p = video.channelPath { browser.openChannel(p, name: video.channel) }
                    } label: {
                        HStack(spacing: 10) {
                            if let a = video.avatar {
                                RemoteImage(urls: [a], maxPixel: 64).frame(width: 30, height: 30).clipShape(.circle)
                            }
                            Text(video.channel).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(video.channelPath == nil)
                }
                if !video.meta.isEmpty {
                    Text(video.meta).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }

            HStack(spacing: 10) {
                AccountButtons.Like(model: browser.actions, videoId: video.id)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                Button { browser.copyLink() } label: { Image(systemName: "link") }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .help(L("Copiar link"))
                AccountButtons.Subscribe(model: browser.actions, videoId: video.id)
            }
            .controlSize(.large)

            Spacer(minLength: 0)

            // mudar de Short (também com ↑ ↓)
            VStack(spacing: 10) {
                navButton("chevron.up", L("Short anterior (↑)"), enabled: shorts.hasPrevious) { browser.previousShort() }
                navButton("chevron.down", L("Short seguinte (↓)"), enabled: shorts.hasNext) { browser.nextShort() }
            }
        }
        .frame(width: ShortsLayout.sidePanelWidth, height: height, alignment: .leading)
        .padding(.top, 16)
    }

    private func navButton(_ symbol: String, _ help: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .disabled(!enabled)
        .help(help)
        .accessibilityLabel(help)
    }
}
