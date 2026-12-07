import SwiftUI

/// Estado vazio ou de erro: uma pequena ilustração (símbolo sobre círculos com halo),
/// título, explicação e, quando faz sentido, uma ação que resolve o problema.
struct StateView<Actions: View>: View {
    let symbol: String
    let title: String
    var message: String? = nil
    var tint: Color = .accentColor
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [tint.opacity(0.22), tint.opacity(0)], center: .center,
                                         startRadius: 10, endRadius: 70))
                    .frame(width: 140, height: 140)
                Circle()
                    .fill(tint.opacity(0.1))
                    .overlay(Circle().strokeBorder(tint.opacity(0.22), lineWidth: 1))
                    .frame(width: 84, height: 84)
                Image(systemName: symbol)
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(tint.gradient)
                    .symbolRenderingMode(.hierarchical)
                    .symbolEffect(.bounce, options: .nonRepeating, value: symbol)
            }
            .frame(height: 120)
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(L(title))
                    .font(.system(size: 20, weight: .semibold))
                    .multilineTextAlignment(.center)
                if let message, !message.isEmpty {
                    Text(L(message))
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
            }
            HStack(spacing: 10) { actions() }
                .controlSize(.large)
                .buttonBorderShape(.capsule)
                .padding(.top, 4)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

extension StateView where Actions == EmptyView {
    init(symbol: String, title: String, message: String? = nil, tint: Color = .accentColor) {
        self.init(symbol: symbol, title: title, message: message, tint: tint) { EmptyView() }
    }
}
