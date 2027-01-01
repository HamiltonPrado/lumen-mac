import SwiftUI

/// Aspeto: tema, cor da app, tamanho dos cartões e a cor do vídeo no fundo.
struct AppearanceSettings: View {
    @AppStorage(Pref.appearance, store: TestMode.defaults) private var appearance = Appearance.system.rawValue
    @AppStorage(Pref.cardSize, store: TestMode.defaults) private var cardSize = CardSize.medium
    @AppStorage(Pref.videoTint, store: TestMode.defaults) private var videoTint = true

    var body: some View {
        Section {
            ThemePicker(selection: $appearance)
                .help("Automático segue o tema do macOS. Nas páginas completas do YouTube, a opção “Aspeto” da tua conta tem de estar em “Usar tema do dispositivo”.")
        }
        Section {
            AccentPicker()
            Picker("Tamanho dos cartões", selection: $cardSize) {
                ForEach(CardSize.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Cor do vídeo no fundo", isOn: $videoTint)
                .help("A página do vídeo ganha um tom suave da miniatura.")
        }
    }
}

/// Cor da app: a do macOS, algumas prontas, ou outra qualquer.
private struct AccentPicker: View {
    @AppStorage(Pref.accent, store: TestMode.defaults) private var hex = ""
    private var custom: Bool { !hex.isEmpty && !AccentChoice.presets.contains { $0.hex == hex } }

    var body: some View {
        HStack(spacing: 8) {
            Text("Cor da app")
            Spacer()
            swatch(L("Cor do macOS"), "", Color(nsColor: .controlAccentColor))
            Divider().frame(height: 16)
            ForEach(AccentChoice.presets, id: \.hex) { p in swatch(L(p.name), p.hex, AccentChoice.color(p.hex) ?? .gray) }
            ColorPicker("Outra cor", selection: Binding(
                get: { AccentChoice.rgb(hex).map { Color(.sRGB, red: $0.0, green: $0.1, blue: $0.2) } ?? Color(nsColor: .controlAccentColor) },
                set: { if let h = AccentChoice.hex($0) { hex = h } }), supportsOpacity: false)
                .labelsHidden()
                .help("Outra cor")
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary, lineWidth: 2).opacity(custom ? 1 : 0))
        }
    }

    private func swatch(_ name: String, _ value: String, _ color: Color) -> some View {
        let on = hex == value
        return Button { hex = value } label: {
            Circle().fill(color)
                .frame(width: 20, height: 20)
                .overlay { if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) } }
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Tema em cartões com uma janela em miniatura, como em Definições do Sistema › Aspeto.
private struct ThemePicker: View {
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 18) {
            ForEach(Appearance.allCases) { a in
                let on = selection == a.rawValue
                Button { selection = a.rawValue } label: {
                    VStack(spacing: 8) {
                        ThemeThumb(kind: a)
                            .frame(width: 112, height: 72)
                            .clipShape(.rect(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.12)))
                            .padding(3)
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.accentColor, lineWidth: 3).opacity(on ? 1 : 0))
                        Text(a.title)
                            .font(.system(size: 12, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? .primary : .secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(a.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .animation(.smooth(duration: 0.2), value: selection)
    }
}

/// Janela em miniatura: barra, uma fila de cartões e o destaque, em claro ou escuro (automático: metade de cada).
private struct ThemeThumb: View {
    let kind: Appearance

    var body: some View {
        switch kind {
        case .light: mock(dark: false)
        case .dark: mock(dark: true)
        case .system:
            ZStack {
                mock(dark: false)
                mock(dark: true).mask(
                    GeometryReader { g in
                        Path { p in
                            p.move(to: CGPoint(x: g.size.width * 0.62, y: 0))
                            p.addLine(to: CGPoint(x: g.size.width, y: 0))
                            p.addLine(to: CGPoint(x: g.size.width, y: g.size.height))
                            p.addLine(to: CGPoint(x: g.size.width * 0.38, y: g.size.height))
                        }
                    })
            }
        }
    }

    private func mock(dark: Bool) -> some View {
        let bg = dark ? Color(white: 0.11) : Color(white: 0.97)
        let card = dark ? Color(white: 0.24) : Color(white: 0.85)
        let bar = dark ? Color(white: 0.17) : Color.white
        return VStack(spacing: 5) {
            HStack(spacing: 3) {
                ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.85)).frame(width: 5, height: 5) }
                Spacer()
                Capsule().fill(card).frame(width: 28, height: 6)
            }
            .padding(.horizontal, 7).frame(height: 13).background(bar)
            RoundedRectangle(cornerRadius: 4)
                .fill(LinearGradient(colors: [Color(red: 0.45, green: 0.32, blue: 1), Color(red: 1, green: 0.33, blue: 0.63)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing).opacity(dark ? 0.8 : 0.7))
                .frame(height: 24)
                .padding(.horizontal, 7)
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 2).fill(card).frame(height: 14) }
            }
            .padding(.horizontal, 7)
            Spacer(minLength: 0)
        }
        .background(bg)
    }
}
