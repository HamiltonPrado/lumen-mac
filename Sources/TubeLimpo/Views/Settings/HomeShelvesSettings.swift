import SwiftUI

/// Filas do Início: mostrar ou esconder cada uma e arrastar para mudar a ordem.
@MainActor
private final class ShelvesState: ObservableObject {
    @Published var layout = HomeModel.shelfLayout()
    @Published var dragging: Shelf.Kind?
    /// Posição da fila que está a ser arrastada
    @Published var y: CGFloat = 0
    /// Onde estava quando o arrasto começou
    var start: CGFloat = 0

    func save() { HomeModel.saveShelfLayout(layout) }

    func move(_ kind: Shelf.Kind, _ d: Int) {
        guard let i = layout.firstIndex(where: { $0.kind == kind }), layout.indices.contains(i + d) else { return }
        layout.swapAt(i, i + d)
    }
}

struct HomeShelvesSettings: View {
    @StateObject private var state = ShelvesState()
    @AppStorage(Pref.heroStyle, store: TestMode.defaults) private var hero = HeroStyle.compact
    private let rowHeight: CGFloat = 40

    var body: some View {
        Section {
            Picker("Destaque", selection: $hero) {
                ForEach(HeroStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("Desligado, os vídeos do destaque passam para o princípio de «Para ti».")
        }
        Section("Filas do Início") {
            // numa só linha do formulário: assim as filas podem passar umas por cima das outras
            ZStack(alignment: .top) {
                ForEach(HomeModel.shelfChoices, id: \.kind) { choice in
                    if let i = state.layout.firstIndex(where: { $0.kind == choice.kind }) {
                        row(choice.kind, i, visible: state.layout[i].visible)
                    }
                }
            }
            .frame(height: rowHeight * CGFloat(state.layout.count), alignment: .top)
            .padding(.vertical, -8)     // a altura das linhas já conta com a margem do cartão
        }
    }

    private func row(_ kind: Shelf.Kind, _ index: Int, visible: Bool) -> some View {
        let active = state.dragging == kind
        let title = HomeModel.shelfChoices.first { $0.kind == kind }?.title ?? ""
        return HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .frame(width: 20, height: rowHeight)
                .contentShape(Rectangle())
                .gesture(drag(kind))
                .allowsWindowActivationEvents(true)     // arrasta logo, mesmo com outra janela à frente
                .help("Arrastar para mudar a ordem")
                .accessibilityHidden(true)
            Toggle(isOn: Binding(get: { visible }, set: { show(kind, $0) })) {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: symbol(kind)).foregroundStyle(.secondary).frame(width: 22)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityAction(named: Text("Subir")) { step(kind, -1) }
            .accessibilityAction(named: Text("Descer")) { step(kind, 1) }
        }
        .frame(height: rowHeight)
        .background(RoundedRectangle(cornerRadius: 8).fill(.background.secondary).padding(.horizontal, -6).opacity(active ? 1 : 0))
        .overlay(alignment: .top) { if index > 0, !active { Divider() } }
        .shadow(color: .black.opacity(active ? 0.2 : 0), radius: 6, y: 2)
        // sem rato: teclado e botão direito fazem o mesmo
        .contextMenu {
            Button("Subir") { step(kind, -1) }.disabled(kind == state.layout.first?.kind)
            Button("Descer") { step(kind, 1) }.disabled(kind == state.layout.last?.kind)
        }
        .onMoveCommand { d in
            if d == .up { step(kind, -1) } else if d == .down { step(kind, 1) }
        }
        // no fim: o que vier depois de mudar a posição fica com a zona clicável no sítio antigo
        .offset(y: active ? state.y : CGFloat(index) * rowHeight)
        .animation(active ? nil : .snappy(duration: 0.2), value: index)
        .zIndex(active ? 1 : 0)
    }

    private func drag(_ kind: Shelf.Kind) -> some Gesture {
        // coordenadas da janela: as da linha mudam com ela
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { g in
                guard let i = state.layout.firstIndex(where: { $0.kind == kind }) else { return }
                if state.dragging != kind { state.dragging = kind; state.start = CGFloat(i) * rowHeight }
                // não sai da lista
                state.y = min(max(state.start + g.translation.height, 0), CGFloat(state.layout.count - 1) * rowHeight)
                let want = Int((state.y / rowHeight).rounded())
                for _ in 0..<abs(want - i) { state.move(kind, want > i ? 1 : -1) }
            }
            .onEnded { _ in
                withAnimation(.snappy(duration: 0.2)) { state.dragging = nil }
                state.save()
            }
    }

    private func step(_ kind: Shelf.Kind, _ d: Int) { state.move(kind, d); state.save() }

    private func show(_ kind: Shelf.Kind, _ on: Bool) {
        guard let i = state.layout.firstIndex(where: { $0.kind == kind }) else { return }
        state.layout[i].visible = on
        state.save()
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
}
