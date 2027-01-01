import SwiftUI

/// Legendas, com uma amostra que muda logo com o tamanho e o fundo escolhidos.
struct CaptionSettings: View {
    @AppStorage(Pref.captionsDefault, store: TestMode.defaults) private var captions = "youtube"
    @AppStorage(Pref.captionSize, store: TestMode.defaults) private var size = 0
    @AppStorage(Pref.captionBackground, store: TestMode.defaults) private var background = "youtube"

    var body: some View {
        Section {
            CaptionSample(size: CaptionStyle.Size(rawValue: size) ?? .normal,
                          background: CaptionStyle.Background(rawValue: background) ?? .youtube)
        }
        Section {
            Picker("Legendas", selection: $captions) {
                Text("Como no YouTube").tag("youtube")
                Text("Desligadas por omissão").tag("off")
            }
            Picker("Tamanho das legendas", selection: $size) {
                ForEach(CaptionStyle.Size.allCases, id: \.rawValue) { Text(L($0.title)).tag($0.rawValue) }
            }
            Picker("Fundo das legendas", selection: $background) {
                ForEach(CaptionStyle.Background.allCases, id: \.rawValue) { Text(L($0.title)).tag($0.rawValue) }
            }
        }
    }
}

private struct CaptionSample: View {
    let size: CaptionStyle.Size
    let background: CaptionStyle.Background

    private static let backdrop = LinearGradient(colors: [Color(red: 0.36, green: 0.47, blue: 0.56), Color(red: 0.16, green: 0.2, blue: 0.26)],
                                         startPoint: .top, endPoint: .bottom)

    /// O leitor do YouTube aumenta 25% por cada passo
    private var fontSize: CGFloat { 15 * (1 + 0.25 * CGFloat(size.rawValue)) }

    var body: some View {
        Text("As legendas ficam assim")
            .font(.system(size: fontSize))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(background == .none ? 0.9 : 0), radius: 2)
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.black.opacity(background == .none ? 0 : background == .solid ? 1 : 0.75))
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity).frame(height: 150, alignment: .bottom)
            .background(Self.backdrop)
            .clipShape(.rect(cornerRadius: 10))
            .padding(-10)      // a imagem enche o cartão, sem moldura à volta
            .animation(.smooth(duration: 0.2), value: size)
            .accessibilityHidden(true)      // é só uma imagem do que os dois menus já dizem
    }
}
