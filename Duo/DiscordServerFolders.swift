import Combine
import Foundation

struct DiscordServerFolder: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var guildIDs: [String]

    init(id: String = UUID().uuidString, name: String, guildIDs: [String] = []) {
        self.id = id
        self.name = name
        self.guildIDs = guildIDs
    }
}

/// Server folders saved on the device. A server belongs to at most one folder.
@MainActor
final class DiscordServerFolders: ObservableObject {
    static let shared = DiscordServerFolders()

    @Published private(set) var folders: [DiscordServerFolder] = []

    private let defaultsKey = "uno.serverFolders"
    private let defaults = UserDefaults.standard

    private init() {
        load()
    }

    /// Guilds that live inside a folder, so the rail shows them there instead
    /// of as their own tiles.
    var groupedGuildIDs: Set<String> {
        Set(folders.flatMap(\.guildIDs))
    }

    func folder(id: String) -> DiscordServerFolder? {
        folders.first { $0.id == id }
    }

    /// Adds a folder, or replaces the one with the same id. Chosen servers are
    /// taken out of the other folders so a server only lives in one.
    func save(_ folder: DiscordServerFolder) {
        var guildIDs: [String] = []
        for guildID in folder.guildIDs where !guildIDs.contains(guildID) {
            guildIDs.append(guildID)
        }

        let name = folder.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = DiscordServerFolder(
            id: folder.id,
            name: name.isEmpty ? "Folder" : name,
            guildIDs: guildIDs
        )

        var updated = folders.map { existing -> DiscordServerFolder in
            var copy = existing
            if existing.id != saved.id {
                copy.guildIDs.removeAll { guildIDs.contains($0) }
            }
            return copy
        }

        if let index = updated.firstIndex(where: { $0.id == saved.id }) {
            updated[index] = saved
        } else {
            updated.append(saved)
        }

        folders = updated
        persist()
    }

    func delete(id: String) {
        let updated = folders.filter { $0.id != id }
        guard updated.count != folders.count else { return }
        folders = updated
        persist()
    }

    private func load() {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([DiscordServerFolder].self, from: data) else {
            return
        }
        folders = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(folders) else { return }
        defaults.set(data, forKey: defaultsKey)
    }
}
