import SwiftUI
/// Cabeçalho de canal: banner com degradê, avatar, nome, subscritores e ações.
struct ChannelHeader: View {
    @EnvironmentObject var browser: Browser
    let info: ChannelInfo?
    let fallbackTitle: String
    let path: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                if let banner = info?.banner {
                    Color.clear
                        .frame(maxWidth: .infinity)
                        .frame(height: 200)
                        .overlay { RemoteImage(urls: [banner], maxPixel: 2048) }
                        .clipShape(.rect(cornerRadius: 16))
                        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom)
                            .clipShape(.rect(cornerRadius: 16)))
                }
            }
            .padding(.horizontal, 40)
            .padding(.bottom, info?.banner == nil ? 40 : 0) // sem banner: espaço para o avatar

            HStack(alignment: .center, spacing: 16) {
                Group {
                    if let avatar = info?.avatar {
                        RemoteImage(urls: [avatar], maxPixel: 240)
                    } else {
                        Circle().fill(.primary.opacity(0.08))
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.appBackground, lineWidth: 4))
                .offset(y: -32)
                .padding(.bottom, -32)

                VStack(alignment: .leading, spacing: 4) {
                    Text(info?.title ?? fallbackTitle)
                        .font(.system(size: 28, weight: .bold))
                        .tracking(-0.6)
                        .lineLimit(1)
                    if let sub = info?.subtitle, !sub.isEmpty {
                        Text(sub).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                Button("Página completa", systemImage: "arrow.up.right.square") { browser.openWebPath(path) }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .help("Abre o canal no YouTube, com separadores, comunidade e o botão Subscrever. Usa mais memória.")
            }
            .padding(.horizontal, 56)
            .padding(.top, 12)

            if let about = info?.about, !about.isEmpty {
                Text(about)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: 720, alignment: .leading)
                    .padding(.horizontal, 56)
                    .padding(.top, 12)
            }

            Text("Vídeos")
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.4)
                .padding(.horizontal, 40)
                .padding(.top, 24)
        }
    }
}
