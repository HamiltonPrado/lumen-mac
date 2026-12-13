import SwiftUI

/// Cartão de descrição: visualizações e data, texto com links (tempos saltam no vídeo,
/// canais abrem a página nativa, sites abrem no navegador) e capítulos.
struct DescriptionCard: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: CommentsModel
    @StateObject private var state = DescState()

    var body: some View {
        let info = model.info
        if !info.description.isEmpty || !info.chapters.isEmpty || !info.views.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text([info.views, info.relative.isEmpty ? info.date : info.relative].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 13, weight: .semibold))
                    if !info.chapters.isEmpty {
                        // fechado: o capítulo que está a tocar; aberto: quantos há
                        CurrentChapterLabel(player: browser.player, count: info.chapters.count, showCurrent: !state.expanded)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                // a fila de capítulos só com a descrição aberta: fechada, o cartão fica curto
                if !info.chapters.isEmpty, state.expanded || info.description.isEmpty {
                    ChapterStrip(chapters: info.chapters, player: browser.player)
                        .padding(.horizontal, -16)   // as setas encostam às margens do cartão
                }

                if !info.description.isEmpty {
                    Text(info.attributedDescription)
                        .font(.system(size: 13))
                        .lineSpacing(3)   // texto comprido: mais fácil de ler com mais entrelinha
                        .lineLimit(state.expanded ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .tint(Color.accentColor)
                    Button {
                        withAnimation(.smooth(duration: 0.25)) { state.expanded.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(state.expanded ? "Mostrar menos" : (info.chapters.isEmpty ? "Mostrar mais" : L("Mostrar mais e capítulos")))
                            Image(systemName: "chevron.down")
                                .rotationEffect(.degrees(state.expanded ? 180 : 0))
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(state.hover && !state.expanded ? 0.075 : 0.05), in: .rect(cornerRadius: 16))
            // fechado: clicar em qualquer sítio do cartão abre-o (como no YouTube)
            .contentShape(.rect(cornerRadius: 16))
            .onTapGesture { if !state.expanded, !info.description.isEmpty { withAnimation(.smooth(duration: 0.25)) { state.expanded = true } } }
            .onHover { h in withAnimation(.smooth(duration: 0.15)) { state.hover = h } }
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "lumen" else { return .systemAction }  // sites: navegador
                switch url.host() {
                case "seek": if let t = Double(url.lastPathComponent) { browser.seek(to: t); browser.playerCommand("play") }
                case "watch": browser.openWatch(id: url.lastPathComponent, playlistId: nil)
                case "channel": browser.openChannel(url.path())
                default: break
                }
                return .handled
            })
            .onChange(of: model.info.description) { state.expanded = false }
        }
    }
}

private final class DescState: ObservableObject {
    @Published var expanded = false
    @Published var hover = false
}

/// Capítulos com a imagem de cada um (das miniaturas da barra de tempo): clicar salta para lá.
/// O capítulo a tocar fica realçado.
private struct ChapterStrip: View {
    @EnvironmentObject var browser: Browser
    let chapters: [WatchInfo.Chapter]
    @ObservedObject var player: PlayerState

    var body: some View {
        let current = player.chapter(at: player.time)
        ArrowScrollRow(count: chapters.count, spacing: 12, horizontalPadding: 16, verticalPadding: 4, compact: true, arrowBottomPadding: 30) { i in
            let c = chapters[i]
            let isCurrent = current == c
            Button { browser.seek(to: c.start); browser.playerCommand("play") } label: {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .bottomLeading) {
                        if let sb = player.storyboard {
                            StoryboardFrame(storyboard: sb, time: min(c.start + 2, max(0, player.duration - 1)))
                                .frame(width: CGFloat(sb.width), height: CGFloat(sb.height))
                                .scaleEffect(144 / CGFloat(sb.width), anchor: .topLeading)
                                .frame(width: 144, height: 81, alignment: .topLeading)
                        } else {
                            Color.primary.opacity(0.08).frame(width: 144, height: 81)
                        }
                        Text(PlayerState.clock(c.start))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.black.opacity(0.7), in: .rect(cornerRadius: 4))
                            .padding(5)
                    }
                    .frame(width: 144, height: 81)
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: isCurrent ? 2 : 0))
                    Text(c.title)
                        .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                        .lineLimit(2, reservesSpace: true)
                        .frame(width: 144, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(CardPressStyle())
            .help("Saltar para “\(c.title)”")
            .accessibilityLabel("\(c.title), \(PlayerState.spoken(c.start))")
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
        }
    }
}

/// Fechado: o capítulo que está a tocar (acompanha o leitor); aberto: quantos capítulos há
private struct CurrentChapterLabel: View {
    @ObservedObject var player: PlayerState
    let count: Int
    let showCurrent: Bool

    var body: some View {
        if showCurrent, let now = player.chapter(at: player.time) {
            Label(now.title, systemImage: "list.bullet")
        } else {
            Label("\(count) capítulos", systemImage: "list.bullet")
        }
    }
}
