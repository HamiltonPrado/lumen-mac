import SwiftUI

/// O cartão (folha por cima do Início)
struct WhatsNewSheet: View {
    @ObservedObject var model: WhatsNew

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Novidades").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                    Text(verbatim: "Lumen \(model.version)").font(.system(size: 24, weight: .bold))
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(model.items, id: \.self) { it in
                        HStack(alignment: .top, spacing: 10) {
                            Circle().fill(Color.accentColor).frame(width: 7, height: 7).padding(.top, 6)
                            VStack(alignment: .leading, spacing: 2) {
                                if !it.title.isEmpty { Text(verbatim: it.title).font(.system(size: 14, weight: .semibold)) }
                                Text(Self.inline(it.text)).font(.system(size: 13)).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .frame(maxHeight: 340)
            HStack {
                Spacer()
                Button("Continuar") { model.dismiss() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 480)
    }

    /// `código` e **negrito** das notas (sem links: o texto vem de um ficheiro da própria app)
    static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
