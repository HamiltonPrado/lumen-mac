import Foundation
import SwiftUI

/// "Novidades do Lumen 3.9": na primeira abertura depois de atualizar, mostra o que mudou.
/// As notas vão dentro da app (Resources/ReleaseNotes.md, copiado de release-notes/vX.Y.md), por isso
/// não precisa de internet. Numa instalação nova não aparece (ainda não há nada de "novo").
@MainActor
final class WhatsNew: ObservableObject {
    static let shared = WhatsNew()

    struct Item: Hashable { let title: String; let text: String }
    @Published var items: [Item] = []
    @Published var showing = false
    private(set) var version = ""

    private let seenKey = "whatsNewSeenVersion"

    /// Ao abrir a app
    func checkOnLaunch() {
        let d = TestMode.defaults
        let current = UpdateChecker.shared.current
        let seen = d.string(forKey: seenKey)
        let forced = TestMode.flag("WHATSNEW")
        guard forced || TestMode.isOn == false else { return }
        if !forced {
            d.set(current, forKey: seenKey)
            guard let seen, UpdateChecker.isNewer(current, than: seen) else { return }
        }
        guard let url = Bundle.main.url(forResource: "ReleaseNotes", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let parsed = Self.parse(text, portuguese: (Bundle.main.preferredLocalizations.first ?? "pt").hasPrefix("pt"))
        guard !parsed.isEmpty else { return }
        version = current
        items = parsed
        showing = true
        TestMode.log("WHATSNEW \(current) itens=\(parsed.count): \(parsed.map(\.title).joined(separator: " | "))")
    }

    /// Lê a secção "## Novidades · What's new": cada item é "**Título** · texto · **Title**: text"
    /// (o mesmo formato que a página Novidades do site). Espanhol e francês leem a parte inglesa.
    nonisolated static func parse(_ md: String, portuguese: Bool) -> [Item] {
        let lines = md.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.hasPrefix("## ") && $0.lowercased().contains("novidades") }) else { return [] }
        var out: [Item] = []
        for line in lines[(start + 1)...] {
            if line.hasPrefix("## ") { break }
            guard line.hasPrefix("- ") else { continue }
            let parts = line.dropFirst(2).components(separatedBy: " · ").map { $0.trimmingCharacters(in: .whitespaces) }
            let chosen: String
            if parts.count >= 3 {
                chosen = portuguese ? parts.dropLast().joined(separator: " · ") : parts.last!
            } else {
                chosen = parts.joined(separator: " · ")
            }
            // "**Título** · texto" (pt) ou "**Title**: text" (en)
            var title = "", text = chosen
            if chosen.hasPrefix("**"), let end = chosen.range(of: "**", range: chosen.index(chosen.startIndex, offsetBy: 2)..<chosen.endIndex) {
                title = String(chosen[chosen.index(chosen.startIndex, offsetBy: 2)..<end.lowerBound])
                text = String(chosen[end.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " ·:"))
            }
            if let first = text.first { text = first.uppercased() + text.dropFirst() }
            out.append(Item(title: title, text: text))
        }
        return out
    }

    func dismiss() { showing = false }
}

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
