import SwiftUI

struct DiscordChatView: View {
    @ObservedObject var session: DiscordSession
    let conversation: DiscordConversation

    @State private var draft = ""
    @State private var isSending = false
    @FocusState private var composerFocused: Bool

    private var messages: [DiscordMessage] {
        session.messages(for: conversation.id)
    }

    private var messageError: String? {
        session.messageError(for: conversation.id)
    }

    private var isLoadingMessages: Bool {
        session.isLoadingMessages(for: conversation.id)
    }

    var body: some View {
        ZStack {
            DiscordTheme.chat.ignoresSafeArea()

            VStack(spacing: 0) {
                messageList

                if let error = messageError, !messages.isEmpty {
                    errorBanner(error)
                }

                composer
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                header
            }
        }
        .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar(.visible, for: .navigationBar)
        .task {
            await session.loadMessages(for: conversation)
        }
        .onAppear {
            session.setActiveChannel(conversation.id)
            session.startLiveGatewayIfNeeded()
        }
        .onDisappear {
            session.clearActiveChannel(conversation.id)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if conversation.kind == .textChannel {
                Image(systemName: "number")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DiscordTheme.muted)
            } else {
                DiscordAvatar(
                    url: conversation.avatarURL,
                    name: conversation.title,
                    size: 26
                )
            }

            Text(conversation.title)
                .font(.headline)
                .foregroundStyle(DiscordTheme.text)
                .lineLimit(1)
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if isLoadingMessages && messages.isEmpty {
                        ProgressView()
                            .tint(DiscordTheme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if let error = messageError, messages.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.title2)
                                .foregroundStyle(DiscordTheme.danger)
                            Text(error)
                                .font(.subheadline)
                                .foregroundStyle(DiscordTheme.muted)
                                .multilineTextAlignment(.center)
                            Button("Retry") {
                                Task {
                                    await session.loadMessages(for: conversation)
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(DiscordTheme.accent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    } else if messages.isEmpty {
                        Text("No messages yet.")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else {
                        ForEach(messages) { message in
                            DiscordMessageRow(message: message)
                                .id(message.id)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
            .onChange(of: messages.last?.id) { _, newID in
                guard let newID else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(newID, anchor: .bottom)
                }
            }
            .onAppear {
                if let id = messages.last?.id {
                    proxy.scrollTo(id, anchor: .bottom)
                }
            }
        }
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DiscordTheme.danger)
            Text(text)
                .font(.caption)
                .foregroundStyle(DiscordTheme.text)
                .lineLimit(2)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(DiscordTheme.rail)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(messagePlaceholder, text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .focused($composerFocused)
                .foregroundStyle(DiscordTheme.text)
                .tint(DiscordTheme.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(DiscordTheme.input)
                )
                .submitLabel(.send)
                .onSubmit {
                    send()
                }

            Button {
                send()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(DiscordTheme.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(isSending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(isSending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
            .accessibilityLabel("Send message")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(DiscordTheme.sidebar)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(DiscordTheme.divider)
                .frame(height: 1)
        }
    }

    private var messagePlaceholder: String {
        conversation.kind == .textChannel
            ? "Message #\(conversation.title)"
            : "Message \(conversation.title)"
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }

        isSending = true
        draft = ""

        Task { @MainActor in
            let sent = await session.sendMessage(text, in: conversation)
            isSending = false
            if !sent {
                draft = text
            }
        }
    }
}

private struct DiscordMessageRow: View {
    let message: DiscordMessage

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            DiscordAvatar(
                url: message.author.avatarURL,
                name: message.author.displayName,
                size: 38
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(message.author.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    Text(DiscordTimestamp.shortTime(message.timestamp))
                        .font(.caption2)
                        .foregroundStyle(DiscordTheme.muted)
                }

                if !message.content.isEmpty {
                    Text(message.content)
                        .font(.subheadline)
                        .foregroundStyle(DiscordTheme.text)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
