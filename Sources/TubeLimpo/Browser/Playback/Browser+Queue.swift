import SwiftUI

/// A fila desta pessoa ("Tocar a seguir" / "Adicionar à fila").
extension Browser {
    /// Põe o vídeo logo a seguir ao atual (sem vídeo a tocar, abre-o já).
    func playNextInQueue(_ v: Video) {
        guard lightVideo != nil || castVideo != nil else { open(v); return }
        guard v.id != lightVideo?.id else { return }
        withAnimation(.smooth(duration: 0.25)) {
            userQueue.removeAll { $0.id == v.id }
            userQueue.insert(v, at: 0)
        }
        showToast(L("Vai tocar a seguir"))
    }

    /// Junta o vídeo ao fim da fila (sem vídeo a tocar nem fila à espera, abre-o já).
    func addToQueue(_ v: Video) {
        guard lightVideo != nil || castVideo != nil || !userQueue.isEmpty else { open(v); return }
        guard v.id != lightVideo?.id, !userQueue.contains(where: { $0.id == v.id }) else { showToast(L("Já está na fila")); return }
        withAnimation(.smooth(duration: 0.25)) { userQueue.append(v) }
        showToast(userQueue.count == 1 ? L("Adicionado à fila") : L("Adicionado à fila (%lld)", userQueue.count))
    }

    func removeFromQueue(_ v: Video) {
        withAnimation(.smooth(duration: 0.25)) { userQueue.removeAll { $0.id == v.id } }
    }

    /// Mudar a ordem da fila (arrastar na lista "A seguir")
    func moveInQueue(from: IndexSet, to: Int) {
        withAnimation(.smooth(duration: 0.25)) { userQueue.move(fromOffsets: from, toOffset: to) }
    }

    /// Começa a fila que ficou guardada
    func playQueue() {
        guard let v = userQueue.first else { return }
        open(v)   // sai da fila ao abrir; os outros vêm a seguir
    }

    func clearQueue() {
        withAnimation(.smooth(duration: 0.25)) { userQueue = [] }
    }
}

/// "A tua fila" no fundo do Início: vídeos à espera e nada a tocar.
struct QueueBar: View {
    @EnvironmentObject var browser: Browser

    var body: some View {
        if let next = browser.userQueue.first {
            let n = browser.userQueue.count
            HStack(spacing: 14) {
                RemoteImage(urls: next.thumbnailURLs, maxPixel: 220)
                    .frame(width: 104, height: 58)
                    .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text(n == 1 ? L("A tua fila · 1 vídeo") : L("A tua fila · %lld vídeos", n))
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(next.title)
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: 320, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)

                Button { browser.playQueue() } label: {
                    Label("Tocar", systemImage: "play.fill").padding(.horizontal, 4)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)

                Button("Limpar") { browser.clearQueue() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 12))
                    .help("Esvaziar a fila")

                Button { withAnimation(.smooth(duration: 0.25)) { browser.queueBarHidden = true } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 24, height: 24)
                        .background(.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Esconder (a fila fica guardada)")
                .accessibilityLabel("Esconder a fila")
            }
            .padding(8)
            .padding(.trailing, 6)
            .background(.thickMaterial, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
            .accessibilityElement(children: .contain)
        }
    }
}
