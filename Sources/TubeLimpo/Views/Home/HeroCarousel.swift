import AppKit
import SwiftUI

// MARK: - Destaque

struct HeroCarousel: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var home: HomeModel
    var style = HeroStyle.compact
    /// Altura da janela: o destaque ocupa uma parte dela (ver HeroStyle)
    var windowHeight: CGFloat = 880
    @Environment(\.colorScheme) private var scheme
    /// No claro o destaque é um cartão com margens; no escuro ocupa a largura toda (app TV).
    private var card: Bool { scheme == .light }

    private var heroHeight: CGFloat { style.height(window: windowHeight, card: card) }
    /// Destaque baixo (janelas pequenas): letra e margens mais pequenas
    private var compact: Bool { heroHeight < 340 }
    /// Altura intermédia: entre a letra pequena e a do destaque grande
    private var medium: Bool { !compact && heroHeight < 470 }
    private var titleSize: CGFloat { compact ? 24 : medium ? 30 : 34 }
    private var margin: CGFloat { compact ? 24 : medium ? 32 : 40 }

    var body: some View {
        GeometryReader { geo in
            let video = home.currentHero
            ZStack(alignment: .bottomLeading) {
                if let video, style == .compact {
                    WideHeroImage(video: video, size: geo.size)
                        .id(video.id)
                        .transition(.opacity)
                } else if let video {
                    RemoteImage(urls: [video.heroImage, video.heroFallback], maxPixel: 1920)
                        .modifier(SlowZoom())
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .id(video.id)
                        .transition(.opacity)
                }
                // legibilidade: escurece por baixo e à esquerda, onde está o texto
                // degradê com várias paragens (curva suave): o texto lê-se sempre, sem uma "faixa" escura visível
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.45), location: 0),
                    .init(color: .black.opacity(0.12), location: 0.16),
                    .init(color: .clear, location: 0.32),
                    .init(color: .black.opacity(0.08), location: 0.48),
                    .init(color: .black.opacity(0.38), location: 0.62),
                    .init(color: .black.opacity(0.74), location: 0.82),
                    .init(color: .black.opacity(card ? 0.85 : 0.96), location: 1),
                ], startPoint: .top, endPoint: .bottom)
                // mais forte do lado do texto: em miniaturas claras ou cheias de letras o título perdia-se
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.72), location: 0),
                    .init(color: .black.opacity(0.45), location: 0.25),
                    .init(color: .black.opacity(0.16), location: 0.45),
                    .init(color: .clear, location: 0.62),
                ], startPoint: .leading, endPoint: .trailing)

                if let video {
                    VStack(alignment: .leading, spacing: 12) {
                        // canal: foto + nome, por cima do título
                        HStack(spacing: 8) {
                            ChannelAvatar(url: video.avatar, name: video.channel, size: AvatarSize.row)
                            Text(video.channel)
                                .font(.system(size: compact ? 13 : 14, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1)
                        }
                        .shadow(color: .black.opacity(0.3), radius: 6)
                        Text(video.title)
                            .font(.system(size: titleSize, weight: .bold))
                            .tracking(-titleSize / 50)
                            .lineLimit(2)
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.45), radius: 12, y: 2)
                            .frame(maxWidth: medium ? 580 : 640, alignment: .leading)
                        if !video.meta.isEmpty || video.badge != nil {
                            Text([video.badge, video.meta.isEmpty ? nil : video.meta].compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 15))
                                .foregroundStyle(.white.opacity(0.85))
                                .shadow(color: .black.opacity(0.3), radius: 6)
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
                    .padding(.leading, margin)
                    .padding(.bottom, compact ? 20 : margin)
                }

                // indicador de página + setas + pausa (só com mais de um destaque)
                if home.hero.count > 1 {
                HStack(spacing: 16) {
                    Spacer()
                    Button { home.userPaused.toggle() } label: {
                        Image(systemName: home.userPaused || home.autoPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(HeroArrowStyle())
                    .help(home.userPaused || home.autoPaused ? L("Retomar a passagem automática") : L("Pausar a passagem automática"))
                    .accessibilityLabel(home.userPaused || home.autoPaused ? L("Retomar destaques") : L("Pausar destaques"))
                    Button { home.showHero(home.heroIndex - 1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(HeroArrowStyle())
                        .help("Anterior")
                        .accessibilityLabel("Destaque anterior")
                    // pontos discretos: pequenos, o atual um pouco mais largo
                    HStack(spacing: 5) {
                        ForEach(home.hero.indices, id: \.self) { i in
                            Capsule()
                                .fill(.white.opacity(i == home.heroIndex ? 0.9 : 0.3))
                                .frame(width: i == home.heroIndex ? 16 : 6, height: 6)
                                .padding(.vertical, 6)          // área de clique maior que o ponto
                                .contentShape(Rectangle())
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
                .padding(.trailing, margin)
                .padding(.bottom, margin + (compact ? 0 : 4))
                .animation(.smooth(duration: 0.3), value: home.heroIndex)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { if let video { browser.open(video) } }
        }
        .frame(height: heroHeight)
        .animation(.smooth(duration: 0.2), value: titleSize)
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

/// Destaque baixo: a imagem inteira à direita e as cores dela, desfocadas, por trás do texto.
/// (Esticada à largura toda, numa faixa tão baixa só se via uma tira do meio da miniatura.)
private struct WideHeroImage: View {
    let video: Video
    let size: CGSize
    @StateObject private var soft = SoftImage()

    var body: some View {
        ZStack(alignment: .trailing) {
            Color.black
            if let img = soft.image {
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .opacity(0.6)
                    .transition(.opacity)
            }
            RemoteImage(urls: [video.heroImage, video.heroFallback], maxPixel: 1280)
                .modifier(SlowZoom())
                .frame(width: min(size.width, size.height * 16 / 9), height: size.height)
                .clipped()
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.35), location: 0.14),
                    .init(color: .black, location: 0.36),
                ], startPoint: .leading, endPoint: .trailing))
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .task { await soft.load(video) }
    }
}

/// Miniatura desfocada uma só vez, já pequena: mais leve do que um desfoque ao vivo na faixa toda (também no modo sofá)
@MainActor
final class SoftImage: ObservableObject {
    @Published var image: NSImage?
    private static let context = CIContext()   // criar um por imagem custava mais do que o desfoque

    func load(_ video: Video, sigma: Double = 5) async {
        for url in video.thumbnailURLs {
            guard let img = await ImageLoader.shared.image(url, maxPixel: 64) else { continue }
            guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let source = CIImage(cgImage: cg)
            let blurred = source.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: source.extent)
            guard let out = Self.context.createCGImage(blurred, from: source.extent) else { return }
            withAnimation(.easeOut(duration: 0.2)) { image = NSImage(cgImage: out, size: img.size) }
            return
        }
    }
}

/// Botão principal do destaque: cápsula branca com texto preto (como na app TV),
/// igual com a janela ativa ou inativa.
struct PlayButtonStyle: ButtonStyle {
    var scale: CGFloat = 1   // maior no modo sofá
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15 * scale, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 24 * scale)
            .padding(.vertical, 12 * scale)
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
            .frame(width: 30, height: 30)
            .background(.white.opacity(configuration.isPressed ? 0.28 : 0.12), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.smooth(duration: 0.15), value: configuration.isPressed)
    }
}

/// A imagem do destaque aproxima-se muito devagar enquanto está à vista (como na app TV).
/// Recomeça a cada destaque (a vista é recriada com .id) e fica parada com "Reduzir movimento".
private final class ZoomState: ObservableObject { @Published var on = false }

struct SlowZoom: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var state = ZoomState()

    func body(content: Content) -> some View {
        content
            .scaleEffect(state.on ? 1.07 : 1, anchor: .center)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 12)) { state.on = true }
            }
    }
}

// MARK: - Esqueletos de carregamento

struct HeroPlaceholder: View {
    var height: CGFloat = 560
    var body: some View {
        Rectangle().fill(.primary.opacity(0.05)).frame(height: height).shimmer()
    }
}
