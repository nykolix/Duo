import SwiftUI

struct DiscordFolderEditorTarget: Identifiable {
    let id = UUID()
    let folder: DiscordServerFolder?
}

/// Compact sheet listing the servers inside a folder so one can be opened.
struct DiscordFolderServersSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var folders = DiscordServerFolders.shared
    @ObservedObject private var theme = DiscordThemeManager.shared
    let folderID: String

    @Environment(\.dismiss) private var dismiss
    @State private var editorTarget: DiscordFolderEditorTarget?

    private var folder: DiscordServerFolder? {
        folders.folder(id: folderID)
    }

    private var guilds: [DiscordGuild] {
        guard let folder else { return [] }
        return folder.guildIDs.compactMap { guildID in
            session.guilds.first { $0.id == guildID }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                content
            }
            .navigationTitle(folder?.name ?? "Folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        dismiss()
                    }
                    .foregroundStyle(DiscordTheme.muted)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") {
                        editorTarget = DiscordFolderEditorTarget(folder: folder)
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
                    .disabled(folder == nil)
                }
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .sheet(item: $editorTarget) { target in
            DiscordFolderEditorSheet(session: session, folder: target.folder)
        }
        .onReceive(folders.$folders) { updated in
            guard !updated.contains(where: { $0.id == folderID }) else { return }
            dismiss()
        }
    }

    @ViewBuilder
    private var content: some View {
        if guilds.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.title3)
                    .foregroundStyle(DiscordTheme.subtle)

                Text("No servers in this folder.")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(guilds) { guild in
                        Button {
                            session.selectGuild(guild.id)
                            dismiss()
                        } label: {
                            DiscordFolderServerRow(
                                guild: guild,
                                unreadCount: session.guildUnreadCount(guild.id),
                                isSelected: session.selectedGuildID == guild.id
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
    }
}

private struct DiscordFolderServerRow: View {
    let guild: DiscordGuild
    let unreadCount: Int
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            DiscordGuildIconView(
                url: guild.iconURL,
                name: guild.name,
                size: 40,
                cornerRadius: 13
            )

            Text(guild.name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DiscordTheme.text)
                .lineLimit(1)

            Spacer(minLength: 0)

            if unreadCount > 0 {
                Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(DiscordTheme.badge, in: Capsule())
            }

            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(DiscordTheme.accent)
            }
        }
        .padding(10)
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
        .accessibilityLabel(guild.name)
    }
}

/// Folder editor: name field, server grid with checkmarks, Done and Cancel.
struct DiscordFolderEditorSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var folders = DiscordServerFolders.shared
    @ObservedObject private var theme = DiscordThemeManager.shared
    let folder: DiscordServerFolder?

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var selectedGuildIDs: Set<String>

    private let columns = [
        GridItem(.adaptive(minimum: 74), spacing: 12, alignment: .top)
    ]

    init(session: DiscordSession, folder: DiscordServerFolder?) {
        self.session = session
        self.folder = folder
        _name = State(initialValue: folder?.name ?? "")
        _selectedGuildIDs = State(initialValue: Set(folder?.guildIDs ?? []))
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        nameField
                        serverGrid

                        if folder != nil {
                            deleteButton
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(folder == nil ? "New Folder" : "Edit Folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundStyle(DiscordTheme.muted)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        save()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(canSave ? DiscordTheme.accent : DiscordTheme.subtle)
                    .disabled(!canSave)
                }
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Folder name")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.muted)

            TextField(
                "",
                text: $name,
                prompt: Text("Folder name")
                    .foregroundStyle(DiscordTheme.subtle)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 16))
            .foregroundStyle(DiscordTheme.text)
            .tint(DiscordTheme.accent)
            .submitLabel(.done)
            .autocorrectionDisabled()
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(
                DiscordTheme.input,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(DiscordTheme.divider, lineWidth: 1)
            }
        }
    }

    private var serverGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Servers")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.muted)

            if session.guilds.isEmpty {
                Text("No servers yet.")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(session.guilds) { guild in
                        let isSelected = selectedGuildIDs.contains(guild.id)

                        Button {
                            toggle(guild.id)
                        } label: {
                            DiscordFolderServerChoice(
                                guild: guild,
                                isSelected: isSelected
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(guild.name)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
            }
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            if let folder {
                folders.delete(id: folder.id)
            }
            dismiss()
        } label: {
            Label("Delete Folder", systemImage: "trash")
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(
                    DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(DiscordTheme.danger)
    }

    private func toggle(_ guildID: String) {
        if selectedGuildIDs.contains(guildID) {
            selectedGuildIDs.remove(guildID)
        } else {
            selectedGuildIDs.insert(guildID)
        }
    }

    private func save() {
        let ordered = session.guilds.map(\.id).filter { selectedGuildIDs.contains($0) }
        folders.save(
            DiscordServerFolder(
                id: folder?.id ?? UUID().uuidString,
                name: trimmedName,
                guildIDs: ordered
            )
        )
        dismiss()
    }
}

private struct DiscordFolderServerChoice: View {
    let guild: DiscordGuild
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                DiscordGuildIconView(
                    url: guild.iconURL,
                    name: guild.name,
                    size: 52,
                    cornerRadius: 16
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(
                            isSelected ? DiscordTheme.accent : Color.clear,
                            lineWidth: 2
                        )
                }

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .bold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, DiscordTheme.accent)
                        .offset(x: 5, y: 5)
                }
            }

            Text(guild.name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isSelected ? DiscordTheme.text : DiscordTheme.muted)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity)
    }
}
