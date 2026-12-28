import SwiftUI

// Ecrã de vídeo (leitor leve). Escala: espaçamento 8/12/16/24/32 · tipo 12/13/15/17/24 · raio 8/16.

/// Medidas do ecrã de vídeo: leitor o maior possível; em janelas largas "A seguir" fica numa coluna.
struct LightLayout {
    static let sideWidth: CGFloat = 340
    let playerWidth: CGFloat
    let playerHeight: CGFloat
    let wide: Bool          // coluna lateral "A seguir"
    let showUpNextRow: Bool // em janelas estreitas: fila horizontal por baixo

    init(size: CGSize, fullscreen: Bool, theater: Bool = false) {
        if fullscreen {
            wide = false; showUpNextRow = false
            playerWidth = size.width; playerHeight = size.height
            return
        }
        if theater {
            // modo cinema: a largura toda (sem coluna). Por baixo fica o mesmo espaço do modo normal: título,
            // canal e ações à vista, o resto desliza (com mais altura o vídeo tapava quase tudo).
            // Ganha-se tamanho quando a janela é alta; numa janela baixa o vídeo fica do tamanho normal.
            wide = false; showUpNextRow = false
            playerWidth = max(480, min(size.width - 64, (size.height - 16 - 150) * 16 / 9))
            playerHeight = playerWidth * 9 / 16
            return
        }
        let infoH: CGFloat = 16 + 150
        wide = size.width >= 1100
        if wide {
            let maxW = size.width - 32 * 2 - 24 - Self.sideWidth
            playerWidth = max(480, min(maxW, (size.height - infoH) * 16 / 9))
            showUpNextRow = false
        } else {
            let maxW = max(320, size.width - 64)
            let withRow = min(maxW, (size.height - infoH - 24 - 230) * 16 / 9)
            showUpNextRow = withRow >= 560
            playerWidth = showUpNextRow ? withRow : max(320, min(maxW, (size.height - infoH) * 16 / 9))
        }
        playerHeight = playerWidth * 9 / 16
    }
}

/// Informação por baixo do leitor: título, canal (clicável) e ações.
struct LightInfo: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    let upNext: [Video]
    let showUpNextRow: Bool
    /// Desligado quando a descrição fica ao lado dos comentários (janelas muito largas)
    var showDescription = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(video.title.isEmpty ? "A carregar o título do vídeo" : video.title)
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.5)
                .lineLimit(2)
                .redacted(reason: video.title.isEmpty ? .placeholder : [])
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 12) {
                ChannelChip(video: video)
                AccountButtons.Subscribe(model: browser.actions, videoId: video.id)
                if !video.meta.isEmpty, browser.comments.info.views.isEmpty {
                    Text(video.meta)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 16)
                ActionCapsule(actions: browser.actions, video: video)
            }

            if showDescription { DescriptionCard(model: browser.comments) }

            if showUpNextRow && !upNext.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("A seguir").font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    ArrowScrollRow(count: upNext.count, spacing: 16, horizontalPadding: 0, verticalPadding: 8, arrowBottomPadding: 60) { i in
                        VideoCard(video: upNext[i], width: 220)
                    }
                }
                .padding(.top, 8)
            }
        }
        .padding(.top, 16)
    }
}

@MainActor
private final class ChipMenuState: ObservableObject { @Published var open = false }

/// Avatar + nome do canal; leva à página nativa do canal.
private struct ChannelChip: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    @StateObject private var hover = HoverState()
    @StateObject private var chip = ChipMenuState()

    /// Colaborações deste vídeo (vêm da página do vídeo)
    private var collaborators: [Collaborator] {
        browser.comments.info.videoId == video.id ? browser.comments.info.collaborators : []
    }

    var body: some View {
        if collaborators.count > 1 {
            // vários artistas: lista com cada um, para abrir o perfil que se quer.
            // (Um Menu do macOS achata o conteúdo do botão: a foto ficava quadrada e o nome só com a inicial.)
            Button { chip.open.toggle() } label: {
                collabLabel
                    .padding(.vertical, 4)
                    .padding(.leading, 4)
                    .padding(.trailing, 12)
                    .background(.primary.opacity(hover.on || chip.open ? 0.08 : 0), in: Capsule())
            }
            .buttonStyle(.plain)
            .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
            .help("Ver os canais dos artistas")
            .popover(isPresented: $chip.open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Canais").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.bottom, 4)
                    ForEach(collaborators, id: \.path) { c in
                        Button {
                            chip.open = false
                            browser.openChannel(c.path, name: c.name)
                        } label: {
                            HStack(spacing: 10) {
                                ChannelAvatar(url: c.avatar, name: c.name, size: AvatarSize.card)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(c.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                    if !c.subtitle.isEmpty {
                                        Text(c.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 12)
                                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .frame(minWidth: 260)
            }
        } else {
            single
        }
    }

    /// Fotos dos artistas sobrepostas (até 3) + nomes
    private var collabLabel: some View {
        HStack(spacing: 8) {
            HStack(spacing: -14) {
                ForEach(Array(collaborators.prefix(3).enumerated()), id: \.element.path) { i, c in
                    ChannelAvatar(url: c.avatar ?? (i == 0 ? video.avatar : nil), name: c.name, size: AvatarSize.header)
                        .overlay(Circle().stroke(Color.appBackground, lineWidth: 2.5))
                        .zIndex(Double(3 - i))
                }
            }
            Text(collaborators.map(\.name).joined(separator: ", "))
                .font(.system(size: 15, weight: .semibold)).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        }
    }

    private var single: some View {
        Button {
            if let p = video.channelPath { browser.openChannel(p, name: video.channel) }
        } label: {
            HStack(spacing: 8) {
                ChannelAvatar(url: video.avatar, name: video.channel, size: AvatarSize.header)
                    .redacted(reason: video.channel.isEmpty ? .placeholder : [])
                VStack(alignment: .leading, spacing: 1) {
                    Text(video.channel.isEmpty ? "Canal" : video.channel)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                        .redacted(reason: video.channel.isEmpty ? .placeholder : [])
                    // subscritores por baixo do nome, como no YouTube
                    let subs = browser.comments.info.videoId == video.id ? browser.comments.info.ownerSubs : ""
                    if !subs.isEmpty {
                        Text(subs).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if video.channelPath != nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .padding(.leading, 4)
            .padding(.trailing, 12)
            .background(.primary.opacity(hover.on && video.channelPath != nil ? 0.08 : 0), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(video.channelPath == nil)
        .onHover { h in withAnimation(.smooth(duration: 0.15)) { hover.on = h } }
        .help("Ver o canal")
    }
}
