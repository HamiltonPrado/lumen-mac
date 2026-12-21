import SwiftUI

/// Ecrã com todos os atalhos de teclado (⌘/).
struct ShortcutsView: View {
    @Environment(\.dismiss) private var dismiss

    private let groups: [(String, [(String, String)])] = [
        ("No vídeo", [
            ("espaço  ou  K", "Reproduzir / pausar"),
            ("J  ·  L", "Recuar / avançar 10 segundos"),
            ("←  ·  →", "Recuar / avançar 5 segundos"),
            ("↑  ·  ↓", "Volume"),
            ("M", "Sem som"),
            ("F", "Ecrã inteiro (Esc para sair)"),
            ("T", "Modo cinema"),
            ("C", "Legendas"),
            ("A", "Só áudio"),
            ("⇧N  ·  ⇧P", "Vídeo seguinte / anterior"),
            ("⇧⌘P", "Imagem em imagem"),
            ("⇧⌘C", "Copiar o link do vídeo"),
            ("↑  ·  ↓", "Nos Shorts: Short anterior / seguinte (Esc sai)"),
        ]),
        ("Na app", [
            ("⌘F", "Pesquisar"),
            ("⌘1 … ⌘7", "Início, Subscrições, Histórico, Ver mais tarde, Gostos, Playlists, Biblioteca"),
            ("⌘[  ·  ⌘]", "Voltar / avançar"),
            ("⌘R", "Recarregar"),
            ("⌘0", "Mostrar ou esconder a barra lateral"),
            ("⌘T", "Sempre no topo"),
            ("⌘,", "Definições"),
            ("⌘/", "Este ecrã"),
            ("⌘↩", "Enviar o comentário"),
        ]),
        ("Nas listas de vídeos", [
            ("←  →  ↑  ↓", "Andar pelos vídeos"),
            ("↩", "Abrir o vídeo escolhido"),
            ("Esc", "Deixar de escolher"),
        ]),
        ("Rato e trackpad", [
            ("deslizar com 3 dedos", "Voltar / avançar"),
            ("botões laterais do rato", "Voltar / avançar"),
            ("clique no vídeo", "Reproduzir / pausar (duplo clique: ecrã inteiro)"),
            ("clique direito ou ⋮", "Opções de um vídeo"),
        ]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Atalhos de teclado").font(.system(size: 20, weight: .bold))
                Spacer()
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(groups, id: \.0) { g in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L(g.0)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                            ForEach(g.1, id: \.1) { k in   // a mesma tecla pode aparecer duas vezes (↑ ↓)
                                HStack(alignment: .firstTextBaseline, spacing: 16) {
                                    Text(k.0)
                                        .font(.system(size: 12, weight: .semibold).monospaced())
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(.primary.opacity(0.08), in: .rect(cornerRadius: 6))
                                        .frame(width: 190, alignment: .leading)
                                    Text(L(k.1)).font(.system(size: 13))
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 560, height: 560)
    }
}
