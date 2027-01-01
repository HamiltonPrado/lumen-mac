import SwiftUI

/// Legendas, velocidade, áudio e setas do vídeo que está na TV.
struct TVOptions: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var link: TVLink

    var body: some View {
        HStack(spacing: 4) {
            menu("captions.bubble", L("Legendas"), on: link.state.caption != nil) {
                Picker("Legendas", selection: Binding(get: { caption }, set: { id in browser.castCaption(captions.first { $0.id == id }) })) {
                    Text("Desligadas").tag("")
                    ForEach(captions) { Text($0.name).tag($0.id) }
                }
            }
            .disabled(captions.isEmpty)
            menu("gauge.with.dots.needle.50percent", link.state.rate == 1 ? L("Velocidade") : "\(link.state.rate.formatted())×", on: link.state.rate != 1) {
                Picker("Velocidade", selection: Binding(get: { link.state.rate }, set: { browser.castRate($0) })) {
                    ForEach(Browser.rates, id: \.self) { Text($0 == 1 ? "Normal" : "\($0.formatted())×").tag($0) }
                }
            }
            if let audio = link.tracks?.audio, !audio.isEmpty {
                menu("waveform", L("Áudio"), on: false) {
                    Picker("Áudio", selection: Binding(get: { link.state.audioTrack }, set: { browser.castAudio($0) })) {
                        ForEach(audio) { Text($0.name).tag($0.id) }
                    }
                }
            }
            Button { withAnimation(.smooth(duration: 0.2)) { link.pad.toggle() } } label: { tile("dpad", L("Setas"), on: link.pad) }
                .buttonStyle(.plain)
                .help("Setas do comando, para a qualidade e os menus da TV")
                .accessibilityLabel("Setas do comando")
                .accessibilityAddTraits(link.pad ? [.isToggle, .isSelected] : .isToggle)
        }
        .task(id: link.video?.id) { await browser.loadTVTracks() }
    }

    private var captions: [VideoTracks.Caption] { link.tracks?.captions ?? [] }
    private var caption: String {
        guard let now = link.state.caption else { return "" }
        return (captions.first { $0.code == now.code && $0.kind == now.kind } ?? captions.first { $0.code == now.code })?.id ?? ""
    }

    private func menu(_ symbol: String, _ title: String, on: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        Menu { content().pickerStyle(.inline).labelsHidden() } label: { tile(symbol, title, on: on) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }

    private func tile(_ symbol: String, _ title: String, on: Bool) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(height: 20)
            Text(title).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.85)
        }
        .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .frame(maxWidth: .infinity).frame(height: 48)
        .background(.primary.opacity(on ? 0.12 : 0.06), in: .rect(cornerRadius: 10))
        .contentShape(Rectangle())
    }
}

/// As setas do comando da TV, no lugar da capa
struct TVPad: View {
    @EnvironmentObject var browser: Browser

    var body: some View {
        VStack(spacing: 8) {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow { Color.clear.frame(width: 44, height: 44); key(.up, "chevron.up", L("Para cima")); Color.clear.frame(width: 44, height: 44) }
                GridRow {
                    key(.left, "chevron.left", L("Para a esquerda"))
                    Button { browser.castKey(.ok) } label: {
                        Text("OK").font(.system(size: 13, weight: .bold)).frame(width: 44, height: 44)
                            .background(.primary.opacity(0.12), in: Circle()).contentShape(Circle())
                    }
                    .buttonStyle(CardPressStyle())
                    key(.right, "chevron.right", L("Para a direita"))
                }
                GridRow { key(.back, "arrow.uturn.backward", L("Voltar")); key(.down, "chevron.down", L("Para baixo")); Color.clear.frame(width: 44, height: 44) }
            }
            Text("Para mudar a qualidade, abre o ⚙︎ na TV").font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func key(_ k: Browser.TVKey, _ symbol: String, _ label: String) -> some View {
        CastButton(symbol: symbol, label: label, size: 16, side: 44) { browser.castKey(k) }
    }
}
