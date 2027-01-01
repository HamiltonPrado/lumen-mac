import SwiftUI

/// Botão em cápsula dos filtros (pesquisa) e das ordenações (Vídeos do canal): cheio quando está escolhido
struct FilterChip: View {
    let title: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button {
            withAnimation(.smooth(duration: 0.2)) { action() }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .foregroundStyle(on ? Color.appBackground : .primary)
                .background(on ? AnyShapeStyle(.primary) : AnyShapeStyle(.primary.opacity(0.08)), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(CardPressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
