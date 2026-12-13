import SwiftUI

/// Botões que usam a conta: só aparecem com sessão iniciada e depois de se saber o estado.
enum AccountButtons {
    /// "Subscrever" (destacado) / "Subscrito" (discreto), ao lado do canal.
    struct Subscribe: View {
        @EnvironmentObject var browser: Browser
        @ObservedObject var model: VideoActionsModel
        let videoId: String

        var body: some View {
            if let s = model.state, s.videoId == videoId, s.channelId != nil {
                Group {
                    if s.subscribed {
                        Button { browser.toggleSubscribe() } label: {
                            Label("Subscrito", systemImage: "bell.fill")
                        }
                        .buttonStyle(.bordered)
                        .help("Cancelar a subscrição")
                    } else {
                        // cápsula própria (o estilo "destacado" não aceita a cor primária e ficava invisível)
                        Button { browser.toggleSubscribe() } label: {
                            Text("Subscrever")
                                .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                                .padding(.horizontal, 14)
                                .frame(height: 30)
                                .background(Color(nsColor: .labelColor), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(CardPressStyle())
                        .help("Subscrever este canal")
                    }
                }
                .controlSize(.large)
                .buttonBorderShape(.capsule)
                .fontWeight(.semibold)
                .disabled(model.busy)
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
    }

    /// Gosto com a contagem ("👍 19 mil"); cheio quando já gostaste.
    struct Like: View {
        @EnvironmentObject var browser: Browser
        @ObservedObject var model: VideoActionsModel
        let videoId: String

        var body: some View {
            if let s = model.state, s.videoId == videoId {
                Button { browser.toggleLike() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: s.liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                            .foregroundStyle(s.liked ? Color.accentColor : Color.primary)
                            .symbolEffect(.bounce, value: s.liked)
                            .contentTransition(.symbolEffect(.replace))
                        if !s.likeCount.isEmpty {
                            Text(s.likeCount).monospacedDigit().contentTransition(.numericText())
                        }
                    }
                }
                .tint(s.liked ? .accentColor : nil)
                .disabled(model.busy)
                .help(s.liked ? L("Retirar o gosto") : L("Gosto"))
                .accessibilityLabel(s.liked ? L("Gosto, ativo") : L("Gosto"))
                .accessibilityValue(s.likeCount)
                .transition(.opacity)
            }
        }
    }
}
