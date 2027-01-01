import AppKit
import SwiftUI

/// Controlos do leitor desenhados pela app (Liquid Glass), por cima do vídeo.
/// Aparecem ao mexer o rato (ou ao usar atalhos) e escondem-se sozinhos durante a reprodução.
/// Com o VoiceOver ligado ficam sempre visíveis, para se poder parar o vídeo a qualquer momento.
struct PlayerOverlay: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    /// Espaço à direita para o chat do direto em ecrã inteiro (a barra não fica por baixo dele)
    var chatInset: CGFloat = 0
    @StateObject private var ui = OverlayUI()
    /// Botão do rato em baixo há um bocado (volta a falso sozinho, mesmo que o gesto seja interrompido)
    @GestureState private var holding = false

    private var showControls: Bool {
        // no sofá o cartão do fim fica sozinho: os controlos são grandes e tapavam-no
        if browser.couchMode, browser.upcoming != nil, browser.trayChoice == nil { return false }
        return ui.visible || browser.trayChoice != nil || player.paused || player.ended || NSWorkspace.shared.isVoiceOverEnabled
    }

    var body: some View {
        let k = browser.couchMode ? CouchLayout.player(ui.width) : 1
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
                    .exclusively(before: TapGesture(count: 1).onEnded {
                        if player.boosting || Date().timeIntervalSince(ui.boostEnded) < 0.3 { return }   // largar o botão não é um clique
                        if browser.trayChoice != nil { browser.toggleTray(); return }   // fora da fila: fecha-a
                        browser.releaseTextFocus(); browser.togglePlay(); ui.poke()
                    }))
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.4, maximumDistance: 10)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .updating($holding) { value, on, _ in if case .second(true, _) = value { on = true } })
                .onChange(of: holding) {
                    if holding { browser.beginBoost() } else { if player.boosting { ui.boostEnded = Date() }; browser.endBoost() }
                }
                .onDisappear { browser.endBoost() }
                .accessibilityElement()
                .accessibilityLabel("Vídeo")
                .accessibilityHint("Clica para reproduzir ou pausar")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { browser.togglePlay() }

            if let start = browser.startsAt, let v = browser.lightVideo, browser.unplayable != nil, player.duration == 0 {
                UpcomingCard(video: v, start: start)
                    .transition(.opacity)
            } else if let reason = browser.unplayable, player.duration == 0 {
                UnplayableCard(reason: reason)
                    .transition(.opacity)
            } else if let next = browser.upcoming, !browser.couchMode || browser.trayChoice == nil {
                EndCard(next: next, countdown: browser.countdown)
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            } else if player.waiting || player.starting {
                ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false)
                    .accessibilityLabel("A carregar")
            } else if player.paused || player.ended {
                Button { browser.togglePlay() } label: {
                    Image(systemName: player.ended ? "arrow.counterclockwise" : "play.fill")
                        .font(.system(size: 28 * k, weight: .semibold))
                        .frame(width: 72 * k, height: 72 * k)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
                .help(player.ended ? L("Ver outra vez") : L("Reproduzir (espaço)"))
                .accessibilityLabel(player.ended ? "Ver outra vez" : "Reproduzir")
            }

            if player.boosting {
                Label("2×", systemImage: "forward.fill")
                    .font(.system(size: 13 * k, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .environment(\.colorScheme, .dark)
                    .padding(.top, 16)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            } else if let r = browser.resumedFrom {
                VStack {
                    HStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                        Text("A continuar de \(PlayerState.clock(r))")
                            .font(.system(size: 13 * k, weight: .semibold).monospacedDigit())
                        Button("Recomeçar") { browser.restartFromBeginning() }
                            .buttonStyle(.plain)
                            .font(.system(size: 13 * k, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .environment(\.colorScheme, .dark)
                    .padding(.top, 16 * k)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // por cima da camada de clique (para os botões funcionarem) e por baixo da barra de controlos
            if let v = browser.lightVideo, browser.isCastingYouTube || player.airplayActive {
                CastCover(link: browser.tv, video: v, tvName: browser.castingTo?.name ?? "", airplay: !browser.isCastingYouTube)
                    .transition(.opacity)
            }
            if browser.trayChoice != nil || browser.couchMode && showControls && !browser.isCastingYouTube {   // escurece só em baixo, para os títulos se lerem
                LinearGradient(colors: [.clear, .black.opacity(0.6), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 440 * k)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                if browser.trayChoice != nil {
                    UpNextTray()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if browser.couchMode, let v = browser.lightVideo {
                    CouchNowPlaying(video: v).transition(.opacity)
                }
                ControlBar(player: player, ui: ui)
                    .padding(browser.couchMode ? 0 : 16)
            }
            .padding(.horizontal, browser.couchMode ? 32 * k : 0)
            .padding(.bottom, browser.couchMode ? 16 * k : 0)
            .padding(.trailing, chatInset)
            .opacity(showControls && !browser.isCastingYouTube ? 1 : 0)
            .allowsHitTesting(!browser.isCastingYouTube)
            .offset(y: showControls ? 0 : 8)
            .allowsHitTesting(showControls)
        }
        .environment(\.playerScale, k)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { ui.width = $0 }
        .animation(.smooth(duration: 0.25), value: showControls)
        .animation(.smooth(duration: 0.2), value: player.paused)
        .animation(.smooth(duration: 0.15), value: player.boosting)
        .onContinuousHover { phase in
            switch phase {
            case .active: ui.poke()
            case .ended: ui.hideSoon(after: 0.4)
            }
        }
        .onChange(of: player.paused) { if !player.paused { ui.hideSoon() } }
        .onChange(of: browser.controlsPing) { ui.poke() }
        .onChange(of: browser.trayChoice == nil) { ui.menuOpen = browser.trayChoice != nil; ui.poke() }
        .onChange(of: browser.showVideoSettings) { ui.menuOpen = browser.showVideoSettings; if !browser.showVideoSettings { ui.poke() } }
        .onChange(of: browser.showCastPanel) { ui.menuOpen = browser.showCastPanel; if !browser.showCastPanel { ui.poke() } }
        .onChange(of: browser.testScrubHover) { ui.scrubHover = browser.testScrubHover; ui.menuOpen = browser.testScrubHover != nil } // atalhos de teclado: mostra a barra por um instante
        .onChange(of: browser.trayChoice != nil ? 2.0 : showControls ? 1 : 0, initial: true) { _, v in browser.playerCommand("ui", v) }
    }
}

@MainActor
final class OverlayUI: ObservableObject {
    @Published var visible = true
    @Published var width: CGFloat = 0    // para o tamanho dos controlos no modo sofá
    @Published var scrubHover: Double?   // posição (0…1) sob o rato na barra de tempo
    @Published var keepOpen = false      // rato sobre a barra
    var boostEnded = Date.distantPast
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
