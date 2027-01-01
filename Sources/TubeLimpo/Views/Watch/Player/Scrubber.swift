import AppKit
import SwiftUI

// MARK: - Barra de tempo

struct Scrubber: View {
    @ObservedObject var player: PlayerState
    @ObservedObject var ui: OverlayUI
    let onSeek: (Double) -> Void
    @StateObject private var drag = DragState()
    @Environment(\.playerScale) private var k

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let d = max(player.duration, 0.01)
            let progress = min(1, (drag.value ?? player.time) / d)
            let buffered = min(1, player.buffered / d)
            let active = drag.value != nil || ui.scrubHover != nil

            let barH: CGFloat = (active ? 6 : 4) * k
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
                // troço a repetir (A-B)
                if let a = player.loopStart {
                    Rectangle().fill(Color.accentColor)
                        .frame(width: max(3, w * (min(player.loopEnd ?? a, d) - a) / d), height: barH)
                        .offset(x: w * min(1, a / d))
                }
                // capítulo debaixo do rato: um pouco mais claro
                if let h = ui.scrubHover, let r = chapterRange(at: h * d, d) {
                    Rectangle().fill(.white.opacity(0.25))
                        .frame(width: w * (r.upperBound - r.lowerBound) / d, height: barH)
                        .offset(x: w * r.lowerBound / d)
                }
            }
            .frame(width: w, height: barH, alignment: .leading)
            // capítulos: a barra partida em troços com um pequeno espaço entre eles (como no YouTube)
            .mask(alignment: .leading) {
                if player.chapters.count > 1 {
                    ZStack(alignment: .leading) {
                        ForEach(Array(player.chapters.enumerated()), id: \.offset) { i, c in
                            let end = i + 1 < player.chapters.count ? player.chapters[i + 1].start : d
                            Capsule()
                                .frame(width: max(1, w * (min(end, d) - c.start) / d - 2), height: barH)
                                .offset(x: w * min(1, c.start / d))
                        }
                    }
                    .frame(width: w, height: barH, alignment: .leading)
                } else {
                    Capsule().frame(width: w, height: barH)
                }
            }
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
                            .font(.system(size: 11 * k, weight: .semibold).monospacedDigit())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.55), in: Capsule())
                            .background(.ultraThinMaterial, in: Capsule())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize()
                        if let sb = player.storyboard, !player.live {
                            // pré-visualização do sítio para onde se vai saltar (como no YouTube)
                            // mostrada a 240 pt de largura, seja qual for o tamanho das imagens do YouTube
                            let fw: CGFloat = 240 * k, fh = fw * CGFloat(sb.height) / CGFloat(max(sb.width, 1))
                            let zoom = fw / CGFloat(max(sb.width, 1))
                            VStack(spacing: 6) {
                                StoryboardFrame(storyboard: sb, time: t)
                                    .scaleEffect(zoom, anchor: .topLeading)
                                    .frame(width: fw, height: fh, alignment: .topLeading)
                                    .clipShape(.rect(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.7), lineWidth: 1))
                                    .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
                                label
                            }
                            .frame(width: max(fw, 220))
                            .offset(x: min(max(0, w * h - max(fw, 220) / 2), max(0, w - max(fw, 220))), y: -(fh + 34 * k))
                            .allowsHitTesting(false)
                        } else {
                            label.offset(x: min(max(0, w * h - 20), max(0, w - 220)), y: -20 * k)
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
        .frame(height: 16 * k)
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

extension Scrubber {
    /// Início e fim do capítulo onde está o tempo t
    func chapterRange(at t: Double, _ d: Double) -> ClosedRange<Double>? {
        let cs = player.chapters
        guard cs.count > 1, let i = cs.lastIndex(where: { $0.start <= t }) else { return nil }
        let end = i + 1 < cs.count ? cs[i + 1].start : d
        return cs[i].start...max(cs[i].start, min(end, d))
    }
}

/// Barra de tempo de um direto: a ponta direita é o momento atual da emissão, a esquerda o mais longe que se pode recuar.
struct LiveScrubber: View {
    @ObservedObject var player: PlayerState
    @ObservedObject var ui: OverlayUI
    /// Segundos atrás da emissão
    let onSeek: (Double) -> Void
    @StateObject private var drag = DragState()
    @Environment(\.playerScale) private var k

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let window = max(player.liveWindow, 1)
            let progress = drag.value ?? (player.atLive ? 1 : 1 - min(1, player.liveBehind / window))
            let active = drag.value != nil || ui.scrubHover != nil
            let barH: CGFloat = (active ? 6 : 4) * k
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25)).frame(height: barH)
                Capsule().fill(player.atLive && drag.value == nil ? Color.red : .white).frame(width: w * progress, height: barH)
            }
            .frame(width: w, height: barH, alignment: .leading)
            .overlay(alignment: .leading) {
                Circle().fill(.white).frame(width: 14, height: 14)
                    .offset(x: min(w - 14, max(0, w * progress - 7)))
                    .opacity(active ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .leading) {
                if let h = drag.value ?? ui.scrubHover {
                    let behind = (1 - h) * window
                    Text(behind < 15 ? L("Direto") : "−" + PlayerState.clock(behind))
                        .font(.system(size: 11 * k, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.55), in: Capsule())
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(.white)
                        .fixedSize()
                        .offset(x: min(max(0, w * h - 24), max(0, w - 64)), y: -20 * k)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let p) = phase { ui.scrubHover = min(1, max(0, p.x / w)) } else { ui.scrubHover = nil }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in player.scrubbing = true; drag.value = min(1, max(0, g.location.x / w)) }
                .onEnded { g in
                    player.scrubbing = false
                    drag.value = nil
                    onSeek((1 - min(1, max(0, g.location.x / w))) * window)
                })
            .animation(.smooth(duration: 0.15), value: active)
        }
        .frame(height: 16 * k)
        .help("Arrasta para recuar no direto")
        .accessibilityElement()
        .accessibilityLabel("Posição no direto")
        .accessibilityValue(player.atLive ? L("No momento atual") : L("%@ atrás do direto", PlayerState.spoken(player.liveBehind)))
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: onSeek(player.liveBehind - 10)
            case .decrement: onSeek(player.liveBehind + 10)
            @unknown default: break
            }
        }
    }
}

final class DragState: ObservableObject { @Published var value: Double? }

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
