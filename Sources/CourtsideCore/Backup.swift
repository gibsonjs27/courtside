import CryptoKit
import Foundation

public enum GameDay {
    public static func formatter(in timeZone: TimeZone = .autoupdatingCurrent) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
}

public struct Play: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var stat: String
    public var period: Int
    public var time: Double

    public var points: Int { Self.points(for: stat) }

    public static func points(for stat: String) -> Int {
        switch stat {
        case "two": 2
        case "three": 3
        case "free": 1
        default: 0
        }
    }

    public init(id: String, stat: String, period: Int, time: Double) {
        self.id = id
        self.stat = stat
        self.period = period
        self.time = time
    }
}

/// A durable record of a user-initiated correction made after a game began.
public struct GameCorrection: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var timestamp: Double
    public var kind: String
    public var summary: String

    public init(id: String = UUID().uuidString, timestamp: Double = Date().timeIntervalSince1970,
                kind: String, summary: String) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.summary = summary
    }
}

/// Elapsed time is checkpointed at transitions. A running stint uses an absolute
/// timestamp so it can be reconstructed after suspension or a relaunch.
public struct PlayingTime: Codable, Equatable, Sendable {
    public fileprivate(set) var secondsByPeriod: [Int: TimeInterval] = [:]
    public fileprivate(set) var isCheckedIn = false
    fileprivate var startedAt: Date?

    public var isRunning: Bool { startedAt != nil }

    fileprivate func isValid(for status: String) -> Bool {
        secondsByPeriod.allSatisfy { $0.key > 0 && $0.value.isFinite && $0.value >= 0 } &&
        secondsByPeriod.values.reduce(0, +).isFinite &&
        (status == "live" || !isCheckedIn) &&
        (startedAt == nil || (isCheckedIn && startedAt?.timeIntervalSince1970.isFinite == true))
    }

    fileprivate init() {}
}

public enum GameLabel: String, Codable, CaseIterable, Sendable {
    case district = "District"
    case tournament = "Tournament"
}

public struct TeamRecord {
    public private(set) var wins = 0
    public private(set) var losses = 0
    public private(set) var ties = 0

    public init(games: [Game], year: Int? = nil, teamSeasonID: UUID? = nil, districtOnly: Bool = false, excludingTournaments: Bool = false) {
        for game in games where game.status == "final" {
            if let year, !game.date.hasPrefix("\(year)-") { continue }
            if let teamSeasonID, game.teamSeasonID != teamSeasonID { continue }
            guard !districtOnly || game.label == .district else { continue }
            guard !excludingTournaments || game.label != .tournament else { continue }
            if game.us > game.them {
                wins += 1
            } else if game.us < game.them {
                losses += 1
            } else {
                ties += 1
            }
        }
    }

    public var displayValue: String {
        let record = "\(wins)–\(losses)"
        return ties == 0 ? record : "\(record)–\(ties)"
    }
}

public struct Game: Codable, Equatable, Identifiable, Sendable {
    public static let stats = ["two", "three", "free", "missTwo", "missThree", "missFree",
                               "reb", "ast", "stl", "blk", "tov", "foul"]
    public static let liveStats = [
        "two", "missTwo", "three", "missThree", "free", "missFree",
        "oreb", "dreb", "ast", "stl", "blk", "tov", "foul"
    ]

    public var statCounts: [String: Int] {
        mode == "live" ? Dictionary(grouping: events, by: \.stat).mapValues(\.count) : counts
    }

    public var rebounds: Int {
        let counts = statCounts
        return counts["reb", default: 0] + counts["oreb", default: 0] + counts["dreb", default: 0]
    }

    public static func teamScore(_ score: Int, adjustingForShotPointChange change: Int) -> Int {
        let (adjusted, overflow) = score.addingReportingOverflow(change)
        return overflow ? (change > 0 ? Int.max : 0) : max(0, adjusted)
    }

    public var id: UUID
    /// Optional in version-1 backups; new locally created games belong to the active player.
    public var playerID: UUID?
    public var rev: Int
    public var date: String
    public var opponent: String
    public var us: Int
    public var them: Int
    public var status: String
    public var mode: String
    public var period: Int
    /// Historical game-clock field retained for import and backup round-trips.
    public var periodLengthSeconds: Int
    /// Historical game-clock field retained for import and backup round-trips.
    public var clockRemainingSeconds: Int
    public private(set) var playingTime: PlayingTime?
    public var counts: [String: Int]
    public var events: [Play]
    public var corrections: [GameCorrection]
    public var notes: String
    public var published: Bool
    public var grade: String?
    public var venue: String?
    public var label: GameLabel?
    public var teamSeasonID: UUID?

    public init(date: String, opponent: String, us: Int, them: Int) {
        id = UUID()
        playerID = nil
        rev = 1
        self.date = date
        self.opponent = opponent
        self.us = us
        self.them = them
        status = "final"
        mode = "box"
        period = 1
        periodLengthSeconds = 8 * 60
        clockRemainingSeconds = 8 * 60
        counts = Dictionary(uniqueKeysWithValues: Self.stats.map { ($0, 0) })
        events = []
        corrections = []
        notes = ""
        published = false
    }

    private enum CodingKeys: String, CodingKey {
        case id, playerID, rev, date, opponent, us, them, status, mode, period, periodLengthSeconds, clockRemainingSeconds
        case playingTime, counts, events, corrections, notes, published, grade, venue, label, teamSeasonID
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        playerID = try values.decodeIfPresent(UUID.self, forKey: .playerID)
        rev = try values.decode(Int.self, forKey: .rev)
        date = try values.decode(String.self, forKey: .date)
        opponent = try values.decode(String.self, forKey: .opponent)
        us = try values.decode(Int.self, forKey: .us)
        them = try values.decode(Int.self, forKey: .them)
        status = try values.decode(String.self, forKey: .status)
        mode = try values.decode(String.self, forKey: .mode)
        period = try values.decode(Int.self, forKey: .period)
        periodLengthSeconds = try values.decodeIfPresent(Int.self, forKey: .periodLengthSeconds) ?? 8 * 60
        clockRemainingSeconds = try values.decodeIfPresent(Int.self, forKey: .clockRemainingSeconds) ?? periodLengthSeconds
        playingTime = try values.decodeIfPresent(PlayingTime.self, forKey: .playingTime)
        counts = try values.decode([String: Int].self, forKey: .counts)
        events = try values.decode([Play].self, forKey: .events)
        corrections = try values.decodeIfPresent([GameCorrection].self, forKey: .corrections) ?? []
        notes = try values.decode(String.self, forKey: .notes)
        published = try values.decode(Bool.self, forKey: .published)
        grade = try values.decodeIfPresent(String.self, forKey: .grade)
        venue = try values.decodeIfPresent(String.self, forKey: .venue)
        label = try values.decodeIfPresent(GameLabel.self, forKey: .label)
        teamSeasonID = try values.decodeIfPresent(UUID.self, forKey: .teamSeasonID)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encodeIfPresent(playerID, forKey: .playerID)
        try values.encode(rev, forKey: .rev)
        try values.encode(date, forKey: .date)
        try values.encode(opponent, forKey: .opponent)
        try values.encode(us, forKey: .us)
        try values.encode(them, forKey: .them)
        try values.encode(status, forKey: .status)
        try values.encode(mode, forKey: .mode)
        try values.encode(period, forKey: .period)
        try values.encode(periodLengthSeconds, forKey: .periodLengthSeconds)
        try values.encode(clockRemainingSeconds, forKey: .clockRemainingSeconds)
        try values.encodeIfPresent(playingTime, forKey: .playingTime)
        try values.encode(counts, forKey: .counts)
        try values.encode(events, forKey: .events)
        try values.encode(corrections, forKey: .corrections)
        try values.encode(notes, forKey: .notes)
        try values.encode(published, forKey: .published)
        try values.encodeIfPresent(grade, forKey: .grade)
        try values.encodeIfPresent(venue, forKey: .venue)
        try values.encodeIfPresent(label, forKey: .label)
        try values.encodeIfPresent(teamSeasonID, forKey: .teamSeasonID)
    }
}

extension Game {
    public func playingSeconds(in period: Int, at now: Date = .now) -> TimeInterval {
        let saved = playingTime?.secondsByPeriod[period] ?? 0
        guard status == "live", period == self.period, let start = playingTime?.startedAt else { return saved }
        return saved + max(0, now.timeIntervalSince(start))
    }

    public func totalPlayingSeconds(at now: Date = .now) -> TimeInterval? {
        guard let playingTime else { return nil }
        let otherPeriods = playingTime.secondsByPeriod.filter { $0.key != period }.values
        return otherPeriods.reduce(playingSeconds(in: period, at: now), +)
    }

    public mutating func checkIn(at now: Date = .now) {
        guard status == "live", playingTime?.isCheckedIn != true else { return }
        var time = playingTime ?? PlayingTime()
        time.isCheckedIn = true
        time.startedAt = now
        playingTime = time
    }

    public mutating func pausePlayingTime(at now: Date = .now) {
        guard status == "live", var time = playingTime, time.isRunning else { return }
        time.secondsByPeriod[period] = playingSeconds(in: period, at: now)
        time.startedAt = nil
        playingTime = time
    }

    public mutating func resumePlayingTime(at now: Date = .now) {
        guard status == "live", playingTime?.isCheckedIn == true, playingTime?.isRunning == false else { return }
        playingTime?.startedAt = now
    }

    public mutating func checkOut(at now: Date = .now) {
        guard status == "live", playingTime?.isCheckedIn == true else { return }
        pausePlayingTime(at: now)
        playingTime?.isCheckedIn = false
    }

    public mutating func selectPeriod(_ period: Int, at now: Date = .now) {
        guard status == "live", period > 0, period != self.period else { return }
        pausePlayingTime(at: now)
        self.period = period
    }

    public mutating func finalize(at now: Date = .now) {
        checkOut(at: now)
        status = "final"
    }

    public mutating func correctPlayingTime(in period: Int, seconds: Int, at now: Date = .now) {
        guard period > 0, seconds >= 0 else { return }
        let previous = playingSeconds(in: period, at: now).rounded(.down)
        if playingTime != nil && previous == Double(seconds) { return }
        var time = playingTime ?? PlayingTime()
        time.secondsByPeriod[period] = Double(seconds)
        if status == "live", period == self.period, time.isRunning {
            time.startedAt = now
        }
        playingTime = time
        let label = period == 5 ? "OT" : "Q\(period)"
        corrections.append(GameCorrection(timestamp: now.timeIntervalSince1970, kind: "playingTime",
                                          summary: "\(label) playing time set to \(seconds / 60)m \(seconds % 60)s."))
    }
}

public struct TeamSeason: Codable, Equatable, Identifiable, Sendable {
    public enum League: String, Codable, CaseIterable, Sendable {
        case uil = "UIL"
        case aau = "AAU"
    }

    public var id: UUID
    public var name: String
    public var year: Int
    public var grade: Int?
    public var league: League

    public init(id: UUID = UUID(), name: String, year: Int, grade: Int? = nil, league: League) {
        self.id = id
        self.name = name
        self.year = year
        self.grade = grade
        self.league = league
    }

    public var title: String {
        var parts = [name, league.rawValue, String(year)]
        if let grade { parts.append("Grade \(grade)") }
        return parts.joined(separator: " · ")
    }
}

public struct Profile: Codable, Equatable, Sendable {
    public static let legacyID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    public var id: UUID
    public var name: String
    public var team: String
    public var number: String
    public var position: String
    public var season: String
    public var school: String
    public var schoolWebsite: String
    public var themePrimary: String
    public var themeSecondary: String
    public var graduationYear: String
    public var height: String
    public var weight: String
    public var gpa: String
    public var email: String
    public var phone: String
    public var recruitingBio: String
    /// A compact JPEG used only for the athlete's private profile and backup.
    public var photoData: Data?
    public var teamSeasons: [TeamSeason]

    public init(id: UUID = UUID(), name: String, team: String = "", number: String = "", position: String = "",
                season: String = "", school: String = "", graduationYear: String = "", height: String = "",
                weight: String = "", schoolWebsite: String = "", themePrimary: String = "", themeSecondary: String = "", gpa: String = "", email: String = "", phone: String = "", recruitingBio: String = "", photoData: Data? = nil, teamSeasons: [TeamSeason] = []) {
        self.id = id
        self.name = name
        self.team = team
        self.number = number
        self.position = position
        self.season = season
        self.school = school
        self.schoolWebsite = schoolWebsite
        self.themePrimary = themePrimary
        self.themeSecondary = themeSecondary
        self.graduationYear = graduationYear
        self.height = height
        self.weight = weight
        self.gpa = gpa
        self.email = email
        self.phone = phone
        self.recruitingBio = recruitingBio
        self.photoData = photoData
        self.teamSeasons = teamSeasons
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, team, number, position, season, school, schoolWebsite, themePrimary, themeSecondary, graduationYear, height, weight, gpa, email, phone, recruitingBio, photoData, teamSeasons
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? Self.legacyID
        name = try values.decode(String.self, forKey: .name)
        team = try values.decode(String.self, forKey: .team)
        number = try values.decode(String.self, forKey: .number)
        position = try values.decode(String.self, forKey: .position)
        season = try values.decode(String.self, forKey: .season)
        school = try values.decodeIfPresent(String.self, forKey: .school) ?? ""
        schoolWebsite = try values.decodeIfPresent(String.self, forKey: .schoolWebsite) ?? ""
        themePrimary = try values.decodeIfPresent(String.self, forKey: .themePrimary) ?? ""
        themeSecondary = try values.decodeIfPresent(String.self, forKey: .themeSecondary) ?? ""
        graduationYear = try values.decodeIfPresent(String.self, forKey: .graduationYear) ?? ""
        height = try values.decodeIfPresent(String.self, forKey: .height) ?? ""
        weight = try values.decodeIfPresent(String.self, forKey: .weight) ?? ""
        gpa = try values.decodeIfPresent(String.self, forKey: .gpa) ?? ""
        email = try values.decodeIfPresent(String.self, forKey: .email) ?? ""
        phone = try values.decodeIfPresent(String.self, forKey: .phone) ?? ""
        recruitingBio = try values.decodeIfPresent(String.self, forKey: .recruitingBio) ?? ""
        photoData = try values.decodeIfPresent(Data.self, forKey: .photoData)
        teamSeasons = try values.decodeIfPresent([TeamSeason].self, forKey: .teamSeasons) ?? []
    }
}

public struct Clip: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var gameID: UUID
    public var title: String
    public var filename: String
    public var sha256: String
    public var createdAt: String?
    public var category: String
    public var isFeatured: Bool

    public init(id: UUID, gameID: UUID, title: String, filename: String, sha256: String,
                createdAt: String? = nil, category: String = "Uncategorized", isFeatured: Bool = false) {
        self.id = id
        self.gameID = gameID
        self.title = title
        self.filename = filename
        self.sha256 = sha256
        self.createdAt = createdAt
        self.category = category
        self.isFeatured = isFeatured
    }

    private enum CodingKeys: String, CodingKey {
        case id, gameID, title, filename, sha256, createdAt, category, isFeatured
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        gameID = try values.decode(UUID.self, forKey: .gameID)
        title = try values.decode(String.self, forKey: .title)
        filename = try values.decode(String.self, forKey: .filename)
        sha256 = try values.decode(String.self, forKey: .sha256)
        createdAt = try values.decodeIfPresent(String.self, forKey: .createdAt)
        category = try values.decodeIfPresent(String.self, forKey: .category) ?? "Uncategorized"
        isFeatured = try values.decodeIfPresent(Bool.self, forKey: .isFeatured) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(gameID, forKey: .gameID)
        try values.encode(title, forKey: .title)
        try values.encode(filename, forKey: .filename)
        try values.encode(sha256, forKey: .sha256)
        try values.encodeIfPresent(createdAt, forKey: .createdAt)
        try values.encode(category, forKey: .category)
        try values.encode(isFeatured, forKey: .isFeatured)
    }

    public var storageName: String { sha256 + "." + (filename as NSString).pathExtension.lowercased() }
}

public enum BackupError: LocalizedError {
    case invalid(String)
    case unsupportedVersion(Int)
    case conflict(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let reason): "Invalid And 1 Stats Tracker data. " + reason
        case .unsupportedVersion(let version): "And 1 Stats Tracker backup version \(version) is unsupported."
        case .conflict(let reason): "Import would overwrite existing data. " + reason
        }
    }
}

public struct Backup: Codable, Equatable, Sendable {
    public var format = "courtside"
    public var version = 1
    public var games: [Game]
    public var profile: Profile?
    public var clips: [Clip]

    public init(games: [Game] = [], profile: Profile? = nil, clips: [Clip] = []) {
        self.games = games
        self.profile = profile
        self.clips = clips
    }

    public func validate() throws {
        guard format == "courtside" else { throw BackupError.invalid("Unknown format.") }
        guard version == 1 else { throw BackupError.unsupportedVersion(version) }
        let gameIDs = Set(games.map(\.id))
        guard gameIDs.count == games.count, Set(clips.map(\.id)).count == clips.count else {
            throw BackupError.invalid("Duplicate record IDs.")
        }
        let date = GameDay.formatter(in: .gmt)
        let eventStats = Set(Game.stats + Game.liveStats)
        for game in games {
            guard let day = date.date(from: game.date), date.string(from: day) == game.date,
                  ["live", "final"].contains(game.status), ["live", "box"].contains(game.mode),
                  game.rev >= 0, game.period >= 1, game.us >= 0, game.them >= 0,
                  Set(game.counts.keys) == Set(Game.stats), game.counts.values.allSatisfy({ $0 >= 0 }),
                  game.events.allSatisfy({ eventStats.contains($0.stat) && $0.period >= 1 && $0.time.isFinite }),
                  Set(game.events.map(\.id)).count == game.events.count,
                  game.playingTime?.isValid(for: game.status) != false else {
                throw BackupError.invalid("A game has invalid fields.")
            }
        }
        for clip in clips { try Self.validate(clip, gameIDs: gameIDs) }
    }

    public static func validate(_ clip: Clip, gameIDs: Set<UUID>) throws {
        let allowedExtension = ["mp4", "mov", "m4v", "avi", "mkv", "webm", "mpeg", "mpg", "3gp"]
        guard gameIDs.contains(clip.gameID), !clip.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !clip.filename.contains("/"), !clip.filename.contains("\\"), !clip.filename.contains("\0"),
              allowedExtension.contains((clip.filename as NSString).pathExtension.lowercased()),
              clip.sha256.utf8.count == 64, clip.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw BackupError.invalid("A clip has invalid metadata or references a missing game.")
        }
    }

    public static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public func package(media: [String: Data]) throws -> FileWrapper {
        try validateMedia(media)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return FileWrapper(directoryWithFileWrappers: [
            "manifest.json": FileWrapper(regularFileWithContents: try encoder.encode(self)),
            "media": FileWrapper(directoryWithFileWrappers: media.mapValues { FileWrapper(regularFileWithContents: $0) })
        ])
    }

    public static func read(_ package: FileWrapper) throws -> (Backup, [String: Data]) {
        guard let children = package.fileWrappers, let manifest = children["manifest.json"]?.regularFileContents,
              let files = children["media"]?.fileWrappers else {
            throw BackupError.invalid("Expected a manifest and media directory.")
        }
        struct Header: Decodable { var format: String; var version: Int }
        let decoder = JSONDecoder()
        let header = try decoder.decode(Header.self, from: manifest)
        guard header.format == "courtside" else { throw BackupError.invalid("Unknown format.") }
        guard header.version == 1 else { throw BackupError.unsupportedVersion(header.version) }
        let backup = try decoder.decode(Self.self, from: manifest)
        var media: [String: Data] = [:]
        for (name, file) in files {
            guard let data = file.regularFileContents else { throw BackupError.invalid("Expected regular video files.") }
            media[name] = data
        }
        try backup.validateMedia(media)
        return (backup, media)
    }

    private func validateMedia(_ media: [String: Data]) throws {
        try validate()
        guard Set(media.keys) == Set(clips.map(\.storageName)) else {
            throw BackupError.invalid("Media files do not match the manifest.")
        }
        for (name, data) in media {
            guard !data.isEmpty, name.hasPrefix(Self.digest(data) + ".") else {
                throw BackupError.invalid("A video is empty or its checksum does not match.")
            }
        }
    }
}
