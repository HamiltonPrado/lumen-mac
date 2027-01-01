import SwiftUI

/// Barra em baixo enquanto se escolhem vídeos: quantos são e o que fazer com eles.
struct SelectionBar: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var link: TVLink

    private var count: Int { browser.selection?.videos.count ?? 0 }

    var body: some View {
        // numa janela estreita ficam só os ícones
        ViewThatFits(in: .horizontal) {
            content(labels: true)
            content(labels: false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Vídeos selecionados")
    }

    private func content(labels: Bool) -> some View {
        HStack(spacing: 8) {
            Text(count == 0 ? L("Escolhe os vídeos") : count == 1 ? L("1 selecionado") : L("%@ selecionados", "\(count)"))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .padding(.leading, 8).padding(.trailing, 4)
            if browser.selectionBusy { ProgressView().controlSize(.small) }
            Group {
                let now = browser.selectionPlaysNow
                button(now ? L("Tocar") : L("Adicionar à fila"), now ? "play.fill" : "text.badge.plus", labels) { browser.queueSelection() }
                if browser.home.loggedIn {
                    if !browser.selectionInWatchLater {
                        button(L("Ver mais tarde"), "clock", labels, help: L("Guardar em Ver mais tarde")) { browser.addSelectionToWatchLater() }
                    }
                    button(L("Playlist…"), "folder.badge.plus", labels, help: L("Guardar em playlist…")) { browser.saveSelectionToPlaylist() }
                    if browser.selectionInWatchLater {
                        button(L("Tirar de Ver mais tarde"), "clock.badge.xmark", labels) { browser.removeSelection(from: "WL") }
                    }
                    if let id = browser.nativePage?.playlistId, id != "WL" {
                        button(L("Tirar desta playlist"), "minus.circle", labels) { browser.removeSelection(from: id) }
                    }
                }
            }
            .disabled(count == 0 || browser.selectionBusy)
            Button { browser.endSelecting() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(.primary.opacity(0.08), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Deixar de selecionar (Esc)")
            .accessibilityLabel("Deixar de selecionar")
        }
        .lineLimit(1)
        .fixedSize()
        .padding(8)
        // opaco: por cima das miniaturas o vidro deixava os textos difíceis de ler
        .background(.thickMaterial, in: .capsule)
        .overlay(Capsule().strokeBorder(.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
    }

    @ViewBuilder private func button(_ title: String, _ symbol: String, _ labels: Bool, help: String? = nil, _ action: @escaping () -> Void) -> some View {
        let b = Button(action: action) {
            if labels { Label(title, systemImage: symbol) } else { Image(systemName: symbol).frame(width: 20) }
        }
        b.buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .help(help ?? title)
            .accessibilityLabel(help ?? title)
    }
}

/// Botão "Selecionar" das páginas com listas
struct SelectButton: View {
    @EnvironmentObject var browser: Browser

    var body: some View {
        let on = browser.selection != nil
        Button { on ? browser.endSelecting() : browser.startSelecting() } label: {
            Label(on ? L("Cancelar") : L("Selecionar"), systemImage: on ? "xmark" : "checkmark.circle")
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .fixedSize()
        .help("Escolher vários vídeos de uma vez (ou ⌘-clique num vídeo)")
    }
}

/// Bola no canto da miniatura: vazia ou com o visto
struct SelectionMark: View {
    let on: Bool
    var padding: CGFloat = 8

    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22, weight: .semibold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, on ? Color.accentColor : .white)
            .background(Circle().fill(.black.opacity(on ? 0 : 0.35)))
            .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
            .padding(padding)
            .accessibilityHidden(true)
    }
}
