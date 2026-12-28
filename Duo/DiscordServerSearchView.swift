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
    @State private var channelFilter: DiscordSearchChannelFilter?
    @State private var authorFilter: DiscordSearchAuthorFilter?
    @State private var showChannelPicker = false
    @State private var showAuthorPicker = false
    @State private var recentSearches: [String] = DiscordRecentSearchStore.load()
    @State private var skipNextDebounce = false

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasActiveFilters: Bool {
        channelFilter != nil || authorFilter != nil
    }

    private var hasSearchCriteria: Bool {
        !trimmedQuery.isEmpty || hasActiveFilters
    }

    private var emptyStateMessage: String {
        let hasQuery = !trimmedQuery.isEmpty

        if let channelFilter, let authorFilter {
            if hasQuery {
                return "No messages from \(authorFilter.displayName) in #\(channelFilter.name) match “\(trimmedQuery)”."
            }
            return "No messages from \(authorFilter.displayName) in #\(channelFilter.name)."
        }
        if let channelFilter {
            if hasQuery {
                return "No messages in #\(channelFilter.name) match “\(trimmedQuery)”."
            }
            return "No messages in #\(channelFilter.name)."
        }
        if let authorFilter {
            if hasQuery {
                return "No messages from \(authorFilter.displayName) match “\(trimmedQuery)”."
            }
            return "No messages from \(authorFilter.displayName)."
        }
        return "No messages in \(guild.name) match “\(trimmedQuery)”."
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                VStack(spacing: 0) {
                    filterBar

                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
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
                guard hasSearchCriteria else { return }
                let current = query
                Task { @MainActor in
                    await search(current)
                }
            }
            .onChange(of: query) { _, newValue in
                scheduleSearch(for: newValue)
            }
            .onChange(of: channelFilter) { _, _ in
                filtersDidChange()
            }
            .onChange(of: authorFilter) { _, _ in
                filtersDidChange()
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .sheet(isPresented: $showChannelPicker) {
            DiscordSearchChannelPickerSheet(
                session: session,
                guild: guild,
                selectedChannelID: channelFilter?.id
            ) { filter in
                showChannelPicker = false
                channelFilter = filter
            }
        }
        .sheet(isPresented: $showAuthorPicker) {
            DiscordSearchAuthorPickerSheet(
                session: session,
                guild: guild,
                selectedAuthorID: authorFilter?.id
            ) { filter in
                showAuthorPicker = false
                authorFilter = filter
            }
        }
        .onDisappear {
            debounceTask?.cancel()
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(
                    icon: "number",
                    title: channelFilter.map { "#\($0.name)" } ?? "Any Channel",
                    isActive: channelFilter != nil,
                    accessibilityLabel: "Filter by channel",
                    action: { showChannelPicker = true },
                    clearAction: channelFilter.map { _ in { channelFilter = nil } }
                )

                filterChip(
                    icon: "person.fill",
                    title: authorFilter?.displayName ?? "Any Author",
                    isActive: authorFilter != nil,
                    accessibilityLabel: "Filter by author",
                    action: { showAuthorPicker = true },
                    clearAction: authorFilter.map { _ in { authorFilter = nil } }
                )

                if hasActiveFilters {
                    Button("Clear") {
                        channelFilter = nil
                        authorFilter = nil
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                    .accessibilityLabel("Clear filters")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    private func filterChip(
        icon: String,
        title: String,
        isActive: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void,
        clearAction: (() -> Void)?
    ) -> some View {
        HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))

                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(isActive ? DiscordTheme.accent : DiscordTheme.text)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(
                    isActive ? DiscordTheme.accent.opacity(0.18) : DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            isActive
                                ? DiscordTheme.accent.opacity(0.6)
                                : DiscordTheme.divider,
                            lineWidth: 1
                        )
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(isActive ? title : "None")

            if let clearAction {
                Button(action: clearAction) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(DiscordTheme.subtle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear \(accessibilityLabel.lowercased())")
            }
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

                if hasSearchCriteria {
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
        } else if trimmedQuery.isEmpty, !hasActiveFilters, !recentSearches.isEmpty {
            recentSearchesView
        } else if hasSearched, results.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.title3)
                    .foregroundStyle(DiscordTheme.subtle)

                Text(emptyStateMessage)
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

    private var recentSearchesView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Recent Searches")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DiscordTheme.muted)

                    Spacer()

                    Button("Clear") {
                        clearRecentSearches()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear recent searches")
                }
                .padding(.bottom, 2)

                ForEach(recentSearches, id: \.self) { search in
                    Button {
                        selectRecentSearch(search)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "clock")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)

                            Text(search)
                                .font(.system(size: 15))
                                .foregroundStyle(DiscordTheme.text)
                                .lineLimit(1)

                            Spacer(minLength: 0)

                            Image(systemName: "arrow.up.left")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(DiscordTheme.divider, lineWidth: 1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Search for \(search)")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func selectRecentSearch(_ term: String) {
        skipNextDebounce = true
        query = term
        debounceTask?.cancel()
        Task { @MainActor in
            await search(term)
        }
    }

    private func clearRecentSearches() {
        recentSearches = []
        DiscordRecentSearchStore.save([])
    }

    private func recordRecentSearch(_ search: String) {
        let updated = DiscordRecentSearchStore.recording(
            search,
            in: recentSearches
        )
        guard updated != recentSearches else { return }
        recentSearches = updated
        DiscordRecentSearchStore.save(updated)
    }

    private func scheduleSearch(for rawQuery: String) {
        if skipNextDebounce {
            skipNextDebounce = false
            return
        }
        debounceTask?.cancel()

        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || hasActiveFilters else {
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

    private func filtersDidChange() {
        debounceTask?.cancel()

        guard hasSearchCriteria else {
            searchToken = UUID()
            results = []
            errorMessage = nil
            isLoading = false
            hasSearched = false
            return
        }

        let current = query
        Task { @MainActor in
            await search(current)
        }
    }

    @MainActor
    private func search(_ rawQuery: String) async {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = UUID()
        searchToken = token

        guard !trimmed.isEmpty || hasActiveFilters else {
            results = []
            errorMessage = nil
            isLoading = false
            hasSearched = false
            return
        }

        let channelID = channelFilter?.id
        let authorID = authorFilter?.id

        if !trimmed.isEmpty {
            recordRecentSearch(trimmed)
        }

        isLoading = true
        hasSearched = true
        errorMessage = nil
        results = []

        do {
            let found = try await session.searchGuildMessages(
                guildID: guild.id,
                query: trimmed,
                channelID: channelID,
                authorID: authorID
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
