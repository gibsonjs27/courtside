import Foundation
import SwiftData

@Model
public final class LibraryRecord {
    public var key = ""
    public var kind = ""
    public var payload = Data()

    init(key: String, kind: String, payload: Data) {
        self.key = key
        self.kind = kind
        self.payload = payload
    }
}

public enum Library {
    public static func open(cloudContainer: String? = nil, inMemory: Bool = false,
                            storeURL: URL? = nil) throws -> ModelContainer {
        let schema = Schema([LibraryRecord.self])
        let database: ModelConfiguration.CloudKitDatabase = cloudContainer.map { .private($0) } ?? .none
        let configuration: ModelConfiguration
        if let storeURL {
            configuration = ModelConfiguration("Courtside", schema: schema, url: storeURL, cloudKitDatabase: database)
        } else {
            configuration = ModelConfiguration("Courtside", schema: schema, isStoredInMemoryOnly: inMemory,
                                               cloudKitDatabase: database)
        }
        return try ModelContainer(for: schema, configurations: configuration)
    }

    public static func snapshot(_ context: ModelContext) throws -> Backup {
        let decoder = JSONDecoder()
        var backup = Backup()
        let records = Dictionary(grouping: try context.fetch(FetchDescriptor<LibraryRecord>()), by: \.key)
        for (key, group) in records {
            guard let record = group.first else { continue }
            guard group.allSatisfy({ $0.payload == record.payload && $0.kind == record.kind }) else {
                throw BackupError.conflict("Multiple versions exist for \(key).")
            }
            switch record.kind {
            case "game": backup.games.append(try decoder.decode(Game.self, from: record.payload))
            case "clip": backup.clips.append(try decoder.decode(Clip.self, from: record.payload))
            case "profile": backup.profile = try decoder.decode(Profile.self, from: record.payload)
            default: throw BackupError.invalid("Unknown library record.")
            }
        }
        backup.games.sort { ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString) }
        backup.clips.sort { ($0.createdAt ?? "", $0.id.uuidString) > ($1.createdAt ?? "", $1.id.uuidString) }
        return backup
    }

    @MainActor
    public static func merge(_ incoming: Backup, into container: ModelContainer) throws {
        // A separate context isolates the import from pending edits in the view.
        let context = ModelContext(container)
        context.autosaveEnabled = false
        try incoming.validate()
        let current = try snapshot(context)
        let games = Dictionary(uniqueKeysWithValues: current.games.map { ($0.id, $0) })
        let clips = Dictionary(uniqueKeysWithValues: current.clips.map { ($0.id, $0) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for game in incoming.games {
            if let existing = games[game.id] {
                guard existing == game else { throw BackupError.conflict("A game with the same ID differs.") }
            } else {
                context.insert(LibraryRecord(key: "game/" + game.id.uuidString, kind: "game",
                                             payload: try encoder.encode(game)))
            }
        }
        for clip in incoming.clips {
            if let existing = clips[clip.id] {
                guard existing == clip else { throw BackupError.conflict("A clip with the same ID differs.") }
            } else {
                context.insert(LibraryRecord(key: "clip/" + clip.id.uuidString, kind: "clip",
                                             payload: try encoder.encode(clip)))
            }
        }
        if let profile = incoming.profile {
            if let existing = current.profile {
                guard existing == profile else { throw BackupError.conflict("The profile differs.") }
            } else {
                context.insert(LibraryRecord(key: "profile", kind: "profile", payload: try encoder.encode(profile)))
            }
        }
        try context.save()
    }

    /// Replaces the saved library after checking that it still matches the rollback backup.
    @MainActor
    public static func replace(_ incoming: Backup, ifCurrent expected: Backup,
                               in container: ModelContainer) throws {
        try incoming.validate()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        guard try snapshot(context) == expected else {
            throw BackupError.conflict("The library changed while preparing the replacement. Try again.")
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var desired: [String: (kind: String, payload: Data)] = [:]
        for game in incoming.games {
            desired["game/" + game.id.uuidString] = ("game", try encoder.encode(game))
        }
        for clip in incoming.clips {
            desired["clip/" + clip.id.uuidString] = ("clip", try encoder.encode(clip))
        }
        if let profile = incoming.profile {
            desired["profile"] = ("profile", try encoder.encode(profile))
        }

        for record in try context.fetch(FetchDescriptor<LibraryRecord>()) {
            guard let replacement = desired.removeValue(forKey: record.key) else {
                context.delete(record)
                continue
            }
            if record.kind != replacement.kind { record.kind = replacement.kind }
            if record.payload != replacement.payload { record.payload = replacement.payload }
        }
        for (key, record) in desired {
            context.insert(LibraryRecord(key: key, kind: record.kind, payload: record.payload))
        }
        try context.save()
    }

    /// Removes a game and its clip records in one save.
    @MainActor
    public static func deleteGame(_ id: UUID, from container: ModelContainer) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let key = "game/" + id.uuidString
        let records = try context.fetch(FetchDescriptor<LibraryRecord>(
            predicate: #Predicate { $0.key == key || $0.kind == "clip" }
        ))
        let decoder = JSONDecoder()
        for record in records {
            let belongsToGame = try record.key == key || decoder.decode(Clip.self, from: record.payload).gameID == id
            if belongsToGame { context.delete(record) }
        }
        try context.save()
    }

    /// Saves a user edit to an existing game. Backup imports intentionally remain insert-only.
    @MainActor
    public static func update(_ game: Game, into container: ModelContainer, replacing previous: Game? = nil) throws {
        try Backup(games: [game]).validate()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let key = "game/" + game.id.uuidString
        let records = try context.fetch(FetchDescriptor<LibraryRecord>(predicate: #Predicate { $0.key == key }))
        guard records.count == 1, let record = records.first, record.kind == "game" else {
            throw BackupError.invalid("The game to edit is missing or duplicated.")
        }
        if let previous, try JSONDecoder().decode(Game.self, from: record.payload) != previous {
            throw BackupError.invalid("The game changed elsewhere. Close and reopen it to continue.")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        record.payload = try encoder.encode(game)
        try context.save()
    }

    /// Saves a user edit to existing clip metadata without replacing its video bytes.
    @MainActor
    public static func update(_ clip: Clip, into container: ModelContainer) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let current = try snapshot(context)
        try Backup(games: current.games, clips: [clip]).validate()
        let key = "clip/" + clip.id.uuidString
        let records = try context.fetch(FetchDescriptor<LibraryRecord>(predicate: #Predicate { $0.key == key }))
        guard records.count == 1, let record = records.first, record.kind == "clip" else {
            throw BackupError.invalid("The clip to edit is missing or duplicated.")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        record.payload = try encoder.encode(clip)
        try context.save()
    }

    /// Saves the active player's recruiting profile and claims legacy games that predate player ownership.
    @MainActor
    public static func saveProfile(_ profile: Profile, into container: ModelContainer) throws {
        guard !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw BackupError.invalid("A player name is required.")
        }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let profileRecords = try context.fetch(FetchDescriptor<LibraryRecord>(predicate: #Predicate { $0.key == "profile" }))
        guard profileRecords.count <= 1 else {
            throw BackupError.conflict("Multiple versions exist for profile.")
        }
        if let record = profileRecords.first {
            guard record.kind == "profile" else { throw BackupError.invalid("The player profile is invalid.") }
            record.payload = try encoder.encode(profile)
        } else {
            context.insert(LibraryRecord(key: "profile", kind: "profile", payload: try encoder.encode(profile)))
        }

        let gameRecords = try context.fetch(FetchDescriptor<LibraryRecord>(predicate: #Predicate { $0.kind == "game" }))
        let decoder = JSONDecoder()
        for record in gameRecords {
            var game = try decoder.decode(Game.self, from: record.payload)
            if game.playerID == nil {
                game.playerID = profile.id
                record.payload = try encoder.encode(game)
            }
        }
        try context.save()
    }
}
