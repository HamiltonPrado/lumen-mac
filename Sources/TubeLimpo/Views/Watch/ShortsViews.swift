import SwiftUI

/// Tamanhos do ecrã dos Shorts: leitor 9:16 à altura da janela, setas ao lado e o painel com o que sobrar
enum ShortsLayout {
    static let railWidth: CGFloat = 48
    static let gap: CGFloat = 20
    private static let minPanel: CGFloat = 260
    private static let margins: CGFloat = 64 + 24   // dos lados e entre o leitor e as setas

    static func playerSize(in size: CGSize) -> CGSize {
        let h = max(360, size.height - 32)
        let maxW = max(240, size.width - margins - railWidth - gap - minPanel)
        let w = min(h * 9 / 16, maxW)
        return CGSize(width: w, height: w * 16 / 9)
    }

    static func panelWidth(in size: CGSize) -> CGFloat {
        let left = size.width - margins - railWidth - gap - playerSize(in: size).width
        return min(420, max(minPanel, left))
    }
}

/// Deslizar em cima do Short: um gesto do trackpad (ou uma volta da roda) muda um Short, nunca vários.
struct ShortsScroll {
    private var sum: CGFloat = 0
    private var fired = false
    private var last = -Double.infinity

    enum Phase { case began, changed, ended, momentum, wheel }

    /// +1 = seguinte, −1 = anterior, 0 = nada
    mutating func step(_ dy: CGFloat, _ phase: Phase, at now: Double) -> Int {
        switch phase {
        case .momentum: return 0                       // a inércia não conta
        case .began: sum = 0; fired = false
        case .ended: sum = 0; fired = false; return 0
        case .changed: break
        case .wheel:                                   // rato: sem fases, só um intervalo entre mudanças
            guard dy != 0, now - last > 0.45 else { return 0 }
            last = now
            return dy < 0 ? 1 : -1
        }
        sum += dy
        guard !fired, abs(sum) > 40, now - last > 0.25 else { return 0 }
        fired = true; last = now
        return sum < 0 ? 1 : -1
    }
}

/// Por cima do leitor vertical: clicar pausa/retoma, barra de tempo em baixo, som e repetição no canto.
struct ShortsOverlay: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    @ObservedObject var shorts: ShortsModel
    @AppStorage(Pref.shortsLoop, store: TestMode.defaults) private var loops = false
    @StateObject private var hover = HoverState()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// O vídeo ainda não tem imagem: mostra a capa em vez de um retângulo preto
    private var waitingForPicture: Bool { player.time < 0.05 }

    var body: some View {
        ZStack {
            Color.clear   // a capa preenche sem mudar o tamanho do leitor
                .overlay {
                    if waitingForPicture, let v = browser.lightVideo {
                        RemoteImage(urls: v.thumbnailURLs, maxPixel: 900)
                            .background(.black)
                            .id(v.id)
                            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: shorts.forward ? .bottom : .top), removal: .opacity))
                    }
                }
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            // toda a área: pausa e retoma (como na app do YouTube)
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { browser.togglePlay() }
                .accessibilityLabel(player.paused ? L("Reproduzir") : L("Pausa"))
                .accessibilityAddTraits(.isButton)

            if player.paused && player.duration > 0 {
                Image(systemName: "play.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(.black.opacity(0.5), in: Circle())
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            } else if player.waiting || player.duration == 0 {
                ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
                    .environment(\.colorScheme, .dark)
            }

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Spacer()
                    // com o rato fora só fica o que está fora do normal (sem som, a repetir)
                    if hover.on || loops {
                        corner(loops ? "repeat.1" : "repeat", on: loops, loops ? L("Passar ao Short seguinte no fim") : L("Repetir cada Short")) {
                            loops.toggle()
                            browser.showToast(loops ? L("Cada Short repete") : L("No fim passa ao seguinte"))
                        }
                    }
                    if hover.on || player.muted {
                        corner(player.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", on: false,
                               player.muted ? L("Ligar o som (M)") : L("Sem som (M)")) { browser.toggleMute() }
                    }
                }
                .padding(12)
                Spacer()
                ShortsProgress(player: player, visible: hover.on || player.paused)
            }
        }
        .onHover { hover.on = $0 }
        .animation(.smooth(duration: 0.2), value: player.paused)
        .animation(.smooth(duration: 0.2), value: hover.on)
        .animation(.smooth(duration: 0.35), value: browser.lightVideo?.id)
        .animation(.smooth(duration: 0.25), value: waitingForPicture)
    }

    private func corner(_ symbol: String, on: Bool, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(on ? .black : .white)
                .frame(width: 34, height: 34)
                .background(on ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.5)), in: Circle())
                .contentTransition(.symbolEffect(.replace))
                .contentShape(Circle())
        }
        .buttonStyle(CardPressStyle())
        .help(help)
        .accessibilityLabel(help)
        .transition(.opacity)
    }
}

/// Barra de tempo: fina em repouso, mais grossa e com o tempo ao passar o rato; arrasta-se em direto
private struct ShortsProgress: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    let visible: Bool
    @StateObject private var hover = HoverState()
    @StateObject private var drag = DragState()

    var body: some View {
        let active = hover.on || drag.value != nil
        let shown = drag.value ?? player.time
        VStack(alignment: .leading, spacing: 4) {
            if active || visible, player.duration > 0 {
                Text("\(PlayerState.clock(shown)) / \(PlayerState.clock(player.duration))")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.black.opacity(0.5), in: Capsule())
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
            GeometryReader { g in
                let w = max(1, g.size.width)
                let f = player.duration > 0 ? min(1, max(0, shown / player.duration)) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.35))
                    Capsule().fill(.white).frame(width: w * f)
                }
                .frame(height: active ? 6 : 3)
                .overlay(alignment: .leading) {
                    Circle().fill(.white).frame(width: 14, height: 14).offset(x: w * f - 7).opacity(active ? 1 : 0)
                }
                .shadow(color: .black.opacity(0.4), radius: 2)   // vê-se também sobre imagens claras
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        guard player.duration > 0 else { return }
                        player.scrubbing = true
                        drag.value = player.duration * min(1, max(0, v.location.x / w))
                    }
                    .onEnded { _ in
                        if let t = drag.value { browser.seek(to: t) }
                        drag.value = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { player.scrubbing = false }
                    })
            }
            .frame(height: 20)
            .onHover { hover.on = $0 }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .animation(.smooth(duration: 0.15), value: active)
        .accessibilityElement()
        .accessibilityLabel(L("Posição"))
        .accessibilityValue("\(PlayerState.clock(player.time)) / \(PlayerState.clock(player.duration))")
        .accessibilityAdjustableAction { browser.seek(by: $0 == .increment ? 5 : -5) }
    }
}

/// Ao lado do leitor: as setas para mudar de Short e o painel com o canal, os botões e os comentários
struct ShortsSidePanel: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var shorts: ShortsModel
    let video: Video
    let height: CGFloat
    let width: CGFloat

    var body: some View {
        HStack(alignment: .top, spacing: ShortsLayout.gap) {
            VStack(spacing: 12) {
                navButton("chevron.up", L("Short anterior (↑)"), enabled: shorts.hasPrevious) { browser.previousShort() }
                navButton("chevron.down", L("Short seguinte (↓)"), enabled: shorts.hasNext) { browser.nextShort() }
            }
            .frame(width: ShortsLayout.railWidth, height: height)

            VStack(alignment: .leading, spacing: 18) {
                info
                CommentsCard(model: browser.comments)
                    .id(video.id)   // outro Short: os comentários voltam ao topo
            }
            .frame(width: width, height: height, alignment: .top)
        }
        .padding(.top, 16)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Button {
                    if let p = video.channelPath { browser.openChannel(p, name: video.channel) }
                } label: {
                    HStack(spacing: 10) {
                        ChannelAvatar(url: video.avatar, name: video.channel, size: AvatarSize.card, channelPath: video.channelPath)
                        Text(video.channel.isEmpty ? "Canal do Short" : video.channel)
                            .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            .redacted(reason: video.channel.isEmpty ? .placeholder : [])
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(video.channelPath == nil)
                .help(video.channel)
                Spacer(minLength: 0)
                Button { browser.exitShorts() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).frame(width: 30, height: 30)
                        .background(.primary.opacity(0.08), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(CardPressStyle())
                .help(L("Sair dos Shorts (Esc)"))
                .accessibilityLabel(L("Sair dos Shorts"))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(video.title.isEmpty ? "Título do Short a carregar" : video.title)
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .redacted(reason: video.title.isEmpty ? .placeholder : [])
                Text(video.meta.isEmpty ? " " : video.meta)
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }

            HStack(spacing: 8) {
                AccountButtons.Like(model: browser.actions, videoId: video.id)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .fixedSize()
                AccountButtons.Subscribe(model: browser.actions, videoId: video.id)
                    .fixedSize()
                Spacer(minLength: 0)
                roundButton("link", L("Copiar link")) { browser.copyLink() }
                roundButton("ellipsis", L("Mais opções")) { VideoMenu.popUp(video, browser) }
            }
            .controlSize(.large)
            .frame(height: 32)   // os botões da conta chegam depois: sem saltos
        }
    }

    private func roundButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32)
                .background(.primary.opacity(0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(CardPressStyle())
        .help(help)
        .accessibilityLabel(help)
    }

    private func navButton(_ symbol: String, _ help: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .frame(width: ShortsLayout.railWidth, height: ShortsLayout.railWidth)
                .background(.primary.opacity(0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(CardPressStyle())
        .opacity(enabled ? 1 : 0.35)
        .disabled(!enabled)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Enquanto a primeira lista de Shorts não chega: a forma do ecrã em cinzento
struct ShortsLoading: View {
    @ObservedObject var shorts: ShortsModel
    let size: CGSize

    var body: some View {
        if shorts.loading {
            let p = ShortsLayout.playerSize(in: size)
            HStack(alignment: .top, spacing: 24) {
                RoundedRectangle(cornerRadius: 16).fill(.primary.opacity(0.08)).frame(width: p.width, height: p.height)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Circle().fill(.primary.opacity(0.08)).frame(width: 36, height: 36)
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.08)).frame(width: 130, height: 14)
                    }
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.08)).frame(width: 220, height: 18)
                    RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.06)).frame(width: 150, height: 12)
                }
                .padding(.leading, ShortsLayout.railWidth + ShortsLayout.gap)
                .frame(width: ShortsLayout.panelWidth(in: size) + ShortsLayout.railWidth + ShortsLayout.gap, alignment: .leading)
            }
            .shimmer()
            .padding(.top, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.appBackground)
            .accessibilityElement()
            .accessibilityLabel(L("A carregar Shorts"))
            .transition(.asymmetric(insertion: .identity, removal: .opacity))   // entra logo: por baixo a página está em branco
        }
    }
}
