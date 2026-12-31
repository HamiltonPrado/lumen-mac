import SwiftUI

/// Contas do YouTube neste Mac: qual está em uso, juntar outra e remover.
struct AccountsSettings: View {
    @EnvironmentObject var browser: Browser
    @StateObject private var confirm = RemoveConfirm()

    var body: some View {
        Section {
            ForEach(browser.accounts) { a in
                let active = a.id == browser.activeAccountId
                HStack(spacing: 12) {
                    ChannelAvatar(url: a.photo.flatMap(URL.init(string:)), name: a.name, size: AvatarSize.card)
                        .overlay(alignment: .bottomTrailing) {
                            if active {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.white, Color.accentColor)
                                    .background(Circle().fill(Color(nsColor: .windowBackgroundColor)).padding(-1.5))
                                    .offset(x: 3, y: 3)
                            }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.name).fontWeight(.medium)
                        Text(a.handle.isEmpty ? L("Sem canal") : a.handle)
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if active {
                        Text("Em uso")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                    } else {
                        Button("Usar") { browser.switchAccount(to: a.id) }
                            .buttonBorderShape(.capsule)
                    }
                    if a.id != Accounts.defaultId {
                        Menu {
                            Button("Remover deste Mac…", systemImage: "trash", role: .destructive) { confirm.account = a }
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.system(size: 15))
                        }
                        .menuStyle(.button)
                        .buttonStyle(.borderless)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Mais opções para \(a.name)")
                    }
                }
                .padding(.vertical, 3)
            }
            Button { browser.addAccount() } label: {
                Label("Juntar outra conta…", systemImage: "plus.circle.fill")
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.borderless)
        } header: {
            SettingsHeader(title: "Contas do YouTube", symbol: "person.crop.circle.fill", color: .cyan)
        } footer: {
            Text("Cada conta tem a sua sessão: mudar de conta não termina nenhuma. Também podes mudar no menu ⋯ da barra.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .confirmationDialog(L("Remover %@ deste Mac?", confirm.account?.name ?? ""),
                            isPresented: Binding(get: { confirm.account != nil }, set: { if !$0 { confirm.account = nil } })) {
            Button("Remover", role: .destructive) { if let a = confirm.account { browser.removeAccount(a) } }
        } message: {
            Text("A sessão desta conta termina no Lumen. A conta do YouTube não é apagada.")
        }
        Section {
            Button("Apagar histórico deste Mac…", role: .destructive) { confirm.history = true }
                .confirmationDialog("Apagar o histórico deste Mac?", isPresented: $confirm.history) {
                    Button("Apagar", role: .destructive) { browser.eraseLocalHistory() }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("Apaga os vídeos vistos, as pesquisas recentes e onde ficaste em cada vídeo, só na conta em uso. O histórico do YouTube não muda.")
                }
        }
        if browser.accounts.count >= 2 {
            Section {
                Toggle(isOn: Binding(
                    get: { UserDefaults.standard.bool(forKey: Pref.askProfile) },
                    set: { UserDefaults.standard.set($0, forKey: Pref.askProfile) })) {
                    Text("Perguntar «Quem está a ver?» ao abrir")
                    Text("Mostra os perfis cada vez que abres o Lumen.")
                }
            }
        }
    }
}

@MainActor
private final class RemoveConfirm: ObservableObject {
    @Published var account: YTAccount?
    @Published var history = false
}
