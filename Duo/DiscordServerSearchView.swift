import SwiftUI

/// Searches the selected server's messages through Discord.
struct DiscordServerSearchView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let guild: DiscordGuild
    let onOpenConversation: (DiscordConversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [DiscordGuildSearchResult] = []
    @State private var isLoading = false
    @State private var hasSearched = false
    @State private var errorMessage: String?
    @State private var openingResultID: String?
    @State private var searchToken = UUID()
    @State private var debounceTask: Task<Void, Never>?

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                content
            }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
                }
            }
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search \(guild.name)"
            )
            .onSubmit(of: .search) {
                debounceTask?.cancel()
                guard !trimmedQuery.isEmpty else { return }
                let current = query
                Task { @MainActor in
                    await search(current)
                }
            }
            .onChange(of: query) { _, newValue in
                scheduleSearch(for: newValue)
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .onDisappear {
            debounceTask?.cancel()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView("Searching")
                .tint(DiscordTheme.accent)
                .foregroundStyle(DiscordTheme.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(DiscordTheme.danger)

                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)

                if !trimmedQuery.isEmpty {
                    Button("Retry") {
                        let current = query
                        Task { @MainActor in
                            await search(current)
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(DiscordTheme.accent)
                }
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if hasSearched, results.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.title3)
                    .foregroundStyle(DiscordTheme.subtle)

                Text("No messages in \(guild.name) match “\(trimmedQuery)”.")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if results.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "text.magnifyingglass")
                    .font(.title3)
                    .foregroundStyle(DiscordTheme.subtle)

                Text("Search messages in \(guild.name).")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(results) { result in
                        Button {
                            open(result)
                        } label: {
                            DiscordSearchResultRow(
                                result: result,
                                query: trimmedQuery
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(openingResultID != nil)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func scheduleSearch(for rawQuery: String) {
        debounceTask?.cancel()

        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchToken = UUID()
            results = []
            errorMessage = nil
            isLoading = false
            hasSearched = false
            return
        }

        debounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            await search(rawQuery)
        }
    }

    @MainActor
    private func search(_ rawQuery: String) async {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = UUID()
        searchToken = token

        guard !trimmed.isEmpty else {
            results = []
            errorMessage = nil
            isLoading = false
            hasSearched = false
            return
        }

        isLoading = true
        hasSearched = true
        errorMessage = nil
        results = []

        do {
            let found = try await session.searchGuildMessages(
                guildID: guild.id,
                query: trimmed
            )
            guard searchToken == token else { return }
            results = found
            errorMessage = nil
        } catch {
            guard searchToken == token else { return }
            results = []
            errorMessage = error.localizedDescription
        }

        if searchToken == token {
            isLoading = false
        }
    }

    private func open(_ result: DiscordGuildSearchResult) {
        guard openingResultID == nil else { return }
        openingResultID = result.id

        Task { @MainActor in
            guard let conversation = await session.conversationForSearchResult(
                result,
                guildID: guild.id
            ) else {
                openingResultID = nil
                errorMessage = "Couldn’t open that channel."
                return
            }

            session.showMessage(result.message, in: conversation)
            session.requestMessageJump(
                channelID: conversation.id,
                messageID: result.message.id
            )
            openingResultID = nil
            onOpenConversation(conversation)
            dismiss()
        }
    }
}

private struct DiscordSearchResultRow: View {
    let result: DiscordGuildSearchResult
    let query: String

    private var snippet: String {
        let text = result.message.previewText
        guard !text.isEmpty else { return "No text" }

        let maxLength = 160
        guard text.count > maxLength else { return text }

        if let match = text.range(
            of: query,
            options: [.caseInsensitive, .diacriticInsensitive]
        ) {
            let matchOffset = text.distance(from: text.startIndex, to: match.lowerBound)
            let startOffset = max(0, matchOffset - 40)
            let startIndex = text.index(text.startIndex, offsetBy: startOffset)
            let remaining = text.distance(from: startIndex, to: text.endIndex)
            let endIndex = text.index(
                startIndex,
                offsetBy: min(maxLength, remaining)
            )
            var value = String(text[startIndex..<endIndex])
            if startOffset > 0 {
                value = "…" + value
            }
            if endIndex < text.endIndex {
                value += "…"
            }
            return value
        }

        return String(text.prefix(maxLength)) + "…"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            DiscordAvatar(
                url: result.message.author.avatarURL,
                name: result.message.author.displayName,
                size: 36
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(result.message.author.displayName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    Text(DiscordTimestamp.timestampLabel(result.message.timestamp))
                        .font(.system(size: 11))
                        .foregroundStyle(DiscordTheme.subtle)
                        .lineLimit(1)

                    Spacer(minLength: 0)
                }

                HStack(spacing: 4) {
                    Image(systemName: "number")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(DiscordTheme.subtle)

                    Text(result.channelName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DiscordTheme.accent)
                        .lineLimit(1)
                }

                Text(snippet)
                    .font(.system(size: 14))
                    .foregroundStyle(DiscordTheme.muted)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
        .contentShape(Rectangle())
        .accessibilityLabel(
            "\(result.message.author.displayName) in \(result.channelName): \(snippet)"
        )
    }
}
