import SwiftUI

/// Modo música: a capa grande, a cor dela no fundo e a lista ao lado. O leitor continua por baixo, a tocar.
struct MusicModeView: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    @ObservedObject var actions: VideoActionsModel
    let video: Video
    let size: CGSize
    @AppStorage(Pref.lyrics, store: TestMode.defaults) private var lyricsOn = false
    @AppStorage(Pref.lyricsAllowed, store: TestMode.defaults) private var lyricsAllowed = false
    @StateObject private var asking = HoverState()

    private var lyrics: Bool { lyricsOn && lyricsAllowed || TestMode.flag("LYRICS") }
    /// Os versos precisam de mais largura do que a lista
    private var side: CGFloat { lyrics ? max(LightLayout.sideWidth, min(480, size.width * 0.34)) : LightLayout.sideWidth }
    private var wide: Bool { size.width >= 900 }

    var body: some View {
        let area = size.width - 64 - (wide ? side + 32 : 0)
        // por baixo da capa cabem sempre o título, a barra de tempo e os botões
        let cover = max(240, min(area, 860, (size.height - (wide ? 300 : 345)) * 16 / 9))
        HStack(alignment: .top, spacing: 32) {
            VStack(spacing: 0) {
                Spacer(minLength: 16)
                if lyrics, !wide {   // janela estreita: a letra fica no lugar da capa
                    LyricsView(player: player, video: video)
                        .frame(width: cover, height: cover * 9 / 16)
                } else {
                RemoteImage(urls: video.thumbnailURLs, maxPixel: 1280)
                    .frame(width: cover, height: cover * 9 / 16)
                    .clipShape(.rect(cornerRadius: 20))
                    .shadow(color: .black.opacity(0.35), radius: 30, y: 16)
                    .scaleEffect(player.paused ? 0.96 : 1)
                    .animation(.smooth(duration: 0.35), value: player.paused)
                    .id(video.id)
                    .transition(.opacity)
                    .accessibilityHidden(true)
                }
                VStack(spacing: 4) {
                    Text(video.title)
                        .font(.system(size: 24, weight: .bold))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(video.channel)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .modifier(OpensChannel(video: video))
                }
                .padding(.top, 24)
                if !player.live { MusicScrubber(player: player).padding(.top, 16) }
                controls.padding(.top, 12)
                if !wide || lyrics, let next = browser.nextVideo {
                    Text(L("A seguir: %@", next.title))
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        .padding(.top, 12)
                }
                Spacer(minLength: 16)
            }
            .frame(width: max(cover, min(area, 480)))
            .frame(maxWidth: .infinity)
            if wide, lyrics {
                LyricsView(player: player, video: video)
                    .frame(width: side)
                    .padding(.vertical, 24)
            } else if wide {
                UpNextColumn(videos: browser.queue, title: browser.queueTitle.isEmpty ? "Mix" : browser.queueTitle,
                             subtitle: browser.queue.isEmpty ? "" : browser.mixSubtitle,
                             currentID: video.id, queued: browser.userQueue)
                    .padding(.top, 16)
            }
        }
        .padding(.horizontal, 32)
        .frame(width: size.width, height: size.height)
        .background { MusicBackground(video: video).ignoresSafeArea() }
        .onAppear { if TestMode.value("LYRICS") == "pedir" { asking.on = true } }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            // à esquerda o Gosto e à direita o volume, com a mesma largura: o botão de tocar fica ao centro
            HStack {
                if let s = actions.state, s.videoId == video.id {
                    round(s.liked ? "hand.thumbsup.fill" : "hand.thumbsup", s.liked ? L("Retirar o gosto") : L("Gosto")) { browser.toggleLike() }
                        .disabled(actions.busy)
                }
                Spacer(minLength: 0)
            }
            .frame(width: 112)
            round("backward.end.fill", player.time > 5 || !browser.hasPrevious ? L("Recomeçar") : L("Vídeo anterior")) { browser.playPrevious() }
            Button { browser.togglePlay() } label: {
                Image(systemName: player.ended ? "arrow.counterclockwise" : player.paused ? "play.fill" : "pause.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .help(player.paused ? L("Reproduzir") : L("Pausa"))
            .accessibilityLabel(player.paused ? L("Reproduzir") : L("Pausa"))
            round("forward.end.fill", L("Seguinte")) { browser.playNext() }
                .disabled(browser.nextVideo == nil)
            HStack(spacing: 6) {
                Button { browser.toggleMute() } label: {
                    Image(systemName: player.muted || player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 13)).frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(player.muted ? L("Ativar som") : L("Silenciar"))
                .accessibilityLabel(player.muted ? L("Ativar som") : L("Silenciar"))
                Slider(value: Binding(get: { player.muted ? 0 : player.volume }, set: { browser.setVolume($0) }), in: 0...1)
                    .controlSize(.mini)
                    .accessibilityLabel("Volume")
            }
            .frame(width: 112)
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 24) {
                Button { browser.setMusicMode(false) } label: { Label("Ver o vídeo", systemImage: "play.rectangle") }
                    .help("Sair do modo música (V)")
                Button {
                    if lyricsAllowed { withAnimation(.smooth(duration: 0.3)) { lyricsOn.toggle() } } else { asking.on = true }
                } label: { Label("Letra", systemImage: "quote.bubble").foregroundStyle(lyrics ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary)) }
                    .help(lyrics ? L("Esconder a letra") : L("Mostrar a letra"))
                    .accessibilityAddTraits(lyrics ? .isSelected : [])
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .fixedSize()
            .offset(y: 32)
            .alert("Mostrar a letra das músicas?", isPresented: $asking.on) {
                Button("Mostrar") { lyricsAllowed = true; withAnimation(.smooth(duration: 0.3)) { lyricsOn = true } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("A letra vem do LRCLIB, que recebe o nome da canção e do artista.")
            }
        }
        .padding(.bottom, 32)
    }

    private func round(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(width: 32, height: 32)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Barra de tempo do modo música. Só salta ao largar (a arrastar, cada passo era um pedido ao leitor).
private struct MusicScrubber: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    @StateObject private var drag = MusicDrag()

    var body: some View {
        let d = max(player.duration, 1)
        let t = min(d, drag.value ?? player.time)
        VStack(spacing: 2) {
            Slider(value: Binding(get: { t }, set: { v in
                if drag.active { drag.value = v } else { browser.seek(to: v) }
            }), in: 0...d) { editing in
                drag.active = editing
                if !editing, let v = drag.value { browser.seek(to: v); drag.value = nil }
            }
            .controlSize(.small)
            .disabled(player.duration == 0)
            .accessibilityLabel(L("Posição na música"))
            .accessibilityValue(PlayerState.spoken(t))
            HStack {
                Text(PlayerState.clock(t))
                Spacer()
                Text("-" + PlayerState.clock(max(0, player.duration - t)))
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }
}

@MainActor
private final class MusicDrag: ObservableObject {
    @Published var value: Double?
    var active = false
}

/// A capa muito desfocada a encher o fundo
private struct MusicBackground: View {
    let video: Video
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { g in
            // a imagem passa 40 pontos para fora de cada lado: o desfoque não deixa ver as margens dela
            let w = g.size.width + 80, h = g.size.height + 80
            ZStack {
                Color.appBackground
                RemoteImage(urls: video.thumbnailURLs, maxPixel: 96)
                    .frame(width: w, height: h)
                    .clipped()
                    .blur(radius: 90, opaque: true)
                    .saturation(scheme == .dark ? 1.4 : 1.8)
                    .brightness(scheme == .dark ? 0 : 0.2)   // uma capa escura não pode acinzentar o tema claro
                    .opacity(scheme == .dark ? 0.5 : 0.35)
                    .id(video.id)
                    .transition(.opacity)
            }
            .frame(width: w, height: h)
            .offset(x: -40, y: -40)
        }
        .clipped()
        .animation(.smooth(duration: 0.8), value: video.id)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
        .allowsWindowActivationEvents(true)
        .accessibilityHidden(true)
    }
}
