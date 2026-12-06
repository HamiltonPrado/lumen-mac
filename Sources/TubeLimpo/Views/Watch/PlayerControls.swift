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

            if let next = browser.upcoming {
                EndCard(next: next, countdown: browser.countdown)
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            } else if player.waiting {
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
                .help(player.ended ? "Ver outra vez" : "Reproduzir (espaço)")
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

// MARK: - Barra de controlos

private struct ControlBar: View {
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
                    IconButton(symbol: "backward.end.fill", label: player.time > 5 || !browser.hasPrevious ? "Recomeçar" : "Vídeo anterior",
                               shortcut: "⇧P") { browser.playPrevious() }
                    if !player.live {
                        IconButton(symbol: "gobackward.10", label: "Recuar 10 segundos", shortcut: "J") { browser.seek(by: -10) }
                    }
                    IconButton(symbol: player.paused ? "play.fill" : "pause.fill", size: 20,
                               label: player.paused ? "Reproduzir" : "Pausa", shortcut: "espaço") { browser.togglePlay() }
                        .contentTransition(.symbolEffect(.replace))
                    if !player.live {
                        IconButton(symbol: "goforward.10", label: "Avançar 10 segundos", shortcut: "L") { browser.seek(by: 10) }
                    }
                    if let next = browser.nextVideo {
                        IconButton(symbol: "forward.end.fill", label: "Seguinte: \(next.title)", shortcut: "⇧N") { browser.playNext() }
                    }
                    if !player.live {

                        Text("\(PlayerState.clock(player.time)) / \(PlayerState.clock(player.duration))")
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.leading, 8)
                            .accessibilityLabel("\(PlayerState.spoken(player.time)) de \(PlayerState.spoken(player.duration))")
                        if let ch = player.chapter(at: player.time), !ch.title.isEmpty {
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
                                   label: player.caption.isEmpty ? "Ativar legendas" : "Desativar legendas", shortcut: "C") {
                            browser.setCaptions(player.caption.isEmpty ? (player.captionTracks.first?.code ?? "") : "")
                        }
                    }

                    SettingsMenu(player: player, ui: ui)

                    IconButton(symbol: browser.isCastingYouTube || player.airplayActive ? "tv.fill" : "tv",
                               label: "Ver na TV", shortcut: nil) { browser.showCastPanel = true }
                        .popover(isPresented: $browser.showCastPanel, arrowEdge: .top) {
                            CastPanel(player: player).environmentObject(browser)
                        }
                    IconButton(symbol: "pip.enter", label: "Imagem em imagem", shortcut: nil) { browser.pictureInPicture() }
                    IconButton(symbol: browser.playerFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                               label: browser.playerFullscreen ? "Sair do ecrã inteiro" : "Ecrã inteiro", shortcut: "F") {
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
private struct LiveRow: View {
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

/// ⚙︎ Definições do vídeo: legendas, velocidade, qualidade, reprodução automática, repetir, link.
/// É um NSMenu nativo: o conteúdo fica fixo enquanto está aberto (o estado do leitor muda 4×/s e
/// um Menu do SwiftUI seria reconstruído e fechava-se) e a barra mantém-se visível até ele fechar.
private struct SettingsMenu: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState
    @ObservedObject var ui: OverlayUI
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button { showMenu() } label: {
            HStack(spacing: 4) {
                Image(systemName: "gearshape.fill").font(.system(size: 15, weight: .semibold))
                if !player.live, player.rate != 1 {
                    Text("\(player.rate.formatted())×").font(.system(size: 11, weight: .bold).monospacedDigit())
                }
                if !player.qualities.isEmpty {
                    Text(PlayerState.short(player.quality))
                        .font(.system(size: 9, weight: .heavy))
                        .padding(.horizontal, 3)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.8), lineWidth: 1))
                }
            }
            .frame(minWidth: 36, minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .help("Definições do vídeo")
        .accessibilityLabel("Definições do vídeo")
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let b = browser, p = player

        if !p.captionTracks.isEmpty {
            let sub = NSMenu()
            sub.addItem(ClosureItem(L("Desligadas"), checked: p.caption.isEmpty) { b.setCaptions("") })
            for t in p.captionTracks {
                sub.addItem(ClosureItem(t.name, checked: p.caption == t.code) { b.setCaptions(t.code) })
            }
            menu.addItem(submenuItem(L("Legendas"), symbol: "captions.bubble", detail: p.captionTracks.first { $0.code == p.caption }?.name ?? "Desligadas", sub))
        }
        if !p.live {
            let sub = NSMenu()
            for r in [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0] {
                sub.addItem(ClosureItem(r == 1 ? "Normal" : "\(r.formatted())×", checked: p.rate == r) { b.setRate(r) })
            }
            menu.addItem(submenuItem(L("Velocidade"), symbol: "gauge.with.dots.needle.50percent", detail: p.rate == 1 ? "Normal" : "\(p.rate.formatted())×", sub))
        }
        if !p.qualities.isEmpty {
            let sub = NSMenu()
            for q in p.qualities {
                sub.addItem(ClosureItem(PlayerState.label(q), checked: p.quality == q) { b.setQuality(q) })
            }
            menu.addItem(submenuItem(L("Qualidade"), symbol: "sparkles.tv", detail: PlayerState.label(p.quality), sub))
        }
        menu.addItem(.separator())
        menu.addItem(ClosureItem(L("Só áudio"), symbol: "headphones", checked: b.audioOnly) { b.toggleAudioOnly() })
        do {   // temporizador para dormir
            let sub = NSMenu()
            let on = b.sleepTimerEnd != nil || b.sleepAtEndOfVideo
            sub.addItem(ClosureItem(L("Desligado"), checked: !on) { if on { b.cancelSleepTimer() } })
            for m in [15, 30, 45, 60, 90] { sub.addItem(ClosureItem(L("%@ minutos", String(describing: m))) { b.setSleepTimer(minutes: m) }) }
            sub.addItem(ClosureItem(L("No fim do vídeo"), checked: b.sleepAtEndOfVideo) { b.setSleepTimer(minutes: nil) })
            menu.addItem(submenuItem(L("Temporizador"), symbol: "moon.zzz", detail: b.sleepTimerLabel ?? "Desligado", sub))
        }
        let autoplay = UserDefaults.standard.bool(forKey: Pref.autoplay)
        menu.addItem(ClosureItem(L("Reprodução automática"), symbol: "play.square.stack", checked: autoplay) {
            UserDefaults.standard.set(!autoplay, forKey: Pref.autoplay)
        })
        if !p.live {
            menu.addItem(ClosureItem(L("Repetir vídeo"), symbol: "repeat", checked: p.loop) { p.loop.toggle() })
            menu.addItem(.separator())
            menu.addItem(ClosureItem(L("Copiar link neste momento"), symbol: "link.badge.plus") { b.copyLinkAtTime() })
        }
        menu.addItem(.separator())
        let open = openSettings
        menu.addItem(ClosureItem(L("Mais definições…"), symbol: "gearshape") { open() })

        // a barra fica visível enquanto o menu estiver aberto (popUp só regressa quando fecha)
        ui.menuOpen = true
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        ui.menuOpen = false
        ui.poke()
    }

    private func submenuItem(_ title: String, symbol: String, detail: String, _ sub: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.badge = NSMenuItemBadge(string: detail)
        item.submenu = sub
        return item
    }
}

private struct IconButton: View {
    let symbol: String
    var size: CGFloat = 15
    let label: String
    let shortcut: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 36, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .help(shortcut.map { "\(label) (\($0))" } ?? label)
        .accessibilityLabel(label)
    }
}

private struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Barra de tempo

private struct Scrubber: View {
    @ObservedObject var player: PlayerState
    @ObservedObject var ui: OverlayUI
    let onSeek: (Double) -> Void
    @StateObject private var drag = DragState()

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let d = max(player.duration, 0.01)
            let progress = min(1, (drag.value ?? player.time) / d)
            let buffered = min(1, player.buffered / d)
            let active = drag.value != nil || ui.scrubHover != nil

            let barH: CGFloat = active ? 6 : 4
            // Só a barra define o tamanho; a bolinha e a pré-visualização ficam em overlays.
            // (Antes estavam no mesmo ZStack: a pré-visualização alta fazia as cápsulas crescer
            // e a barra branca tapava os controlos.)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2)).frame(height: barH)
                Capsule().fill(.white.opacity(0.35)).frame(width: w * buffered, height: barH)
                Capsule().fill(.white).frame(width: w * progress, height: barH)
                // partes do SponsorBlock (patrocínios, etc.), nas cores habituais
                ForEach(player.segments.filter { $0.category.enabled }) { s in
                    Rectangle()
                        .fill(s.category.color.opacity(0.85))
                        .frame(width: max(2, w * (min(s.end, d) - s.start) / d), height: barH)
                        .offset(x: w * min(1, s.start / d))
                }
                // divisões entre capítulos
                ForEach(player.chapters.dropFirst(), id: \.self) { c in
                    Rectangle()
                        .fill(.black.opacity(0.7))
                        .frame(width: 2, height: barH)
                        .offset(x: w * min(1, c.start / d) - 1)
                }
            }
            .frame(width: w, height: barH, alignment: .leading)
            .overlay(alignment: .leading) {
                Circle()
                    .fill(.white)
                    .frame(width: 14, height: 14)
                    .offset(x: w * progress - 7)
                    .opacity(active ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .leading) {
                    if let h = ui.scrubHover ?? drag.value.map({ $0 / d }) {
                        let t = h * d
                        let seg = player.segments.first { t >= $0.start && t < $0.end && $0.category.enabled }
                        let title = seg.map { $0.category.short } ?? player.chapter(at: t)?.title ?? ""
                        let label = Text(title.isEmpty ? PlayerState.clock(t) : "\(PlayerState.clock(t)) · \(title)")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.75), in: Capsule())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize()
                        if let sb = player.storyboard, !player.live {
                            // pré-visualização do sítio para onde se vai saltar (como no YouTube)
                            let fw = CGFloat(sb.width), fh = CGFloat(sb.height)
                            VStack(spacing: 6) {
                                StoryboardFrame(storyboard: sb, time: t)
                                    .frame(width: fw, height: fh)
                                    .clipShape(.rect(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.85), lineWidth: 1.5))
                                    .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                                label
                            }
                            .frame(width: max(fw, 220))
                            .offset(x: min(max(0, w * h - max(fw, 220) / 2), max(0, w - max(fw, 220))), y: -(fh + 34))
                            .allowsHitTesting(false)
                        } else {
                            label.offset(x: min(max(0, w * h - 20), max(0, w - 220)), y: -20)
                        }
                    }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let p) = phase { ui.scrubHover = min(1, max(0, p.x / w)) } else { ui.scrubHover = nil }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    player.scrubbing = true
                    drag.value = min(1, max(0, g.location.x / w)) * d
                }
                .onEnded { g in
                    let t = min(1, max(0, g.location.x / w)) * d
                    drag.value = nil
                    onSeek(t)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { player.scrubbing = false }
                })
            .animation(.smooth(duration: 0.15), value: active)
        }
        .frame(height: 16)
        .help("Arrasta para mudar de posição (←/→ 5 s)")
        // VoiceOver: controlo ajustável com o tempo atual
        .accessibilityElement()
        .accessibilityLabel("Posição no vídeo")
        .accessibilityValue("\(PlayerState.spoken(player.time)) de \(PlayerState.spoken(player.duration))")
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: onSeek(player.time + 10)
            case .decrement: onSeek(player.time - 10)
            @unknown default: break
            }
        }
    }
}

private final class DragState: ObservableObject { @Published var value: Double? }

// MARK: - Volume (sempre visível)

private struct VolumeControl: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var player: PlayerState

    private var level: Double { player.muted ? 0 : player.volume }
    private var symbol: String {
        if level == 0 { return "speaker.slash.fill" }
        return level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    var body: some View {
        HStack(spacing: 2) {
            IconButton(symbol: symbol, label: player.muted ? "Ativar som" : "Silenciar", shortcut: "M") { browser.toggleMute() }
            Slider(value: Binding(get: { level }, set: { browser.setVolume($0) }), in: 0...1)
                .controlSize(.mini)
                .tint(.white)
                .frame(width: 80)
                .help("Volume: \(Int(level * 100)) % (↑/↓)")
                .accessibilityLabel("Volume")
                .accessibilityValue("\(Int(level * 100)) por cento")
        }
    }
}


// MARK: - Cartão final "A seguir"

/// No fim do vídeo: o próximo, com contagem de 5 s (ou à escolha, sem reprodução automática).
private struct EndCard: View {
    @EnvironmentObject var browser: Browser
    let next: Video
    let countdown: Int?

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                if let c = countdown {
                    ZStack {
                        Circle().stroke(.white.opacity(0.25), lineWidth: 3)
                        Circle()
                            .trim(from: 0, to: CGFloat(5 - c) / 5)
                            .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 1), value: c)
                        Text("\(c)").font(.system(size: 15, weight: .bold).monospacedDigit())
                    }
                    .frame(width: 36, height: 36)
                }
                Text(countdown == nil ? "A seguir" : "A seguir em \(countdown ?? 0) s")
                    .font(.system(size: 15, weight: .semibold))
                    .contentTransition(.numericText(countsDown: true))
                Spacer(minLength: 0)
            }

            HStack(alignment: .top, spacing: 12) {
                Color.clear
                    .frame(width: 160, height: 90)
                    .overlay { RemoteImage(urls: [next.thumbnail ?? Video.fallbackThumb(next.id)], maxPixel: 320) }
                    .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(next.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(3)
                    if !next.channel.isEmpty {
                        Text(next.channel).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Button("Cancelar") { browser.cancelUpcoming() }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
                Button { browser.playUpcoming() } label: {
                    Label("Ver agora", systemImage: "play.fill")
                }
                .buttonStyle(PlayButtonStyle())   // branco sólido, como o "Ver" do Início
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(width: 400)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("A seguir: \(next.title)")
    }
}

/// Capa do modo só áudio: a miniatura desfocada a ocupar tudo e, ao centro, a capa e o título.
private struct AudioOnlyCover: View {
    let video: Video
    let playing: Bool

    var body: some View {
        let thumb = [video.thumbnail ?? Video.fallbackThumb(video.id), Video.fallbackThumb(video.id)]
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

/// Um fotograma da folha de miniaturas: a folha inteira, deslocada e recortada no fotograma certo.
final class SheetLoader: ObservableObject {
    @Published var image: NSImage?
    private var current: URL?

    @MainActor
    func load(_ url: URL) {
        guard url != current else { return }
        current = url
        if let img = ImageLoader.shared.cached(url, maxPixel: 2000) { image = img; return }
        Task { @MainActor in
            let img = await ImageLoader.shared.image(url, maxPixel: 2000)
            if current == url, let img { image = img }   // mantém a folha anterior até a nova chegar
        }
    }
}

struct StoryboardFrame: View {
    let storyboard: Storyboard
    let time: Double
    @StateObject private var loader = SheetLoader()

    var body: some View {
        let f = storyboard.frame(at: time)
        let w = CGFloat(storyboard.width), h = CGFloat(storyboard.height)
        ZStack(alignment: .topLeading) {
            Color.black
            if let img = loader.image, let f, img.size.width > 0 {
                // a largura da folha é sempre "colunas × largura"; a altura segue a proporção real
                // (a última folha de cada vídeo tem menos linhas e não pode ser esticada)
                let sheetW = w * CGFloat(storyboard.cols)
                let sheetH = sheetW * img.size.height / img.size.width
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.medium)
                    .frame(width: sheetW, height: sheetH)
                    .offset(x: -w * CGFloat(f.col), y: -h * CGFloat(f.row))
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .clipped()
        .onAppear { if let f { loader.load(f.url) } }
        .onChange(of: f?.url) { if let u = f?.url { loader.load(u) } }
        .accessibilityHidden(true)
    }
}
