import AppKit
import SwiftUI

// MARK: - Destaque

struct HeroCarousel: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var home: HomeModel
    /// Altura da janela: o destaque ocupa cerca de 60% dela (entre um mínimo e o tamanho cheio)
    var windowHeight: CGFloat = 880
    @Environment(\.colorScheme) private var scheme
    /// No claro o destaque é um cartão com margens; no escuro ocupa a largura toda (app TV).
    private var card: Bool { scheme == .light }

    static func height(for window: CGFloat, card: Bool) -> CGFloat {
        let full: CGFloat = card ? 480 : 560
        return min(full, max(card ? 240 : 280, window * (card ? 0.52 : 0.6)))
    }
    private var heroHeight: CGFloat { Self.height(for: windowHeight, card: card) }
    /// Destaque baixo (janelas pequenas): letra e margens mais pequenas
    private var compact: Bool { heroHeight < 420 }

    var body: some View {
        GeometryReader { geo in
            let video = home.currentHero
            ZStack(alignment: .bottomLeading) {
                if let video {
                    RemoteImage(urls: [video.heroImage, video.heroFallback], maxPixel: 1920)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .id(video.id)
                        .transition(.opacity)
                }
                // legibilidade: escurece por baixo e à esquerda, onde está o texto
                LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.9), .black],
                               startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .leading, endPoint: .center)

                if let video {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(video.channel.uppercased())
                            .font(.system(size: 13, weight: .semibold))
                            .tracking(1)
                            .foregroundStyle(.white.opacity(0.75))
                        Text(video.title)
                            .font(.system(size: compact ? 24 : 34, weight: .bold))
                            .tracking(compact ? -0.4 : -0.7)
                            .lineLimit(2)
                            .foregroundStyle(.white)
                            .frame(maxWidth: 640, alignment: .leading)
                        if !video.meta.isEmpty || video.badge != nil {
                            Text([video.badge, video.meta.isEmpty ? nil : video.meta].compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 15))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        Button {
                            browser.open(video)
                        } label: {
                            Label("Ver", systemImage: "play.fill")
                        }
                        .buttonStyle(PlayButtonStyle())
                        .keyboardShortcut(.defaultAction)
                        .padding(.top, 8)
                    }
                    .id("t-" + video.id)
                    .transition(.opacity.combined(with: .offset(y: 8)))
                    .padding(.leading, compact ? 24 : 40)
                    .padding(.bottom, compact ? 20 : 40)
                }

                // indicador de página + setas + pausa (só com mais de um destaque)
                if home.hero.count > 1 {
                HStack(spacing: 16) {
                    Spacer()
                    Button { home.userPaused.toggle() } label: {
                        Image(systemName: home.userPaused || home.autoPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(HeroArrowStyle())
                    .help(home.userPaused || home.autoPaused ? "Retomar a passagem automática" : "Pausar a passagem automática")
                    .accessibilityLabel(home.userPaused || home.autoPaused ? "Retomar destaques" : "Pausar destaques")
                    Button { home.showHero(home.heroIndex - 1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(HeroArrowStyle())
                        .help("Anterior")
                        .accessibilityLabel("Destaque anterior")
                    HStack(spacing: 8) {
                        ForEach(home.hero.indices, id: \.self) { i in
                            Capsule()
                                .fill(.white.opacity(i == home.heroIndex ? 1 : 0.35))
                                .frame(width: i == home.heroIndex ? 20 : 8, height: 8)
                                .onTapGesture { home.showHero(i) }
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Destaque \(home.heroIndex + 1) de \(home.hero.count)")
                    Button { home.showHero(home.heroIndex + 1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(HeroArrowStyle())
                        .help("Seguinte")
                        .accessibilityLabel("Destaque seguinte")
                }
                .padding(.trailing, compact ? 24 : 40)
                .padding(.bottom, compact ? 24 : 44)
                .animation(.smooth(duration: 0.3), value: home.heroIndex)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { if let video { browser.open(video) } }
        }
        .frame(height: heroHeight)
        .animation(.smooth(duration: 0.2), value: compact)
        .overlay {
            if home.hero.contains(where: { $0.id == browser.keySelection }) {
                RoundedRectangle(cornerRadius: card ? 20 : 0).stroke(Color.accentColor, lineWidth: 4)
            }
        }
        .clipShape(.rect(cornerRadius: card ? 20 : 0))
        .shadow(color: .black.opacity(card ? 0.18 : 0), radius: 24, y: 12)
        .padding(.horizontal, card ? 24 : 0)
        .padding(.top, card ? 64 : 0)
        .onHover { home.heroPaused = $0 }
    }
}

/// Botão principal do destaque: cápsula branca com texto preto (como na app TV),
/// igual com a janela ativa ou inativa.
struct PlayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(.white.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

struct HeroArrowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(.white.opacity(configuration.isPressed ? 0.3 : 0.15), in: Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Esqueletos de carregamento

struct HeroPlaceholder: View {
    var height: CGFloat = 560
    var body: some View {
        Rectangle().fill(.primary.opacity(0.04)).frame(height: height)
    }
}
