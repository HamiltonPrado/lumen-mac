import SwiftUI

/// Definições (⌘,): as preferências por omissão, num só sítio, como nas apps da Apple.
struct SettingsView: View {
    /// Abre no último separador usado
    @AppStorage("settingsTab") private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings().tabItem { Label("Geral", systemImage: "gearshape") }.tag("general")
            AccountsTab().tabItem { Label("Contas", systemImage: "person.2") }.tag("accounts")
            HomeTab().tabItem { Label("Início", systemImage: "house") }.tag("home")
            PlaybackSettings().tabItem { Label("Reprodução", systemImage: "play.rectangle") }.tag("playback")
            FilterSettings().tabItem { Label("Filtros", systemImage: "line.3.horizontal.decrease.circle") }.tag("filters")
        }
        .frame(width: 580, height: 540)
    }
}

private struct AccountsTab: View {
    var body: some View { Form { AccountsSettings() }.formStyle(.grouped) }
}

private struct HomeTab: View {
    var body: some View { Form { HomeShelvesSettings() }.formStyle(.grouped) }
}

/// Cabeçalho de secção (por cima do cartão): ícone num quadrado colorido e o título, como nas Definições do Sistema.
struct SettingsHeader: View {
    let title: String
    let symbol: String
    let color: Color
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(color.gradient, in: .rect(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(L(title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                if let subtitle { Text(L(subtitle)).font(.system(size: 11)).foregroundStyle(.secondary) }
            }
        }
        .textCase(nil)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
