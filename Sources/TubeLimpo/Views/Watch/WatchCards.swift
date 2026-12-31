import SwiftUI

/// Por baixo do canal: dois cartões baixos, a descrição e o melhor comentário.
/// Clicar num abre-o por baixo dos dois, com a largura toda; clicar outra vez fecha-o.
struct WatchCards: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: CommentsModel
    let video: Video
    let width: CGFloat
    @StateObject private var state = CardsState()

    var body: some View {
        let mine = model.info.videoId == video.id
        let hasDescription = mine && (!model.info.description.isEmpty || !model.info.chapters.isEmpty)
        let side = width >= 520   // mais estreito: um por cima do outro
        let layout = side ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 0) {
            layout {
                card(.description, enabled: hasDescription) { descriptionPreview(mine: mine, hasText: hasDescription) }
                card(.comments, enabled: model.phase == .loaded || model.phase == .failed) { commentsPreview }
            }
            VStack(spacing: 0) {
            switch state.open {
            case .description where hasDescription: DescriptionBody(info: model.info, onClose: close).transition(.opacity)
            case .comments: CommentsSection(model: model, onClose: close).transition(.opacity)
            default: EmptyView()
            }
            }
            .padding(.top, state.open == nil ? 0 : 20)   // dentro do que desliza: não fica colado ao vídeo
            .id("below-open")
        }
        .onChange(of: video.id) { state.open = nil }
    }

    private func close() { withAnimation(.smooth(duration: 0.25)) { state.open = nil } }

    // MARK: Cartões

    private func card(_ kind: CardsState.Kind, enabled: Bool, @ViewBuilder content: () -> some View) -> some View {
        let on = state.open == kind
        let lit = enabled && state.hover == kind
        return Button {
            withAnimation(.smooth(duration: 0.25), completionCriteria: .logicallyComplete) { state.open = on ? nil : kind } completion: {
                // por baixo do vídeo cabe pouco: mostra logo o que se abriu (só no fim, antes ainda não tem altura)
                if state.open == kind { browser.belowScrollTarget = "below-open" }
            }
        } label: {
            content()
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .overlay(alignment: .topTrailing) {
                    if enabled {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(on ? 180 : 0))
                            .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(height: 88, alignment: .top)   // os dois iguais, e nada salta quando os dados chegam
                .background(.primary.opacity(on ? 0.12 : lit ? 0.08 : 0.05), in: .rect(cornerRadius: 12))
                .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { state.hover = h ? kind : (state.hover == kind ? nil : state.hover) } }
        .help(!enabled ? "" : on ? L("Mostrar menos") : L("Mostrar mais"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func heading(_ title: String, _ detail: String = "") -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ViewThatFits(in: .horizontal) {   // sem espaço: "25 M · há 9 anos"
                Text(title)
                Text(HomeFeed.rowStats(title))
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
            if !detail.isEmpty { Text(detail).font(.system(size: 13)).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .padding(.trailing, 24)   // lugar da seta
    }

    @ViewBuilder private func descriptionPreview(mine: Bool, hasText: Bool) -> some View {
        let info = model.info
        let stats = mine ? info.stats : ""
        // enquanto a página não chega, os dados do cartão do vídeo
        let shown = stats.isEmpty ? video.meta : stats
        VStack(alignment: .leading, spacing: 8) {
            heading(shown.isEmpty ? L("Descrição") : shown)
            if hasText {
                VStack(alignment: .leading, spacing: 2) {
                    if !info.chapters.isEmpty {
                        CurrentChapterLabel(player: browser.player, count: info.chapters.count).lineLimit(1)
                    }
                    Text(info.descriptionStart).lineLimit(info.chapters.isEmpty ? 2 : 1)
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
            } else if model.phase == .loading || model.phase == .idle {
                waiting
            } else {
                Text("Sem descrição").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var commentsPreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading(L("Comentários"), model.count)
            Group {
                switch model.phase {
                case .loading, .idle: waiting
                case .disabled: Text("Os comentários estão desativados neste vídeo.")
                case .failed: Text("Não foi possível carregar os comentários.")
                case .loaded:
                    if let c = model.comments.first {
                        HStack(alignment: .top, spacing: 8) {
                            ChannelAvatar(url: c.avatar, name: c.author, size: 24)
                            Text(c.text.split(whereSeparator: \.isNewline).joined(separator: " "))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    } else {
                        Text("Ainda não há comentários")
                    }
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
        }
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 4).frame(maxWidth: 280).frame(height: 10)
            RoundedRectangle(cornerRadius: 4).frame(maxWidth: 180).frame(height: 10)
        }
        .foregroundStyle(.primary.opacity(0.08))
        .accessibilityLabel("A carregar")
    }
}

@MainActor
private final class CardsState: ObservableObject {
    enum Kind { case description, comments }
    @Published var open: Kind?
    @Published var hover: Kind?
}

/// O que um dos cartões abriu: painel com a cor deles, título e uma cruz (o cartão fica escondido atrás do vídeo)
struct WatchPanel<Accessory: View, Content: View>: View {
    let title: String
    let detail: String
    let onClose: () -> Void
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer()
                accessory
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Fechar")
                .accessibilityLabel("Fechar")
            }
            .lineLimit(1)
            .frame(height: 28)
            .padding(.trailing, -8)   // a cruz alinha com a margem, não a área de clique
            content
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 12))
    }
}

/// A descrição aberta: capítulos e texto com links (tempos saltam no vídeo, canais abrem a página nativa, sites no navegador)
private struct DescriptionBody: View {
    @EnvironmentObject var browser: Browser
    let info: WatchInfo
    let onClose: () -> Void

    var body: some View {
        WatchPanel(title: L("Descrição"), detail: info.stats, onClose: onClose) { EmptyView() } content: {
            if !info.chapters.isEmpty {
                ChapterStrip(chapters: info.chapters, player: browser.player)
                    .frame(height: 128)          // fixa: numa janela estreita a fila media zero e desaparecia
                    .padding(.horizontal, -20)   // a fila desliza até às margens do painel
            }
            if !info.description.isEmpty {
                Text(info.attributedDescription)
                    .font(.system(size: 14))
                    .lineSpacing(4)   // texto comprido: mais fácil de ler com mais entrelinha
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .tint(Color.accentColor)
                    .frame(maxWidth: 760, alignment: .leading)   // linhas mais compridas cansam
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "lumen" else { Browser.openExternally(url); return .handled }   // sites: navegador (só http/https)
            switch url.host() {
            case "seek": if let t = Double(url.lastPathComponent) { browser.jump(to: t) }
            case "watch": browser.openWatch(id: url.lastPathComponent, playlistId: nil)
            case "channel": browser.openChannel(url.path())
            default: break
            }
            return .handled
        })
    }
}

/// Capítulos com a imagem de cada um (das miniaturas da barra de tempo): clicar salta para lá.
/// O capítulo a tocar fica realçado.
private struct ChapterStrip: View {
    @EnvironmentObject var browser: Browser
    let chapters: [WatchInfo.Chapter]
    @ObservedObject var player: PlayerState

    var body: some View {
        let current = player.chapter(at: player.time)
        ArrowScrollRow(count: chapters.count, spacing: 12, horizontalPadding: 20, verticalPadding: 4, compact: true, arrowBottomPadding: 30) { i in
            let c = chapters[i]
            let isCurrent = current == c
            Button { browser.jump(to: c.start) } label: {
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

/// O capítulo que está a tocar (acompanha o leitor); antes do primeiro, quantos há
private struct CurrentChapterLabel: View {
    @ObservedObject var player: PlayerState
    let count: Int

    var body: some View {
        if let now = player.chapter(at: player.time) {
            Label(now.title, systemImage: "list.bullet")
        } else {
            Label("\(count) capítulos", systemImage: "list.bullet")
        }
    }
}
