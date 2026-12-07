import SwiftUI
/// Cabeçalho de canal: banner com degradê, avatar, nome, subscritores e ações.
struct ChannelHeader: View {
    @EnvironmentObject var browser: Browser
    let info: ChannelInfo?
    let fallbackTitle: String
    let path: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // banner: largo, com cantos suaves e a desvanecer para o fundo da página;
            // sem banner, a foto do canal desfocada faz de fundo (fica com as cores do canal)
            ZStack {
                if let banner = info?.banner {
                    Color.clear
                        .overlay { RemoteImage(urls: [banner], maxPixel: 2048) }
                } else {
                    ChannelAvatar(url: info?.avatar, name: info?.title ?? fallbackTitle, size: 160)
                        .scaleEffect(6)
                        .blur(radius: 60)
                        .opacity(0.55)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: info?.banner == nil ? 150 : 220)
            .clipped()
            .overlay {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.35),
                    .init(color: Color.appBackground.opacity(0.55), location: 0.75),
                    .init(color: Color.appBackground, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
            .clipShape(.rect(cornerRadius: 20))
            .padding(.horizontal, 24)

            HStack(alignment: .bottom, spacing: 20) {
                ChannelAvatar(url: info?.avatar, name: info?.title ?? fallbackTitle, size: 112)
                    .overlay(Circle().strokeBorder(Color.appBackground, lineWidth: 4))
                    .shadow(color: .black.opacity(0.25), radius: 16, y: 6)

                VStack(alignment: .leading, spacing: 6) {
                    Text(info?.title ?? fallbackTitle)
                        .font(.system(size: 32, weight: .bold))
                        .tracking(-0.8)
                        .lineLimit(1)
                    if let sub = info?.subtitle, !sub.isEmpty {
                        Text(sub).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(.bottom, 10)
                Spacer()
                Button("Página completa", systemImage: "arrow.up.right.square") { browser.openWebPath(path) }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .padding(.bottom, 14)
                    .help("Abre o canal no YouTube, com separadores, comunidade e o botão Subscrever. Usa mais memória.")
            }
            .padding(.horizontal, 48)
            .padding(.top, info?.banner == nil ? -90 : -64)   // a foto sobe para cima do banner

            if let about = info?.about, !about.isEmpty {
                Text(about)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: 720, alignment: .leading)
                    .padding(.horizontal, 48)
                    .padding(.top, 14)
            }

            Text("Vídeos")
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.4)
                .padding(.horizontal, 40)
                .padding(.top, 24)
        }
    }
}
