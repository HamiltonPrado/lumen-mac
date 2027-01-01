import SwiftUI

/// O que aparece por cima do ecrã principal: avisos em cima, barras em baixo, sugestões da pesquisa.
extension ContentView {
    /// Avisos em cima, por baixo da barra de ferramentas (`top`: a altura dela)
    func topNotices(_ s: StageLayout, top: CGFloat) -> some View {
        // todos encostados ao topo, mesmo com dois à vista (um grupo simples centrava-os entre si)
        ZStack(alignment: .top) {
            LoadingBar(progress: browser.progress, isLoading: browser.isLoading && !browser.nativeVisible && !s.light)
                .padding(.top, top)
            UpdateBanner(checker: UpdateChecker.shared)
                .padding(.top, top + 12)
            if browser.offline {
                OfflineBanner(watching: browser.lightVideo != nil && !browser.isCastingYouTube)
                    .padding(.top, top + 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            LimitNotice().padding(.top, top + 12)
            SecurityKeyHint()
                .padding(.top, top + 12)
                .animation(.smooth(duration: 0.25), value: browser.url)
        }
    }

    /// Uma barra de cada vez: seleção, TV, continuar a ver ou fila
    @ViewBuilder func bottomBar(_ s: StageLayout) -> some View {
        if browser.selection != nil, browser.nativeVisible {
            // com o mini-leitor em baixo, a barra fica no espaço ao lado dele
            let atBottom = browser.miniPlayer && browser.lightVideo != nil && browser.miniCorner.vertical == .bottom
            let left = browser.miniCorner.horizontal == .leading
            SelectionBar(link: browser.tv)
                .frame(maxWidth: .infinity)
                .padding(atBottom && left ? .leading : .trailing, atBottom ? s.miniW + 24 : 0)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let tv = browser.castingTo, !s.light {
            if !browser.showTVRemote {   // com o comando aberto em cima, seria o mesmo duas vezes
                CastBar(link: browser.tv, tv: tv, width: s.size.width)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        } else if let saved = browser.continueOffer, browser.showingHome, browser.lightVideo == nil {
            ContinueBar(saved: saved)
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if !browser.userQueue.isEmpty, !browser.queueBarHidden, browser.showingHome, browser.lightVideo == nil {
            QueueBar()
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Confirmação curta ("TV associada"…)
    @ViewBuilder func toast(top: CGFloat) -> some View {
        if let t = browser.toast {
            Label(t, systemImage: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: .capsule)
                .padding(.top, top + (browser.offline ? 56 : 12))   // por baixo do aviso sem rede
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    /// A arrastar um link por cima da janela
    @ViewBuilder var dropHint: some View {
        if browser.dropTargeted {
            RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor, lineWidth: 4)
                .overlay {
                    Label("Larga para abrir", systemImage: "link")
                        .font(.system(size: 17, weight: .semibold))
                        .padding(.horizontal, 20).padding(.vertical, 12)
                        .glassEffect(.regular, in: .capsule)
                }
                .padding(6)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    /// Por baixo do campo de pesquisa
    @ViewBuilder var searchSuggestionList: some View {
        if !suggest.personal.isEmpty {
            Section("Do teu histórico") {
                ForEach(suggest.personal) { v in SuggestVideoRow(video: v) { pick(video: v) } }
            }
        }
        if !suggest.recents.isEmpty {
            Section("Pesquisas recentes") {
                ForEach(suggest.recents, id: \.self) { t in
                    Button { pick(text: t) } label: { Label(t, systemImage: "clock.arrow.circlepath") }
                }
            }
        }
        if !suggest.videos.isEmpty {
            Section("Vídeos") {
                ForEach(suggest.videos) { v in SuggestVideoRow(video: v) { pick(video: v) } }
            }
        }
        if !suggest.texts.isEmpty {
            Section("Sugestões") {
                ForEach(suggest.texts, id: \.self) { t in
                    Button { pick(text: t) } label: { Label(t, systemImage: "magnifyingglass") }
                }
            }
        }
        if !suggest.channels.isEmpty {
            Section("Canais") {
                ForEach(suggest.channels) { c in
                    Button {
                        suggest.clear(); browser.focusSearch = false
                        browser.openChannel(c.path, name: c.name)
                    } label: {
                        HStack(spacing: 8) {
                            Group {
                                if let a = c.avatar { RemoteImage(urls: [a], maxPixel: 64) }
                                else { Circle().fill(.primary.opacity(0.1)) }
                            }
                            .frame(width: 24, height: 24)
                            .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 0) {
                                Text(c.name).lineLimit(1)
                                Text([c.handle, c.subscribers].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
    }

    private func pick(video v: Video) {
        suggest.clear(); browser.focusSearch = false
        browser.open(v)
    }

    private func pick(text t: String) {
        suggest.clear(); browser.query = t; browser.focusSearch = false
        browser.search(t)
    }
}
