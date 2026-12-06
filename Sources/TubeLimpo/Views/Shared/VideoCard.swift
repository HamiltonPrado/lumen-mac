import AppKit
import SwiftUI

struct VideoCard: View {
    @EnvironmentObject var browser: Browser
    let video: Video
    /// nil = ocupa a largura da coluna da grelha
    let width: CGFloat?
    @StateObject private var hover = HoverState()

    var body: some View {
        Button { browser.open(video) } label: {
            VStack(alignment: .leading, spacing: 12) {
                thumbnail
                HStack(alignment: .top, spacing: 8) {
                    if let avatar = video.avatar {
                        RemoteImage(urls: [avatar], maxPixel: 64)
                            .frame(width: 28, height: 28)
                            .clipShape(Circle())
                            .modifier(OpensChannel(video: video))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(video.title)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(2, reservesSpace: true)
                            .foregroundStyle(.primary)
                        if !video.channel.isEmpty {
                            Text(video.channel)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .modifier(OpensChannel(video: video))
                        }
                        if !video.meta.isEmpty {
                            Text(video.meta)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    VideoMoreButton(video: video, visible: hover.on)
                        .padding(.top, -4)
                }
            }
            .frame(width: width, alignment: .leading)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .onHover { h in withAnimation(.smooth(duration: 0.3)) { hover.on = h } }
        .contextMenu { VideoMenuItems(video: video) }
        .help(video.title)
    }

    private var thumbnail: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(width: width)
            .overlay {
                RemoteImage(urls: [video.thumbnail ?? Video.fallbackThumb(video.id)], maxPixel: Int((width ?? 360) * 2))
            }
            .overlay(alignment: .bottomTrailing) {
                if let badge = video.badge {
                    Text(badge == "EM DIRETO" ? L("EM DIRETO") : badge)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(badge == "EM DIRETO" ? Color.red : Color.black.opacity(0.7),
                                    in: .rect(cornerRadius: 6))
                        .padding(8)
                }
            }
            .overlay(alignment: .bottom) {
                if let p = video.progress ?? ResumeStore.fraction(video.id), p > 0.01 {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.3))
                            Capsule().fill(.white).frame(width: g.size.width * min(p, 1))
                        }
                    }
                    .frame(height: 4)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: keySelected ? 3 : 0))
            .shadow(color: .black.opacity(hover.on || keySelected ? 0.55 : 0), radius: 20, y: 12)
            .scaleEffect(hover.on || keySelected ? 1.04 : 1, anchor: .center)
            .animation(.smooth(duration: 0.15), value: keySelected)
    }

    /// Escolhido com as setas do teclado
    private var keySelected: Bool { browser.keySelection == video.id }
}

// MARK: - Cartão de vídeo

final class HoverState: ObservableObject { @Published var on = false }

struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

/// Clicar no avatar ou no nome do canal abre a página do canal (em vez do vídeo).
/// Gesto com prioridade: o cartão inteiro é um botão que abre o vídeo.
struct OpensChannel: ViewModifier {
    @EnvironmentObject var browser: Browser
    let video: Video
    @StateObject private var hover = HoverState()

    func body(content: Content) -> some View {
        if let path = video.channelPath {
            content
                .underline(hover.on, color: .secondary)
                .onHover { hover.on = $0 }
                .pointerStyle(.link)
                .highPriorityGesture(TapGesture().onEnded { browser.openChannel(path, name: video.channel) })
                .help("Ver o canal \(video.channel)")
                .accessibilityAction(named: "Ver o canal") { browser.openChannel(path, name: video.channel) }
        } else {
            content
        }
    }
}
