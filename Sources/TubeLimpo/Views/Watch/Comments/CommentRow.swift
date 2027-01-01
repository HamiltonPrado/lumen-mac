import SwiftUI

struct CommentRow: View {
    @EnvironmentObject var browser: Browser
    let comment: Comment
    @ObservedObject var model: CommentsModel
    var isReply = false
    /// Coluna dos Shorts: letra mais pequena e "Responder" só com o rato em cima
    var compact = false
    @StateObject private var hover = HoverState()
    @StateObject private var replying = ExpandState()

    /// Sem gostos nem respostas, "Responder" fica sempre à vista: escondido, deixava uma linha vazia
    private var aloneInRow: Bool {
        let likes = comment.likes.trimmingCharacters(in: .whitespaces)
        return (likes.isEmpty || likes == "0") && (comment.replyCount == 0 || comment.replyToken == nil)
    }

    var body: some View {
        HStack(alignment: .top, spacing: compact ? 10 : 12) {
            ChannelAvatar(url: comment.avatar, name: comment.author.trimmingCharacters(in: CharacterSet(charactersIn: "@")),
                          size: compact ? (isReply ? 22 : 28) : isReply ? AvatarSize.row : AvatarSize.card)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.author)
                        .font(.system(size: compact ? 12 : 13, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, comment.creator ? 8 : 0)
                        .padding(.vertical, comment.creator ? 2 : 0)
                        .background(comment.creator ? Color.accentColor.opacity(0.18) : .clear, in: Capsule())
                        .foregroundStyle(comment.creator ? Color.accentColor : .secondary)
                        .help(comment.creator ? L("Autor do vídeo") : "")
                    if comment.verified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Verificado")
                    }
                    Text(comment.time)
                        .font(.system(size: compact ? 11 : 12))
                        .foregroundStyle(compact ? .tertiary : .secondary)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
                ExpandableText(text: comment.text, size: compact ? 13 : 14)
                    .frame(maxWidth: 720, alignment: .leading)   // linhas mais compridas cansam

                HStack(spacing: 16) {
                    let likes = comment.likes.trimmingCharacters(in: .whitespaces)
                    if !likes.isEmpty, likes != "0" {
                        Label(likes, systemImage: "hand.thumbsup")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("\(likes) gostos")
                    }
                    if comment.replyCount > 0, comment.replyToken != nil, !isReply {
                        let open = model.replies[comment.id] != nil
                        Button {
                            withAnimation(.smooth(duration: 0.25)) { model.toggleReplies(comment) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.down")
                                    .rotationEffect(.degrees(open ? 180 : 0))
                                Text(open ? (compact ? L("Esconder") : L("Esconder respostas"))
                                     : comment.replyCount == 1 ? L("Ver 1 resposta") : L("Ver %lld respostas", comment.replyCount))
                                    .lineLimit(1)
                                    .contentTransition(.opacity)
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        if model.loadingReplies.contains(comment.id) { ProgressView().controlSize(.mini) }
                    }
                    if !isReply, browser.home.loggedIn, comment.author != "Tu", model.canReply(to: comment) {
                        Button("Responder") {
                            withAnimation(.smooth(duration: 0.2)) { replying.expanded.toggle() }
                            model.preparePosting(store: browser.webView.configuration.websiteDataStore)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .opacity(!compact || hover.on || replying.expanded || aloneInRow ? 1 : 0)   // guarda o lugar: a linha não salta
                    }
                }
                .padding(.top, 2)

                if replying.expanded {
                    CommentComposer(placeholder: L("Responder a %@…", comment.author), button: L("Responder"), startOpen: true, compact: compact) { text in
                        let ok = await model.reply(to: comment, text, store: browser.webView.configuration.websiteDataStore)
                        if ok { withAnimation(.smooth(duration: 0.2)) { replying.expanded = false } }
                        return ok
                    } onStart: {} onCancel: {
                        withAnimation(.smooth(duration: 0.2)) { replying.expanded = false }
                    }
                    .padding(.top, 4)
                    .transition(.opacity)
                }

                if let rs = model.replies[comment.id], !isReply {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(rs) { CommentRow(comment: $0, model: model, isReply: true, compact: compact) }
                    }
                    .padding(.top, 8)
                    // linha do fio: liga as respostas ao comentário, por baixo da foto dele
                    .overlay(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.1))
                            .frame(width: 2)
                            .padding(.vertical, 6)
                            .offset(x: compact ? -25 : -31)
                    }
                    .transition(.opacity.combined(with: .offset(y: -6)))
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { h in if compact { withAnimation(.smooth(duration: 0.15)) { hover.on = h } } }
        .accessibilityElement(children: .contain)
    }
}

/// Texto que corta em 4 linhas, com "Mostrar mais".
struct ExpandableText: View {
    let text: String
    var size: CGFloat = 14
    @StateObject private var state = ExpandState()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.system(size: size))
                .lineSpacing(2.5)
                .lineLimit(state.expanded ? nil : 4)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if text.count > 260 || text.filter({ $0 == "\n" }).count > 3 {
                Button(state.expanded ? "Mostrar menos" : "Mostrar mais") {
                    withAnimation(.smooth(duration: 0.2)) { state.expanded.toggle() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            }
        }
    }
}

final class ExpandState: ObservableObject { @Published var expanded = false }
