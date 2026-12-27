import SwiftUI

private enum DiscordRecentEmojiStore {
    private static let defaultsKey = "UnoRecentEmojis"
    private static let maxCount = 24

    static func load() -> [String] {
        let stored = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
        var seen = Set<String>()
        var sanitized: [String] = []

        for value in stored {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            sanitized.append(trimmed)
            if sanitized.count == maxCount { break }
        }

        return sanitized
    }

    static func save(_ emojis: [String]) {
        UserDefaults.standard.set(emojis, forKey: defaultsKey)
    }

    static func recording(_ emoji: String, in existing: [String]) -> [String] {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return existing }

        var updated = existing.filter { $0 != trimmed }
        updated.insert(trimmed, at: 0)
        return Array(updated.prefix(maxCount))
    }
}

private func discordCustomEmojiParts(_ value: String) -> (name: String, id: String)? {
    let parts = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2 else { return nil }

    let name = String(parts[0])
    let id = String(parts[1])
    guard !name.isEmpty, UInt64(id) != nil else { return nil }
    return (name, id)
}

private struct DiscordRecentEmojiLabel: View {
    let emoji: String

    var body: some View {
        if let custom = discordCustomEmojiParts(emoji),
           let url = URL(string: "https://cdn.discordapp.com/emojis/\(custom.id).png?size=48") {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFit()
                } else {
                    Text(custom.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
            .frame(width: 30, height: 30)
        } else {
            Text(emoji)
                .font(.system(size: 27))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
        }
    }
}

private struct DiscordEmojiChoice: Identifiable {
    let emoji: String
    let keywords: String

    var id: String {
        emoji
    }
}

struct DiscordEmojiPickerView: View {
    let title: String
    let allowsCustomEmoji: Bool
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var theme = DiscordThemeManager.shared
    @State private var query = ""
    @State private var customEmoji = ""
    @State private var recentEmojis: [String] = DiscordRecentEmojiStore.load()
    @FocusState private var searchFocused: Bool

    init(
        title: String = "Add Reaction",
        allowsCustomEmoji: Bool = true,
        onSelect: @escaping (String) -> Void
    ) {
        self.title = title
        self.allowsCustomEmoji = allowsCustomEmoji
        self.onSelect = onSelect
    }

    private let choices: [DiscordEmojiChoice] = [
        DiscordEmojiChoice(emoji: "👍", keywords: "thumbs up like yes approve"),
        DiscordEmojiChoice(emoji: "👎", keywords: "thumbs down dislike no"),
        DiscordEmojiChoice(emoji: "❤️", keywords: "heart love red"),
        DiscordEmojiChoice(emoji: "🔥", keywords: "fire hot flame lit"),
        DiscordEmojiChoice(emoji: "😂", keywords: "joy laugh tears funny lol"),
        DiscordEmojiChoice(emoji: "🎉", keywords: "party tada celebrate"),
        DiscordEmojiChoice(emoji: "😮", keywords: "surprised wow open mouth"),
        DiscordEmojiChoice(emoji: "😢", keywords: "cry sad tear"),
        DiscordEmojiChoice(emoji: "😡", keywords: "angry mad rage"),
        DiscordEmojiChoice(emoji: "👀", keywords: "eyes look see watching"),
        DiscordEmojiChoice(emoji: "🙏", keywords: "pray thanks please"),
        DiscordEmojiChoice(emoji: "✅", keywords: "check yes done"),
        DiscordEmojiChoice(emoji: "❌", keywords: "x no cross"),
        DiscordEmojiChoice(emoji: "💯", keywords: "hundred 100 perfect"),
        DiscordEmojiChoice(emoji: "🤔", keywords: "thinking hmm"),
        DiscordEmojiChoice(emoji: "👏", keywords: "clap applause bravo"),
        DiscordEmojiChoice(emoji: "🥳", keywords: "party face celebrate"),
        DiscordEmojiChoice(emoji: "😍", keywords: "love heart eyes"),
        DiscordEmojiChoice(emoji: "🤯", keywords: "mind blown exploding head"),
        DiscordEmojiChoice(emoji: "😭", keywords: "sob cry loudly"),
        DiscordEmojiChoice(emoji: "😅", keywords: "sweat smile nervous"),
        DiscordEmojiChoice(emoji: "🙌", keywords: "raised hands hooray"),
        DiscordEmojiChoice(emoji: "💜", keywords: "purple heart love"),
        DiscordEmojiChoice(emoji: "⭐", keywords: "star favorite"),
        DiscordEmojiChoice(emoji: "👌", keywords: "ok okay perfect"),
        DiscordEmojiChoice(emoji: "🤣", keywords: "rofl rolling laugh"),
        DiscordEmojiChoice(emoji: "😎", keywords: "cool sunglasses"),
        DiscordEmojiChoice(emoji: "🥺", keywords: "pleading puppy eyes"),
        DiscordEmojiChoice(emoji: "😤", keywords: "triumph huff"),
        DiscordEmojiChoice(emoji: "🫡", keywords: "salute yes sir"),
        DiscordEmojiChoice(emoji: "🤝", keywords: "handshake deal"),
        DiscordEmojiChoice(emoji: "👑", keywords: "crown king queen"),
        DiscordEmojiChoice(emoji: "💀", keywords: "skull dead"),
        DiscordEmojiChoice(emoji: "🤡", keywords: "clown"),
        DiscordEmojiChoice(emoji: "👻", keywords: "ghost boo"),
        DiscordEmojiChoice(emoji: "🎮", keywords: "game controller gaming"),
        DiscordEmojiChoice(emoji: "🎵", keywords: "music note song"),
        DiscordEmojiChoice(emoji: "🍕", keywords: "pizza food"),
        DiscordEmojiChoice(emoji: "☕", keywords: "coffee tea"),
        DiscordEmojiChoice(emoji: "🌙", keywords: "moon night"),
        DiscordEmojiChoice(emoji: "✨", keywords: "sparkles shiny"),
        DiscordEmojiChoice(emoji: "🤓", keywords: "nerd glasses"),
        DiscordEmojiChoice(emoji: "😴", keywords: "sleep tired"),
        DiscordEmojiChoice(emoji: "🤷", keywords: "shrug whatever"),
        DiscordEmojiChoice(emoji: "💪", keywords: "flex strong"),
        DiscordEmojiChoice(emoji: "🫶", keywords: "heart hands love"),
        DiscordEmojiChoice(emoji: "🎯", keywords: "target bullseye")
    ]

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredChoices: [DiscordEmojiChoice] {
        guard !trimmedQuery.isEmpty else { return choices }

        let lowered = trimmedQuery.lowercased()
        return choices.filter { choice in
            choice.emoji.contains(trimmedQuery) ||
            choice.keywords.localizedCaseInsensitiveContains(lowered)
        }
    }

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 6),
        count: 7
    )

    private var recentEmojiSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recently Used")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(DiscordTheme.muted)

                Spacer()

                Button("Clear") {
                    clearRecentEmojis()
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DiscordTheme.accent)
                .buttonStyle(.plain)
                .accessibilityLabel("Clear recently used emojis")
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(recentEmojis, id: \.self) { emoji in
                    Button {
                        chooseEmoji(emoji)
                    } label: {
                        DiscordRecentEmojiLabel(emoji: emoji)
                            .frame(width: 42, height: 42)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "Recently used \(discordCustomEmojiParts(emoji)?.name ?? emoji)"
                    )
                    .contextMenu {
                        Button(role: .destructive) {
                            removeRecentEmoji(emoji)
                        } label: {
                            Label("Remove from Recently Used", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private func chooseEmoji(_ emoji: String) {
        recentEmojis = DiscordRecentEmojiStore.recording(emoji, in: recentEmojis)
        DiscordRecentEmojiStore.save(recentEmojis)
        onSelect(emoji)
    }

    private func removeRecentEmoji(_ emoji: String) {
        recentEmojis.removeAll { $0 == emoji }
        DiscordRecentEmojiStore.save(recentEmojis)
    }

    private func clearRecentEmojis() {
        recentEmojis = []
        DiscordRecentEmojiStore.save(recentEmojis)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DiscordTheme.subtle)

                        TextField("Find the perfect emoji", text: $query)
                            .textFieldStyle(.plain)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($searchFocused)
                            .foregroundStyle(DiscordTheme.text)
                            .tint(DiscordTheme.accent)

                        if !query.isEmpty {
                            Button {
                                query = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(DiscordTheme.subtle)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )

                    if trimmedQuery.isEmpty, !recentEmojis.isEmpty {
                        recentEmojiSection
                    }

                    if filteredChoices.isEmpty {
                        Text("No emojis found.")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                    } else {
                        LazyVGrid(columns: columns, spacing: 6) {
                            ForEach(filteredChoices) { choice in
                                Button {
                                    chooseEmoji(choice.emoji)
                                } label: {
                                    Text(choice.emoji)
                                        .font(.system(size: 27))
                                        .frame(width: 42, height: 42)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(choice.keywords)
                            }
                        }
                    }

                    if allowsCustomEmoji {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Use any emoji")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(DiscordTheme.muted)

                            HStack(spacing: 8) {
                                TextField("Emoji or name:id", text: $customEmoji)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .foregroundStyle(DiscordTheme.text)
                                    .tint(DiscordTheme.accent)
                                    .padding(.horizontal, 12)
                                    .frame(height: 42)
                                    .background(
                                        DiscordTheme.surface,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )

                                Button("Add") {
                                    let emoji = customEmoji.trimmingCharacters(
                                        in: .whitespacesAndNewlines
                                    )
                                    guard !emoji.isEmpty else { return }
                                    chooseEmoji(emoji)
                                }
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 64, height: 42)
                                .background(
                                    DiscordTheme.accent,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .buttonStyle(.plain)
                                .disabled(
                                    customEmoji.trimmingCharacters(
                                        in: .whitespacesAndNewlines
                                    ).isEmpty
                                )
                                .opacity(
                                    customEmoji.trimmingCharacters(
                                        in: .whitespacesAndNewlines
                                    ).isEmpty ? 0.5 : 1
                                )
                            }
                        }
                        .padding(.top, 6)
                    }
                }
                .padding(16)
            }
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
    }
}
