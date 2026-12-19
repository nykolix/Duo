import PhotosUI
import SwiftUI
import UIKit

struct DiscordChatView: View {
    @ObservedObject var session: DiscordSession
    let conversation: DiscordConversation

    @State private var draft = ""
    @State private var isSending = false
    @State private var replyTarget: DiscordMessage?
    @State private var reactionTarget: DiscordMessage?
    @State private var photoItem: PhotosPickerItem?
    @State private var pendingPhoto: PendingPhoto?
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
        .sheet(item: $reactionTarget) { target in
            ReactionPickerView { emoji in
                reactionTarget = nil

                Task { @MainActor in
                    _ = await session.toggleReaction(
                        emoji,
                        on: target,
                        in: conversation
                    )
                }
            }
        }
        .onChange(of: photoItem) { _, item in
            Task { @MainActor in
                await loadPhoto(item)
            }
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
                            DiscordMessageRow(
                                message: message,
                                onReply: {
                                    replyTarget = message
                                    composerFocused = true
                                },
                                onToggleReaction: { emoji in
                                    Task { @MainActor in
                                        _ = await session.toggleReaction(
                                            emoji,
                                            on: message,
                                            in: conversation
                                        )
                                    }
                                },
                                onAddReaction: {
                                    reactionTarget = message
                                }
                            )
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
        VStack(spacing: 0) {
            if let replyTarget {
                replyBanner(replyTarget)
            }

            if let pendingPhoto {
                attachmentPreview(pendingPhoto)
            }

            HStack(alignment: .bottom, spacing: 8) {
                PhotosPicker(
                    selection: $photoItem,
                    matching: .images
                ) {
                    Image(systemName: "photo")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(DiscordTheme.muted)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(DiscordTheme.input)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add photo")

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
                .disabled(!canSend)
                .opacity(canSend ? 1 : 0.45)
                .accessibilityLabel("Send message")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(DiscordTheme.sidebar)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(DiscordTheme.divider)
                .frame(height: 1)
        }
    }

    private var canSend: Bool {
        !isSending && (
            !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            pendingPhoto != nil
        )
    }

    private func attachmentPreview(_ photo: PendingPhoto) -> some View {
        HStack(spacing: 10) {
            Image(uiImage: photo.image)
                .resizable()
                .scaledToFill()
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(photo.filename)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)
                Text("Photo ready to upload")
                    .font(.caption2)
                    .foregroundStyle(DiscordTheme.muted)
            }

            Spacer()

            Button {
                pendingPhoto = nil
                photoItem = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DiscordTheme.muted)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove photo")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(DiscordTheme.rail)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DiscordTheme.divider)
                .frame(height: 1)
        }
    }

    private func replyBanner(_ target: DiscordMessage) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .font(.caption)
                .foregroundStyle(DiscordTheme.accent)

            VStack(alignment: .leading, spacing: 1) {
                Text("Replying to \(target.author.displayName)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)
                if !target.content.isEmpty {
                    Text(target.content)
                        .font(.caption2)
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                replyTarget = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(DiscordTheme.muted)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel reply")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(DiscordTheme.rail)
        .overlay(alignment: .bottom) {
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
        let photo = pendingPhoto
        let attachment = photo.map {
            DiscordPendingAttachment(
                data: $0.data,
                filename: $0.filename,
                mimeType: $0.mimeType
            )
        }

        guard (!text.isEmpty || attachment != nil), !isSending else { return }

        isSending = true
        draft = ""
        pendingPhoto = nil
        photoItem = nil

        Task { @MainActor in
            let sent = await session.sendMessage(
                text,
                in: conversation,
                replyingTo: replyTarget,
                attachment: attachment
            )
            isSending = false
            if sent {
                replyTarget = nil
            } else {
                draft = text
                if pendingPhoto == nil {
                    pendingPhoto = photo
                }
            }
        }
    }

    @MainActor
    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }

        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpegData = image.jpegData(compressionQuality: 0.85) else {
                pendingPhoto = nil
                return
            }

            pendingPhoto = PendingPhoto(
                data: jpegData,
                image: image,
                filename: "photo.jpg"
            )
        } catch {
            pendingPhoto = nil
        }
    }
}

private struct PendingPhoto: Identifiable {
    let id = UUID()
    let data: Data
    let image: UIImage
    let filename: String

    var mimeType: String {
        "image/jpeg"
    }
}

private struct DiscordMessageRow: View {
    let message: DiscordMessage
    let onReply: () -> Void
    let onToggleReaction: (String) -> Void
    let onAddReaction: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            DiscordAvatar(
                url: message.author.avatarURL,
                name: message.author.displayName,
                size: 38
            )

            VStack(alignment: .leading, spacing: 4) {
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

                if let attachments = message.attachments, !attachments.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(attachments) { attachment in
                            attachmentView(attachment)
                        }
                    }
                    .padding(.top, 2)
                }

                if let reactions = message.reactions, !reactions.isEmpty {
                    reactionBar(reactions)
                }
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                onReply()
            } label: {
                Label("Reply", systemImage: "arrowshape.turn.up.left")
            }

            Button {
                onAddReaction()
            } label: {
                Label("Add Reaction", systemImage: "face.smiling")
            }
        }
    }

    @ViewBuilder
    private func attachmentView(_ attachment: DiscordAttachment) -> some View {
        if let url = attachment.imageURL {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 300, maxHeight: 320, alignment: .leading)
                        .clipShape(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                case .empty:
                    ProgressView()
                        .tint(DiscordTheme.accent)
                        .frame(width: 160, height: 120)
                case .failure:
                    attachmentFallback(attachment)
                @unknown default:
                    attachmentFallback(attachment)
                }
            }
        } else {
            attachmentFallback(attachment)
        }
    }

    private func attachmentFallback(_ attachment: DiscordAttachment) -> some View {
        Label(attachment.filename, systemImage: "photo")
            .font(.caption)
            .foregroundStyle(DiscordTheme.muted)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                DiscordTheme.input,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
    }

    private func reactionBar(_ reactions: [DiscordReaction]) -> some View {
        HStack(spacing: 5) {
            ForEach(reactions) { reaction in
                Button {
                    onToggleReaction(reaction.emoji.apiValue)
                } label: {
                    HStack(spacing: 3) {
                        Text(reaction.emoji.display)
                            .font(.subheadline)
                        Text("\(reaction.count)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(
                                reaction.me ? DiscordTheme.text : DiscordTheme.muted
                            )
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(
                                reaction.me
                                    ? DiscordTheme.accent.opacity(0.24)
                                    : DiscordTheme.input
                            )
                    )
                    .overlay {
                        Capsule()
                            .stroke(
                                reaction.me ? DiscordTheme.accent : Color.clear,
                                lineWidth: 1
                            )
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    "\(reaction.emoji.display), \(reaction.count) reactions"
                )
            }

            Button {
                onAddReaction()
            } label: {
                Image(systemName: "face.smiling")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DiscordTheme.muted)
                    .frame(width: 26, height: 24)
                    .background(DiscordTheme.input, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add reaction")
        }
        .padding(.top, 2)
    }
}

private struct ReactionPickerView: View {
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var customEmoji = ""

    private let emojis = [
        "👍", "❤️", "😂", "🔥", "🎉", "😮",
        "😢", "😡", "👀", "🙏", "✅", "❌",
        "💯", "🤔", "👏", "🥳", "😍", "🤯",
        "😭", "😅", "🙌", "💜", "⭐️", "👌"
    ]

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 12),
        count: 6
    )

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        TextField("Type any emoji", text: $customEmoji)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(DiscordTheme.input)
                            )
                            .foregroundStyle(DiscordTheme.text)

                        Button("Add") {
                            let emoji = customEmoji.trimmingCharacters(
                                in: .whitespacesAndNewlines
                            )
                            guard !emoji.isEmpty else { return }
                            onSelect(emoji)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DiscordTheme.accent)
                        .disabled(
                            customEmoji.trimmingCharacters(
                                in: .whitespacesAndNewlines
                            ).isEmpty
                        )
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)

                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(emojis, id: \.self) { emoji in
                            Button {
                                onSelect(emoji)
                            } label: {
                                Text(emoji)
                                    .font(.system(size: 28))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .background(
                                DiscordTheme.input,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Add Reaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
