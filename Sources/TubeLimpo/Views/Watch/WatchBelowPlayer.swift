import SwiftUI

/// Tudo o que fica por baixo do leitor: título e ações, descrição, Mix, chat e comentários.
/// - janelas muito largas: descrição e comentários lado a lado (o espaço por baixo do vídeo ficava vazio);
/// - modo cinema: "A seguir" (ou o Mix) numa coluna à direita, por baixo do vídeo;
/// - janelas estreitas num Mix: a lista das músicas aqui, porque não há coluna ao lado.
struct WatchBelowPlayer: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    let upNext: [Video]
    let afterQueue: [Video]
    let width: CGFloat
    let showUpNextRow: Bool
    /// Já há uma coluna "A seguir"/Mix/chat ao lado do leitor
    let sideColumnShown: Bool
    let theater: Bool

    static let splitMinWidth: CGFloat = 1000
    static let sideMinWidth: CGFloat = 980

    var body: some View {
        // modo cinema largo: coluna à direita por baixo do vídeo
        let side = theater && width >= Self.sideMinWidth
        let mainW = side ? width - 24 - LightLayout.sideWidth : width
        let split = mainW >= Self.splitMinWidth
        let mixInline = browser.inMix && !side && !sideColumnShown
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 32) {
                LightInfo(video: video, upNext: upNext,
                          showUpNextRow: showUpNextRow && !side && !mixInline, showDescription: !split)
                if mixInline { MixListSection() }
                // sem coluna ao lado: o chat do direto fica aqui, antes dos comentários
                if !sideColumnShown && browser.hasChat {
                    if browser.liveChatShown {
                        LiveChatColumn(videoId: video.id, replay: browser.isLiveNow ? nil : browser.chatReplay, width: nil, height: 440)
                    } else {
                        Button(browser.isLiveNow ? L("Mostrar chat em direto") : L("Mostrar o chat"), systemImage: "bubble.left.and.bubble.right") { browser.setLiveChatVisible(true) }
                            .buttonStyle(.bordered)
                    }
                }
                if split {
                    HStack(alignment: .top, spacing: 32) {
                        DescriptionCard(model: browser.comments)
                            .frame(width: (mainW - 32) * 0.42, alignment: .leading)
                        CommentsSection(model: browser.comments)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("below-comments")
                    }
                } else {
                    CommentsSection(model: browser.comments).id("below-comments")
                }
            }
            .frame(width: mainW, alignment: .leading)
            if side {
                Group {
                    if browser.inMix { MixListSection(expandedByDefault: true) }
                    else { UpNextStack(videos: afterQueue, queued: browser.userQueue) }
                }
                .frame(width: LightLayout.sideWidth, alignment: .leading)
                .padding(.top, 16)
                .id("below-side")
            }
        }
    }
}

/// As músicas do Mix numa lista que acompanha a página (sem altura própria, ao contrário da coluna).
/// Fechada mostra a música atual e as seguintes; "Mostrar todas" abre a lista inteira.
struct MixListSection: View {
    @EnvironmentObject var browser: Browser
    var expandedByDefault = false
    @StateObject private var state = MixListState()

    var body: some View {
        let all = browser.queue
        let cur = all.firstIndex { $0.id == browser.lightVideo?.id } ?? 0
        let open = state.showAll ?? expandedByDefault
        let range = open ? 0..<all.count : max(0, cur - 1)..<min(all.count, cur + 7)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(browser.queueTitle.isEmpty ? "Mix" : browser.queueTitle)
                        .font(.system(size: 17, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                        .lineLimit(1)
                    Text(browser.mixSubtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button { browser.shuffleQueueRest() } label: {
                    Image(systemName: "shuffle").font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .help("Baralhar as músicas que faltam")
                .accessibilityLabel("Baralhar as músicas que faltam")
            }
            .padding(.horizontal, 8)
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(range, id: \.self) { i in
                    UpNextRow(video: all[i], number: i + 1, isCurrent: i == cur)
                }
            }
            if all.count > range.count || open && !expandedByDefault {
                Button(open ? L("Mostrar menos") : L("Mostrar todas (%lld)", all.count)) {
                    withAnimation(.smooth(duration: 0.25)) { state.showAll = !open }
                }
                .buttonStyle(.borderless)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 8)
            }
        }
    }
}

/// "A seguir" em lista simples (modo cinema): a tua fila primeiro, depois as sugestões
struct UpNextStack: View {
    let videos: [Video]
    var queued: [Video] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("A seguir")
                .font(.system(size: 17, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 8)
            LazyVStack(alignment: .leading, spacing: 4) {
                if !queued.isEmpty {
                    Text("A tua fila · \(queued.count)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                    ForEach(queued) { UpNextRow(video: $0, queued: true) }
                    Rectangle().fill(.primary.opacity(0.12)).frame(height: 1).padding(8)
                }
                ForEach(videos.prefix(20)) { UpNextRow(video: $0) }
            }
        }
    }
}

@MainActor
private final class MixListState: ObservableObject { @Published var showAll: Bool? }
