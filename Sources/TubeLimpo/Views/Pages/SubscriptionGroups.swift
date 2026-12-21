import SwiftUI
import WebKit

@MainActor
final class GroupEditorState: ObservableObject {
    @Published var editing: SubGroup?
}

/// Por cima da fila de canais: "Todos", os teus grupos, "Novo grupo" e "Esconder vistos"
struct SubscriptionBar: View {
    @EnvironmentObject var browser: Browser
    @ObservedObject var model: PageModel
    @ObservedObject private var groups = SubGroups.shared
    @ObservedObject private var subs = SubscribedChannels.shared
    @ObservedObject var editor: GroupEditorState

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if !groups.groups.isEmpty {
                    FilterChip(title: L("Todos"), on: model.group == nil) { model.pickGroup(nil, store: store) }
                    ForEach(groups.groups) { g in
                        FilterChip(title: g.name, on: model.group?.id == g.id) { model.pickGroup(model.group?.id == g.id ? nil : g, store: store) }
                            .contextMenu {
                                Button("Editar grupo…", systemImage: "pencil") { editor.editing = g }
                                Button("Apagar grupo", systemImage: "trash", role: .destructive) { delete(g) }
                            }
                    }
                }
                if let g = model.group {   // editar sem ter de descobrir o clique direito
                    Button { editor.editing = groups.groups.first { $0.id == g.id } ?? g } label: {
                        Image(systemName: "pencil").font(.system(size: 13, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .background(.primary.opacity(0.08), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(CardPressStyle())
                    .help("Editar grupo")
                    .accessibilityLabel("Editar grupo")
                }
                Button { editor.editing = SubGroup(name: "", channels: []) } label: {
                    Label("Novo grupo", systemImage: "plus").font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .overlay(Capsule().strokeBorder(.primary.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .contentShape(Capsule())
                }
                .buttonStyle(CardPressStyle())
                .foregroundStyle(.secondary)
                .help("Junta canais num grupo teu (fica só neste Mac)")
                Divider().frame(height: 18).padding(.horizontal, 4)
                HideWatchedChip(model: model)
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 40)
            .fixedSize()
        }
        .task {
            guard TestMode.flag("GROUPEDIT") else { return }   // captura do editor
            try? await Task.sleep(for: .seconds(8))
            let g = SubGroup(name: TestMode.flag("GROUPEMPTY") ? "" : L("Tecnologia"), channels: TestMode.flag("GROUPEMPTY") ? [] : subs.channels.prefix(5).map(\.id))
            if TestMode.flag("GROUPEXISTS") { groups.save(g) }
            editor.editing = g
        }
        // a lista de canais chegou depois de se escolher o grupo: volta a filtrar
        .onChange(of: subs.channels.count) { if let g = model.group { model.pickGroup(g, store: store) } }
        .frame(height: 36)   // altura fixa, como nos filtros da pesquisa (senão entra em ciclo de layout)
        .sheet(item: $editor.editing) { g in
            GroupEditor(group: g, exists: groups.groups.contains { $0.id == g.id }) { saved in
                groups.save(saved)
                model.pickGroup(saved, store: store)
            } onDelete: { delete(g) }
        }
    }

    private func delete(_ g: SubGroup) {
        groups.delete(g)
        if model.group?.id == g.id { model.pickGroup(nil, store: store) }
    }

    private var store: WKWebsiteDataStore { browser.webView.configuration.websiteDataStore }
}

/// Liga e desliga os vídeos já vistos (Subscrições e vídeos dos canais)
struct HideWatchedChip: View {
    @ObservedObject var model: PageModel

    var body: some View {
        FilterChip(title: L("Esconder vistos"), on: model.hideWatched) { model.hideWatched.toggle() }
            .help("Esconde os vídeos que já viste até ao fim")
    }
}

@MainActor
private final class GroupDraft: ObservableObject {
    @Published var name = ""
    /// Pela ordem em que foram escolhidos
    @Published var picked: [String] = []
    @Published var query = ""
}

/// Criar ou editar um grupo: nome em cima, os escolhidos à vista, e as fotos dos canais para carregar
struct GroupEditor: View {
    let group: SubGroup
    let exists: Bool
    let onSave: (SubGroup) -> Void
    let onDelete: () -> Void
    @ObservedObject private var subs = SubscribedChannels.shared
    @StateObject private var draft = GroupDraft()
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?

    private enum Field { case name, search }
    private static let ideas = ["Música", "Jogos", "Tecnologia", "Notícias", "Desporto", "Humor"]

    private var name: String { draft.name.trimmingCharacters(in: .whitespaces) }
    private var query: String { PersonalLibrary.normalize(draft.query.trimmingCharacters(in: .whitespaces)) }
    private var shown: [SubChannel] {
        let q = query
        return q.isEmpty ? subs.channels : subs.channels.filter { PersonalLibrary.normalize($0.name).contains(q) }
    }
    private var chosen: [SubChannel] {
        let all = Dictionary(subs.channels.map { ($0.id, $0) }) { a, _ in a }
        return draft.picked.compactMap { all[$0] }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            chosenRow
            Divider()
            searchField.padding(.horizontal, 24).padding(.top, 14)
            grid
            Divider()
            footer
        }
        .frame(width: 620)
        .background(Color.appBackground)
        .onAppear {
            draft.name = group.name; draft.picked = group.channels
            focus = exists ? nil : .name
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(exists ? "Editar grupo" : "Novo grupo")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            TextField("Nome do grupo", text: $draft.name)
                .textFieldStyle(.plain)
                .font(.system(size: 26, weight: .bold))
                .focused($focus, equals: .name)
                .onSubmit { focus = .search }
            if !exists {
                HStack(spacing: 8) {
                    ForEach(Self.ideas, id: \.self) { i in
                        FilterChip(title: L(i), on: name == L(i)) { draft.name = L(i) }
                    }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 14)
    }

    /// Altura fixa: escolher o primeiro canal não empurra as fotos para baixo do rato
    private var chosenRow: some View {
        Group {
            if chosen.isEmpty {
                Text("Carrega nas fotos para escolher os canais.")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                    .padding(.horizontal, 24)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(chosen) { c in
                            Button { toggle(c) } label: {
                                HStack(spacing: 6) {
                                    ChannelAvatar(url: c.avatar, name: c.name, size: 24)
                                    Text(c.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                                }
                                .padding(.leading, 4).padding(.trailing, 10).padding(.vertical, 4)
                                .background(.primary.opacity(0.08), in: Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(CardPressStyle())
                            .help(L("Tirar %@", c.name))
                            .accessibilityLabel(L("Tirar %@", c.name))
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 24)
                    .fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 34)
        .padding(.bottom, 14)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Procurar canais", text: $draft.query)
                .textFieldStyle(.plain)
                .focused($focus, equals: .search)
                .onSubmit {   // Enter escolhe o primeiro resultado e fica pronto para o seguinte
                    guard !query.isEmpty, let c = shown.first else { return }
                    if !draft.picked.contains(c.id) { toggle(c) }
                    draft.query = ""
                    DispatchQueue.main.async { focus = .search }
                }
            if !draft.query.isEmpty {
                Button { draft.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Limpar")
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.fieldFill, in: Capsule())
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 14) {
                ForEach(shown) { tile($0) }
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .frame(height: 300)
        .overlay {
            if shown.isEmpty {
                if subs.loaded || !subs.channels.isEmpty { Text("Nenhum canal encontrado").foregroundStyle(.secondary) } else { ProgressView() }
            }
        }
    }

    private func tile(_ c: SubChannel) -> some View {
        let on = draft.picked.contains(c.id)
        return Button { toggle(c) } label: {
            VStack(spacing: 6) {
                ChannelAvatar(url: c.avatar, name: c.name, size: 56)
                    .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: on ? 3 : 0).padding(-4))
                    .overlay(alignment: .bottomTrailing) {
                        if on {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(Color.accentColor, in: Circle())
                                .overlay(Circle().stroke(Color.appBackground, lineWidth: 2))
                                .offset(x: 3, y: 3)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .padding(4)
                Text(c.name)
                    .font(.system(size: 11, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(CardPressStyle())
        .help(c.name)
        .accessibilityLabel(c.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if exists {
                Button("Apagar grupo", role: .destructive) { onDelete(); dismiss() }
                    .buttonStyle(.plain).foregroundStyle(.red).font(.system(size: 13))
            }
            Spacer()
            Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
            Button(action: save) { Text(saveTitle).monospacedDigit() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(focus == .search ? nil : .defaultAction)   // a procurar, o Enter escolhe o canal
                .disabled(name.isEmpty || draft.picked.isEmpty)
        }
        .controlSize(.large)
        .padding(.horizontal, 24).padding(.vertical, 14)
    }

    private var saveTitle: String {
        if exists { return L("Guardar") }
        switch draft.picked.count {
        case 0: return L("Criar grupo")
        case 1: return L("Criar com 1 canal")
        default: return L("Criar com %lld canais", draft.picked.count)
        }
    }

    private func toggle(_ c: SubChannel) {
        withAnimation(.smooth(duration: 0.2)) {
            if let i = draft.picked.firstIndex(of: c.id) { draft.picked.remove(at: i) } else { draft.picked.append(c.id) }
        }
    }

    private func save() {
        guard !name.isEmpty, !draft.picked.isEmpty else { return }
        var g = group
        g.name = String(name.prefix(40)); g.channels = draft.picked
        onSave(g); dismiss()
    }
}
