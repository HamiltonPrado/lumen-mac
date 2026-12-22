import AppKit
import SwiftUI

/// Controlos do leitor desenhados pela app (Liquid Glass), por cima do vídeo.
/// Aparecem ao mexer o rato (ou ao usar atalhos) e escondem-se sozinhos durante a reprodução.
/// Com o VoiceOver ligado ficam sempre visíveis, para se poder parar o vídeo a qualquer momento.
struct PlayerOverlay: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    @StateObject private var ui = OverlayUI()

    private var showControls: Bool {
        ui.visible || player.paused || player.ended || NSWorkspace.shared.isVoiceOverEnabled
    }

    var body: some View {
        ZStack {
            VideoPoster(player: player, video: browser.lightVideo)
            if browser.audioOnly, let v = browser.lightVideo {
                AudioOnlyCover(video: v, playing: !player.paused)
                    .transition(.opacity)
            }
            // Camada de clique: um clique alterna play/pausa, duplo clique = ecrã inteiro
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .gesture(TapGesture(count: 2).onEnded { browser.toggleFullscreen() }
                    .exclusively(before: TapGesture(count: 1).onEnded { browser.releaseTextFocus(); browser.togglePlay(); ui.poke() }))
                .accessibilityElement()
                .accessibilityLabel("Vídeo")
                .accessibilityHint("Clica para reproduzir ou pausar")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { browser.togglePlay() }

            if let reason = browser.unplayable, player.duration == 0 {
                UnplayableCard(reason: reason)
                    .transition(.opacity)
            } else if let next = browser.upcoming {
                EndCard(next: next, countdown: browser.countdown)
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            } else if player.waiting || player.starting {
                ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
                    .accessibilityLabel("A carregar")
            } else if player.paused || player.ended {
                Button { browser.togglePlay() } label: {
                    Image(systemName: player.ended ? "arrow.counterclockwise" : "play.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .frame(width: 72, height: 72)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .help(player.ended ? L("Ver outra vez") : L("Reproduzir (espaço)"))
                .accessibilityLabel(player.ended ? "Ver outra vez" : "Reproduzir")
            }

            if let r = browser.resumedFrom {
                VStack {
                    HStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                        Text("A continuar de \(PlayerState.clock(r))")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        Button("Recomeçar") { browser.restartFromBeginning() }
                            .buttonStyle(.plain)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .environment(\.colorScheme, .dark)
                    .padding(.top, 16)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // por cima da camada de clique (para os botões funcionarem) e por baixo da barra de controlos
            if let v = browser.lightVideo, browser.isCastingYouTube || player.airplayActive {
                CastCover(video: v, tvName: browser.castingTo?.name ?? "", airplay: !browser.isCastingYouTube)
                    .transition(.opacity)
            }
            VStack {
                Spacer()
                ControlBar(player: player, ui: ui)
                    .padding(16)
            }
            .opacity(showControls && !browser.isCastingYouTube ? 1 : 0)
            .allowsHitTesting(!browser.isCastingYouTube)
            .offset(y: showControls ? 0 : 8)
            .allowsHitTesting(showControls)
        }
        .animation(.smooth(duration: 0.25), value: showControls)
        .animation(.smooth(duration: 0.2), value: player.paused)
        .onContinuousHover { phase in
            switch phase {
            case .active: ui.poke()
            case .ended: ui.hideSoon(after: 0.4)
            }
        }
        .onChange(of: player.paused) { if !player.paused { ui.hideSoon() } }
        .onChange(of: browser.controlsPing) { ui.poke() }
        .onChange(of: browser.showCastPanel) { ui.menuOpen = browser.showCastPanel; if !browser.showCastPanel { ui.poke() } }
        .onChange(of: browser.testScrubHover) { ui.scrubHover = browser.testScrubHover; ui.menuOpen = browser.testScrubHover != nil } // atalhos de teclado: mostra a barra por um instante
        .onChange(of: showControls, initial: true) { browser.playerCommand("ui", showControls ? 1 : 0) }
    }
}

@MainActor
final class OverlayUI: ObservableObject {
    @Published var visible = true
    @Published var scrubHover: Double?   // posição (0…1) sob o rato na barra de tempo
    @Published var keepOpen = false      // rato sobre a barra
    var menuOpen = false                 // menu ⚙︎ aberto: nunca esconder
    private var hideTask: Task<Void, Never>?

    func poke() {
        if !visible { visible = true }
        NSCursor.setHiddenUntilMouseMoves(false)
        hideSoon()
    }

    func hideSoon(after s: Double = 2.5) {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(s))
            guard let self, !Task.isCancelled, !self.keepOpen, !self.menuOpen else { return }
            self.visible = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }
}

/// A miniatura por cima do leitor até o vídeo começar (em vez de um retângulo preto)
struct VideoPoster: View {
    @ObservedObject var player: PlayerState
    let video: Video?

    var body: some View {
        ZStack {
            if !player.started, let video {
                Color.clear   // preenche sem mudar o tamanho do leitor
                    .overlay {
                        RemoteImage(urls: video.thumbnailURLs, maxPixel: 1280)
                            .overlay(.black.opacity(0.25))   // a rodinha tem de se ver numa miniatura clara
                    }
                    .background(.black)
                    .clipped()
                    .id(video.id)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))   // entra logo: a aparecer aos poucos via-se preto
            }
        }
        .animation(.smooth(duration: 0.3), value: player.started)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Capa do modo só áudio: a miniatura desfocada a ocupar tudo e, ao centro, a capa e o título.
struct AudioOnlyCover: View {
    let video: Video
    let playing: Bool

    var body: some View {
        let thumb = video.thumbnailURLs
        GeometryReader { geo in
            ZStack {
                Color.black
                RemoteImage(urls: thumb, maxPixel: 320)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .blur(radius: 40)
                    .opacity(0.55)
                VStack(spacing: 16) {
                    RemoteImage(urls: thumb, maxPixel: 640)
                        .frame(width: min(geo.size.width * 0.42, 420), height: min(geo.size.width * 0.42, 420) * 9 / 16)
                        .clipShape(.rect(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
                    HStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: playing)
                        Text("Só áudio")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}


/// O YouTube não deixa ver este vídeo aqui: o motivo e o que se pode fazer
private struct UnplayableCard: View {
    @EnvironmentObject var browser: Browser
    let reason: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.92)   // tapa a mensagem esbatida do próprio YouTube
            VStack(spacing: 12) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text("Este vídeo não pode ser visto aqui")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Text(reason)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(maxWidth: 420)
                HStack(spacing: 10) {
                    Button("Abrir no YouTube", systemImage: "arrow.up.right.square") { browser.openFullPage() }
                    if browser.nextVideo != nil {
                        Button("Seguinte", systemImage: "forward.end.fill") { browser.playNext() }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .padding(.top, 6)
            }
            .padding(24)
        }
        .accessibilityElement(children: .contain)
    }
}
