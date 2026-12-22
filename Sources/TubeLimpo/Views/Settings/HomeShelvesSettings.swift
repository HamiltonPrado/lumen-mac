import SwiftUI

/// Filas do Início: mostrar ou esconder cada uma e mudar a ordem.
@MainActor
private final class ShelvesState: ObservableObject {
    @Published var layout = HomeModel.shelfLayout()
    func save() { HomeModel.saveShelfLayout(layout) }
}

struct HomeShelvesSettings: View {
    @StateObject private var state = ShelvesState()
    @AppStorage(Pref.heroStyle, store: TestMode.defaults) private var hero = HeroStyle.compact

    var body: some View {
        Section {
            Picker("Tamanho do destaque", selection: $hero) {
                ForEach(HeroStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: {
            SettingsHeader(title: "Destaque", symbol: "sparkles.tv.fill", color: .purple)
        } footer: {
            Text("Desligado, os vídeos do destaque passam para o princípio de «Para ti».")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        Section {
            ForEach(Array(state.layout.enumerated()), id: \.element.kind) { i, item in
                HStack {
                    Toggle(isOn: Binding(
                        get: { state.layout[i].visible },
                        set: { state.layout[i].visible = $0; state.save() })) {
                        Label {
                            Text(HomeModel.shelfChoices.first { $0.kind == item.kind }?.title ?? "")
                        } icon: {
                            Image(systemName: symbol(item.kind)).foregroundStyle(Color.accentColor).frame(width: 22)
                        }
                    }
                    Spacer()
                    Button { move(i, -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(i == 0)
                        .accessibilityLabel("Subir")
                    Button { move(i, 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(i == state.layout.count - 1)
                        .accessibilityLabel("Descer")
                }
                .buttonStyle(.borderless)
            }
        } header: {
            SettingsHeader(title: "Filas do Início", symbol: "house.fill", color: .blue)
        } footer: {
            Text("O destaque e as categorias ficam sempre no topo.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private func symbol(_ k: Shelf.Kind) -> String {
        switch k {
        case .continueWatching: "play.circle"
        case .forYou: "sparkles"
        case .subscriptions: "person.2"
        case .watchLater: "clock"
        default: "rectangle.stack"
        }
    }

    private func move(_ i: Int, _ d: Int) {
        let j = i + d
        guard state.layout.indices.contains(j) else { return }
        withAnimation(.snappy) { state.layout.swapAt(i, j) }
        state.save()
    }
}
