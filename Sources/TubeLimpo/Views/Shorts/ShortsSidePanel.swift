import SwiftUI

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
