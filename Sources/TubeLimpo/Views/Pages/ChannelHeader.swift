import AppKit
import SwiftUI
/// Cabeçalho de canal: banner com degradê, avatar, nome, subscritores e ações.
struct ChannelHeader: View {
    @EnvironmentObject var browser: Browser
    let info: ChannelInfo?
    let fallbackTitle: String
    let path: String
    /// Com separadores (Início, Vídeos…) não há título "Vídeos" por baixo do cabeçalho
    var showsTabs = false
    /// Ainda à espera do YouTube: formas cinzentas no lugar da capa e do nome
    var loading = false
    /// O nome já se sabe (veio do cartão onde se carregou)
    var nameKnown = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // banner: largo, com cantos suaves e a desvanecer para o fundo da página;
            // sem banner, a foto do canal desfocada faz de fundo (fica com as cores do canal)
            ZStack {
                if let banner = info?.banner {
                    Color.clear
                        .overlay { RemoteImage(urls: [banner], maxPixel: 2048) }
                } else if loading {
                    Rectangle().fill(.primary.opacity(0.08)).shimmer()
                } else {
                    ChannelAvatar(url: info?.avatar, name: info?.title ?? fallbackTitle, size: 160)
                        .scaleEffect(6)
                        .blur(radius: 60)
                        .opacity(0.55)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 220)   // com ou sem capa: a página não salta quando se fica a saber
            .clipped()
            .overlay {
                LinearGradient(stops: [
                    // o nome começa a ~80 % da altura: aí a capa já quase não se vê (as letras da capa misturavam-se com ele)
                    .init(color: .clear, location: 0.3),
                    .init(color: Color.appBackground.opacity(0.6), location: 0.62),
                    .init(color: Color.appBackground.opacity(0.94), location: 0.78),
                    .init(color: Color.appBackground, location: 0.92),
                ], startPoint: .top, endPoint: .bottom)
            }
            .clipShape(.rect(cornerRadius: 20))
            .padding(.horizontal, 24)

            HStack(alignment: .bottom, spacing: 20) {
                Group {
                    if loading, !nameKnown {
                        Circle().fill(.primary.opacity(0.12)).background(Color.appBackground, in: Circle()).frame(width: 112, height: 112)
                    } else {
                        ChannelAvatar(url: info?.avatar, name: info?.title ?? fallbackTitle, size: 112)
                    }
                }
                    .overlay(Circle().strokeBorder(Color.appBackground, lineWidth: 4))
                    .shadow(color: .black.opacity(0.25), radius: 16, y: 6)

                VStack(alignment: .leading, spacing: 6) {
                    if loading, !nameKnown {
                        RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(0.1)).frame(width: 240, height: 30).padding(.vertical, 4).shimmer()
                    } else {
                        Text(info?.title ?? fallbackTitle)
                            .font(.system(size: 32, weight: .bold))
                            .tracking(-0.8)
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                    }
                    if loading {   // a linha dos subscritores e a da descrição
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.07)).frame(width: 220, height: 13).padding(.vertical, 2).shimmer()
                        RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.05)).frame(width: 320, height: 12).padding(.vertical, 2).shimmer()
                    }
                    if let sub = info?.subtitle, !sub.isEmpty {
                        // em janelas estreitas tira o @nome, para os subscritores e os vídeos não ficarem cortados
                        ViewThatFits(in: .horizontal) {
                            Text(sub).lineLimit(1)
                            Text(sub.components(separatedBy: " · ").filter { !$0.hasPrefix("@") }.joined(separator: " · ")).lineLimit(1)
                        }.font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    // a descrição por baixo do nome, como no site (estava solta debaixo da foto)
                    if let about = info?.about, !about.isEmpty { ChannelAbout(text: about) }
                }
                .padding(.bottom, 10)
                Spacer()
                HStack(spacing: 10) {
                    if let info, info.channelId != nil, info.subscribed != nil, browser.home.loggedIn {
                        ChannelSubscribeButton(info: info, path: path)
                    }
                    Button { browser.openWebPath(path) } label: { Image(systemName: "arrow.up.right.square") }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.circle)
                        .controlSize(.large)
                        .help("Página completa do canal no YouTube (separadores, comunidade). Usa mais memória.")
                        .accessibilityLabel("Página completa")
                }
                .padding(.bottom, 14)
            }
            .padding(.horizontal, 40)   // a mesma margem dos separadores e das filas por baixo
            .padding(.top, -64)   // a foto sobe para cima do banner

            if !showsTabs {
                Text("Vídeos")
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.4)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 40)
                    .padding(.top, 24)
            }
        }
    }
}

/// Subscrever / Subscrito na página do canal. Muda já no ecrã e confirma com o YouTube;
/// se falhar volta atrás. Cancelar pede confirmação, como no YouTube.
@MainActor
private final class SubscribeState: ObservableObject {
    @Published var subscribed: Bool?
    @Published var busy = false
}

private struct ChannelSubscribeButton: View {
    @EnvironmentObject var browser: Browser
    let info: ChannelInfo
    let path: String
    @StateObject private var state = SubscribeState()

    private var on: Bool { state.subscribed ?? info.subscribed ?? false }

    var body: some View {
        Group {
            if on {
                Button { toggle() } label: { Label("Subscrito", systemImage: "bell.fill") }
                    .buttonStyle(.bordered)
                    .help("Cancelar a subscrição")
            } else {
                Button { toggle() } label: {
                    Text("Subscrever")
                        .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                        .padding(.horizontal, 18)
                        .frame(height: 32)
                        .background(Color(nsColor: .labelColor), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(CardPressStyle())
                .help("Subscrever este canal")
            }
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        .fontWeight(.semibold)
        .disabled(state.busy)
        .animation(.snappy, value: on)
        .onChange(of: info.channelId) { state.subscribed = nil }   // outro canal na mesma vista
    }

    private func toggle() {
        let was = on
        if was {
            let alert = NSAlert()
            alert.messageText = L("Cancelar a subscrição de %@?", info.title)
            alert.addButton(withTitle: L("Cancelar subscrição"))
            alert.addButton(withTitle: L("Manter"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        state.busy = true
        state.subscribed = !was
        let store = browser.webView.configuration.websiteDataStore
        Task {
            let ok = await AccountAPI.setSubscribed(!was, channel: info, store: store)
            state.busy = false
            if ok {
                browser.showToast(was ? L("Subscrição cancelada") : L("Subscrito"))
                browser.pages.invalidate(.subscriptions)
                browser.pages.invalidate(.channel(path: path, name: info.title))   // voltar aqui lê o estado novo
            } else {
                state.subscribed = was
                browser.showToast(L("Não foi possível mudar a subscrição"))
            }
        }
    }
}

/// Descrição do canal numa linha, com "mais" para a ler toda
private struct ChannelAbout: View {
    /// Altura da janela: ~55 letras por linha de 380 pt, 19 pt por linha, no máximo 420
    static func popoverHeight(_ text: String) -> CGFloat {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .reduce(0) { $0 + max(1, Int(ceil(Double($1.count) / 55))) }
        return min(420, CGFloat(lines) * 19 + 44)
    }

    let text: String
    @StateObject private var popover = AboutPopoverState()
    @StateObject private var hover = HoverState()

    var body: some View {
        Button { popover.open = true } label: {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(text.replacingOccurrences(of: "\n", with: " "))
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                Text("mais")
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 13))
            .frame(maxWidth: 560, alignment: .leading)
            .opacity(hover.on ? 0.75 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in hover.on = h }
        .help("Ler a descrição do canal")
        .popover(isPresented: $popover.open, arrowEdge: .bottom) {
            // altura calculada (uma área de deslocamento "à medida" podia abrir vazia);
            // as descrições compridas ou com muitas linhas deslizam em vez de ficarem cortadas
            ScrollView {
                Text(text)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .frame(width: 420, height: Self.popoverHeight(text))
        }
    }
}

@MainActor
private final class AboutPopoverState: ObservableObject { @Published var open = false }
