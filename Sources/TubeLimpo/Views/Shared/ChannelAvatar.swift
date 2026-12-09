import SwiftUI

/// Foto de um canal (ou de quem comenta), sempre redonda e nítida.
/// Pede ao YouTube a foto no tamanho certo para o ecrã Retina (o YouTube costuma dar 68–88 px),
/// e enquanto carrega, ou se não houver foto, mostra a inicial num círculo com a cor do canal.
struct ChannelAvatar: View {
    let url: URL?
    let name: String
    let size: CGFloat
    /// Sem foto mas com o canal: vai buscá-la (AvatarResolver)
    var channelPath: String? = nil
    @StateObject private var model = RemoteImageModel()

    var body: some View {
        ZStack {
            placeholder
            if let img = model.image {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))   // fotos escuras não se perdem no fundo
        .accessibilityHidden(true)
        .onAppear(perform: load)
        .onChange(of: url) { load() }
        .onChange(of: channelPath) { load() }
    }

    private var placeholder: some View {
        let initial = name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? ""
        return ZStack {
            Circle().fill(LinearGradient(colors: [color, color.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(initial)
                .font(.system(size: size * 0.44, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .opacity(initial.isEmpty ? 0.35 : 1)
    }

    /// A mesma cor para o mesmo canal, sempre (hash estável, não o de Swift que muda a cada arranque)
    private var color: Color {
        let palette: [Color] = [.indigo, .pink, .teal, .orange, .purple, .blue, .green, .red, .mint, .brown]
        let h = name.unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
        return palette[Int(h % UInt32(palette.count))]
    }

    private func load() {
        // sem foto: limpar a anterior (a vista pode ser reaproveitada noutro vídeo/canal)
        guard let url else {
            model.clear()
            guard !name.isEmpty else { return }
            let px = Int(size * 2), name = name, path = channelPath, model = model
            Task {
                // a foto deste canal pode chegar daqui a pouco (outra secção da página ainda a carregar)
                for wait in [0.0, 1.5, 4.0] {
                    if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                    if model.image != nil { return }
                    if let m = AvatarMemory.shared.avatar(for: name) {
                        TestMode.log("FOTO memória após \(wait) s")
                        model.load([Self.sized(m, pixels: px), m], maxPixel: px); return
                    }
                }
                // sem nada: procurar o canal (só com o endereço dele, para não trazer a foto de outro)
                if path == nil { TestMode.log("FOTO sem canal nem memória") }
                guard let path, model.image == nil,
                      let found = await AvatarResolver.shared.avatar(channelPath: path, name: name) else { return }
                model.load([Self.sized(found, pixels: px), found], maxPixel: px)
            }
            return
        }
        let px = Int(size * 2)   // Retina
        model.load([Self.sized(url, pixels: px), url], maxPixel: px)
    }

    /// As fotos de canal (yt3.ggpht.com / googleusercontent.com) escolhem o tamanho no fim do link ("=s88-c-k-…")
    /// e as fotos de conta Google no caminho (".../s48-c/photo.jpg").
    /// Troca-se pelo tamanho pedido (arredondado para cima a um tamanho comum, para aproveitar a cache).
    nonisolated static func sized(_ url: URL, pixels: Int) -> URL {
        let host = url.host ?? ""
        guard host.hasSuffix("ggpht.com") || host.hasSuffix("googleusercontent.com") else { return url }
        let steps = [48, 88, 176, 240, 400, 800]
        let s = steps.first { $0 >= pixels } ?? 800
        let str = url.absoluteString
        if let r = str.range(of: #"=s\d+"#, options: .regularExpression) {
            return URL(string: str.replacingCharacters(in: r, with: "=s\(s)")) ?? url
        }
        if let r = str.range(of: #"/s\d+(-c)?/"#, options: .regularExpression) {
            return URL(string: str.replacingCharacters(in: r, with: "/s\(s)-c/")) ?? url
        }
        return url
    }
}
