import CourtsideCore
import Foundation

public enum Legacy {
    private struct GameRow: Decodable {
        var id: UUID
        var owner_id: UUID
        var revision: Int
        var data: Payload

        struct Payload: Decodable {
            var deleted: Bool
            var game: Game?
            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: Key.self)
                deleted = try fields.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
                game = deleted ? nil : try Game(from: decoder)
            }
            enum Key: String, CodingKey { case deleted }
        }
    }

    private struct ClipRow: Decodable {
        var id: UUID
        var game_id: UUID
        var owner_id: UUID
        var title: String
        var created_at: String
    }

    private struct BrowserState: Decodable {
        var games: [Game]
        var queue: [Command]
        struct Command: Decodable { var id: UUID }
    }

    public static func convert(owner: UUID, gameRows: Data, clipRows: Data, profiles: Data,
                               browserStates: [Data], files: [UUID: URL]) throws -> FileWrapper {
        let decoder = JSONDecoder()
        let rows = try decoder.decode([GameRow].self, from: gameRows)
        let clipRows = try decoder.decode([ClipRow].self, from: clipRows)
        let profiles = try decoder.decode([Profile].self, from: profiles)
        guard profiles.count <= 1, rows.allSatisfy({ $0.owner_id == owner }),
              clipRows.allSatisfy({ $0.owner_id == owner }),
              Set(rows.map(\.id)).count == rows.count else {
            throw BackupError.invalid("Unexpected owner, duplicate game rows, or multiple profiles.")
        }
        var games: [Game] = []
        for row in rows {
            guard let game = row.data.game else { continue }
            guard game.id == row.id, game.rev == row.revision else {
                throw BackupError.invalid("A game disagrees with its Supabase ID or revision.")
            }
            games.append(game)
        }
        let byID = Dictionary(uniqueKeysWithValues: games.map { ($0.id, $0) })
        for data in browserStates {
            let state = try decoder.decode(BrowserState.self, from: data)
            guard state.queue.isEmpty else {
                throw BackupError.invalid("A browser still has pending commands. Reconcile them before migration.")
            }
            guard state.games.allSatisfy({ byID[$0.id] == $0 }) else {
                throw BackupError.invalid("A browser snapshot differs from Supabase. Refresh or reconcile it.")
            }
        }
        guard Set(clipRows.map(\.id)) == Set(files.keys) else {
            throw BackupError.invalid("Supply one original video for every exported clip, using its clip ID as the filename stem.")
        }
        var media: [String: Data] = [:]
        var clips: [Clip] = []
        for row in clipRows {
            guard let url = files[row.id] else { throw BackupError.invalid("Missing video.") }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let clip = Clip(id: row.id, gameID: row.game_id, title: row.title,
                            filename: url.lastPathComponent, sha256: Backup.digest(data), createdAt: row.created_at)
            clips.append(clip)
            media[clip.storageName] = data
        }
        return try Backup(games: games, profile: profiles.first, clips: clips).package(media: media)
    }
}
