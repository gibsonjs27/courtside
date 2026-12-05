import CourtsideLegacy
import Foundation
import SwiftData
import Testing
@testable import CourtsideCore

private func sampleGame() -> Game { Game(date: "2026-01-12", opponent: "Synthetic opponent", us: 52, them: 48) }

@Test func roundTripPreservesMediaAndRejectsCorruption() throws {
    let game = sampleGame()
    let data = Data([1, 2, 3])
    let clip = Clip(id: UUID(), gameID: game.id, title: "Synthetic clip", filename: "test.mov",
                    sha256: Backup.digest(data))
    let backup = Backup(games: [game], clips: [clip])
    let media = [clip.storageName: data]
    let wrapper = try backup.package(media: media)
    let (decoded, files) = try Backup.read(wrapper)
    #expect(decoded == backup)
    #expect(files == media)
    #expect(throws: BackupError.self) { try backup.package(media: [:]) }
    #expect(throws: BackupError.self) { try backup.package(media: [clip.storageName: Data([4])]) }
    #expect(throws: BackupError.self) { try Backup(clips: [clip]).package(media: media) }
}

@Test func futureVersionFailsBeforeParsingRecords() {
    let package = FileWrapper(directoryWithFileWrappers: [
        "manifest.json": FileWrapper(regularFileWithContents: Data(#"{"format":"courtside","version":2}"#.utf8)),
        "media": FileWrapper(directoryWithFileWrappers: [:])
    ])
    do {
        _ = try Backup.read(package)
        Issue.record("The future format was accepted")
    } catch BackupError.unsupportedVersion(2) {
    } catch {
        Issue.record("Unexpected error: \(error)")
    }
}

@Test @MainActor func diskStoreSurvivesReopenAndRepeatImport() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("library.store")
    let game = sampleGame()
    let backup = Backup(games: [game])
    do {
        let container = try Library.open(storeURL: url)
        try Library.merge(backup, into: container)
        try Library.merge(backup, into: container)
    }
    let reopened = try Library.open(storeURL: url)
    #expect(try Library.snapshot(ModelContext(reopened)) == backup)
    #expect(try ModelContext(reopened).fetchCount(FetchDescriptor<LibraryRecord>()) == 1)
}

@Test @MainActor func editingPreservesGameIdentityClipsAndLiveEventsAfterReopen() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("library.store")
    var game = sampleGame()
    game.mode = "live"
    game.events = [Play(id: UUID().uuidString, stat: "three", period: 2, time: 90)]
    let clip = Clip(id: UUID(), gameID: game.id, title: "Synthetic clip", filename: "test.mov",
                    sha256: String(repeating: "a", count: 64))
    let original = Backup(games: [game], clips: [clip])
    let container = try Library.open(storeURL: url)
    try Library.merge(original, into: container)

    var edited = game
    edited.opponent = "Updated synthetic opponent"
    edited.us = 60
    edited.them = 55
    edited.notes = "Edited locally"
    edited.rev += 1
    try Library.update(edited, into: container)

    #expect(throws: BackupError.self) { try Library.merge(original, into: container) }
    let reopened = try Library.open(storeURL: url)
    let snapshot = try Library.snapshot(ModelContext(reopened))
    #expect(snapshot.games == [edited])
    #expect(snapshot.games[0].id == game.id)
    #expect(snapshot.games[0].events == game.events)
    #expect(snapshot.clips == [clip])
}

@Test @MainActor func savingProfileClaimsLegacyGamesAndSurvivesReopen() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("library.store")
    let game = sampleGame()
    let profile = Profile(name: "Synthetic athlete", team: "Synthetic team", number: "4", position: "Guard",
                          school: "Synthetic High", graduationYear: "2029", gpa: "3.8")
    let container = try Library.open(storeURL: url)
    try Library.merge(Backup(games: [game]), into: container)
    try Library.saveProfile(profile, into: container)

    let reopened = try Library.open(storeURL: url)
    let snapshot = try Library.snapshot(ModelContext(reopened))
    #expect(snapshot.profile == profile)
    #expect(snapshot.games[0].playerID == profile.id)
    #expect(snapshot.games[0].id == game.id)
}

@Test @MainActor func liveGameEventHistoryAndFinalStatusSurviveReopen() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("library.store")
    var game = Game(date: "2026-11-29", opponent: "Synthetic live opponent", us: 0, them: 0)
    game.status = "live"
    game.mode = "live"
    let container = try Library.open(storeURL: url)
    try Library.merge(Backup(games: [game]), into: container)

    game.period = 2
    game.periodLengthSeconds = 10 * 60
    game.clockRemainingSeconds = 9 * 60 + 17
    game.events = [Play(id: UUID().uuidString, stat: "three", period: 2, time: 1_795_990_000)]
    game.corrections = [GameCorrection(id: "synthetic-correction", timestamp: 1_795_990_100,
                                       kind: "score", summary: "Score changed from 0–0 to 3–2.")]
    game.us = 3
    game.them = 2
    game.status = "final"
    game.rev += 1
    try Library.update(game, into: container)

    let reopened = try Library.open(storeURL: url)
    let restored = try #require(Library.snapshot(ModelContext(reopened)).games.first)
    #expect(restored.id == game.id)
    #expect(restored.status == "final")
    #expect(restored.events == game.events)
    #expect(restored.us == 3)
    #expect(restored.them == 2)
    #expect(restored.periodLengthSeconds == 10 * 60)
    #expect(restored.clockRemainingSeconds == 9 * 60 + 17)
    #expect(restored.corrections == game.corrections)
}

@Test @MainActor func editingClipMetadataPreservesVideoIdentityAndRejectsConflictingImport() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("library.store")
    let game = sampleGame()
    let clip = Clip(id: UUID(), gameID: game.id, title: "Synthetic clip", filename: "synthetic.mov",
                    sha256: String(repeating: "b", count: 64))
    let original = Backup(games: [game], clips: [clip])
    let container = try Library.open(storeURL: url)
    try Library.merge(original, into: container)

    var updated = clip
    updated.title = "Corner three"
    updated.category = "Shooting"
    updated.isFeatured = true
    try Library.update(updated, into: container)

    let reopened = try Library.open(storeURL: url)
    let snapshot = try Library.snapshot(ModelContext(reopened))
    #expect(snapshot.clips == [updated])
    #expect(snapshot.clips[0].id == clip.id)
    #expect(snapshot.clips[0].gameID == clip.gameID)
    #expect(snapshot.clips[0].sha256 == clip.sha256)
    #expect(throws: BackupError.self) { try Library.merge(original, into: reopened) }
}

@Test @MainActor func conflictDoesNotPartiallyImport() throws {
    let container = try Library.open(inMemory: true)
    let game = sampleGame()
    try Library.merge(Backup(games: [game]), into: container)
    var changed = game
    changed.notes = "Different notes"
    #expect(throws: BackupError.self) {
        try Library.merge(Backup(games: [sampleGame(), changed]), into: container)
    }
    #expect(try Library.snapshot(ModelContext(container)).games == [game])
}

@Test func legacyMigrationPreservesSourceDataAndRejectsPendingCommands() throws {
    let owner = UUID()
    var game = sampleGame()
    game.grade = "11"
    game.venue = "Away"
    game.notes = "Synthetic notes"
    game.mode = "live"
    game.events = [Play(id: UUID().uuidString, stat: "three", period: 1, time: 1_800_000_000_000)]
    game.published = true
    let gameJSON = try #require(String(data: JSONEncoder().encode(game), encoding: .utf8))
    let rows = Data("""
    [{"id":"\(game.id)","owner_id":"\(owner)","revision":1,"data":\(gameJSON)},
     {"id":"\(UUID())","owner_id":"\(owner)","revision":2,"data":{"deleted":true}}]
    """.utf8)
    let clipID = UUID()
    let clipRows = Data("""
    [{"id":"\(clipID)","owner_id":"\(owner)","game_id":"\(game.id)","title":"Synthetic clip",
    "created_at":"2026-01-12T20:00:00Z","item_id":"ignored","video_url":"ignored"}]
    """.utf8)
    let profiles = Data(#"[{"name":"Synthetic player","team":"Synthetic team","number":"4","position":"Guard","season":"2025–26"}]"#.utf8)
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(clipID.uuidString + ".mov")
    defer { try? FileManager.default.removeItem(at: file) }
    try Data([1, 2, 3]).write(to: file)
    let browser = Data("{\"games\":[\(gameJSON)],\"queue\":[]}".utf8)
    let wrapper = try Legacy.convert(owner: owner, gameRows: rows, clipRows: clipRows, profiles: profiles,
                                     browserStates: [browser], files: [clipID: file])
    let (backup, media) = try Backup.read(wrapper)
    #expect(backup.games == [game])
    #expect(backup.clips.map(\.id) == [clipID])
    #expect(backup.profile?.name == "Synthetic player")
    #expect(media.values.first == Data([1, 2, 3]))
    let pending = Data("{\"games\":[],\"queue\":[{\"id\":\"\(UUID())\"}]}".utf8)
    #expect(throws: BackupError.self) {
        try Legacy.convert(owner: owner, gameRows: rows, clipRows: clipRows, profiles: profiles,
                           browserStates: [pending], files: [clipID: file])
    }
    #expect(throws: BackupError.self) {
        try Legacy.convert(owner: owner, gameRows: rows, clipRows: clipRows, profiles: profiles,
                           browserStates: [], files: [:])
    }
    #expect(throws: BackupError.self) {
        try Legacy.convert(owner: UUID(), gameRows: rows, clipRows: clipRows, profiles: profiles,
                           browserStates: [], files: [clipID: file])
    }
}

@Test @MainActor func replacingLibraryUpdatesMatchingGamesAndRemovesOldRecords() throws {
    let container = try Library.open(inMemory: true)
    let existing = sampleGame()
    let obsolete = sampleGame()
    let originalProfile = Profile(name: "Original")
    let original = Backup(games: [existing, obsolete], profile: originalProfile)
    try Library.merge(original, into: container)
    let before = try Library.snapshot(ModelContext(container))
    var corrected = existing
    corrected.notes = "Restored"
    let imported = sampleGame()
    let newProfile = Profile(name: "Restored")
    let replacement = Backup(games: [corrected, imported], profile: newProfile)

    #expect(throws: BackupError.self) {
        try Library.replace(replacement, ifCurrent: Backup(), in: container)
    }
    #expect(try Library.snapshot(ModelContext(container)) == before)

    try Library.replace(replacement, ifCurrent: before, in: container)
    let after = try Library.snapshot(ModelContext(container))
    #expect(after.profile == newProfile)
    #expect(after.games.count == 2)
    #expect(after.games.contains(corrected))
    #expect(after.games.contains(imported))
    #expect(!after.games.contains(obsolete))
    try Library.replace(replacement, ifCurrent: after, in: container)
    #expect(try Library.snapshot(ModelContext(container)) == after)
}

@Test @MainActor func playingTimeRecoversAndPausesAcrossTransitions() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("library.store")
    let start = Date(timeIntervalSince1970: 1_795_990_000)
    var game = sampleGame()
    game.mode = "live"
    game.status = "live"
    game.checkIn(at: start)
    game.checkIn(at: start + 5)

    do {
        let container = try Library.open(storeURL: url)
        try Library.merge(Backup(games: [game]), into: container)
    }
    let reopened = try Library.open(storeURL: url)
    game = try #require(Library.snapshot(ModelContext(reopened)).games.first)
    #expect(game.totalPlayingSeconds(at: start + 30) == 30)

    game.pausePlayingTime(at: start + 30)
    game.pausePlayingTime(at: start + 40)
    #expect(game.totalPlayingSeconds(at: start + 50) == 30)

    game.resumePlayingTime(at: start + 60)
    game.selectPeriod(2, at: start + 70)
    #expect(game.playingTime?.isCheckedIn == true)
    #expect(game.playingTime?.isRunning == false)
    #expect(game.playingSeconds(in: 1, at: start + 75) == 40)
    #expect(game.playingSeconds(in: 2, at: start + 75) == 0)

    game.resumePlayingTime(at: start + 80)
    game.correctPlayingTime(in: 2, seconds: 12, at: start + 85)
    #expect(game.playingTime?.isRunning == true)
    game.checkOut(at: start + 88)
    #expect(game.playingTime?.isCheckedIn == false)
    #expect(game.totalPlayingSeconds(at: start + 90) == 55)
    game.checkIn(at: start + 95)
    game.finalize(at: start + 100)
    game.resumePlayingTime(at: start + 105)
    #expect(game.status == "final")
    #expect(game.playingTime?.isCheckedIn == false)
    #expect(game.playingTime?.isRunning == false)
    #expect(game.playingSeconds(in: 2, at: start + 120) == 20)
    #expect(game.totalPlayingSeconds(at: start + 120) == 60)
    #expect(game.corrections.map(\.kind) == ["playingTime"])
    let backup = Backup(games: [game])
    #expect(try Backup.read(backup.package(media: [:])).0 == backup)
}

@Test func historicalClockDoesNotBecomePlayerTime() throws {
    var oldGame = sampleGame()
    oldGame.period = 3
    oldGame.periodLengthSeconds = 600
    oldGame.clockRemainingSeconds = 420
    oldGame.events = [Play(id: "old-play", stat: "reb", period: 2, time: 1_795_990_000)]
    let decoded = try JSONDecoder().decode(Game.self, from: JSONEncoder().encode(oldGame))
    #expect(decoded == oldGame)
    #expect(decoded.totalPlayingSeconds() == nil)

    var corrected = decoded
    corrected.correctPlayingTime(in: 3, seconds: 0)
    #expect(corrected.totalPlayingSeconds() == 0)
    #expect(corrected.corrections.count == 1)
    #expect(corrected.events == oldGame.events)
}

@Test @MainActor func deletingGameRemovesItsClipsAndPreservesOtherGames() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("library.store")
    let deletedGame = sampleGame()
    let keptGame = sampleGame()
    let media = Data([1, 2, 3])
    let digest = Backup.digest(media)
    let deletedClip = Clip(id: UUID(), gameID: deletedGame.id, title: "Deleted", filename: "game.mov", sha256: digest)
    let keptClip = Clip(id: UUID(), gameID: keptGame.id, title: "Kept", filename: "game.mov", sha256: digest)
    let container = try Library.open(storeURL: url)
    try Library.merge(Backup(games: [deletedGame, keptGame], clips: [deletedClip, keptClip]), into: container)

    try Library.deleteGame(deletedGame.id, from: container)
    try Library.deleteGame(deletedGame.id, from: container)

    let reopened = try Library.open(storeURL: url)
    let remaining = try Library.snapshot(ModelContext(reopened))
    #expect(remaining.games == [keptGame])
    #expect(remaining.clips == [keptClip])
    let backup = try remaining.package(media: [keptClip.storageName: media])
    #expect(try Backup.read(backup).0 == remaining)
}

@Test func editedLiveEventsRoundTripWithLegacyAndSplitRebounds() throws {
    var game = sampleGame()
    game.mode = "live"
    game.events = [
        Play(id: "legacy-rebound", stat: "reb", period: 1, time: 1),
        Play(id: "offensive-rebound", stat: "oreb", period: 2, time: 2),
        Play(id: "shot", stat: "missTwo", period: 2, time: 3)
    ]
    let originalPoints = game.events.reduce(0) { $0 + $1.points }

    game.events[2].stat = "three"
    game.events[2].period = 3
    game.events.append(Play(id: "missed-rebound", stat: "dreb", period: 3, time: 4))
    let editedPoints = game.events.reduce(0) { $0 + $1.points }
    game.us = Game.teamScore(game.us, adjustingForShotPointChange: editedPoints - originalPoints)

    let backup = Backup(games: [game])
    let (decoded, _) = try Backup.read(backup.package(media: [:]))
    let restored = try #require(decoded.games.first)
    #expect(restored == game)
    #expect(restored.us == 55)
    #expect(restored.rebounds == 3)
    #expect(restored.statCounts["three"] == 1)
    #expect(restored.statCounts["missTwo"] == nil)
    #expect(Game.teamScore(1, adjustingForShotPointChange: -3) == 0)

    var boxGame = sampleGame()
    boxGame.counts["reb"] = 4
    #expect(boxGame.rebounds == 4)
}

@Test func gameDayKeepsTheSelectedLocalDateAcrossUTCMidnight() throws {
    let chicago = try #require(TimeZone(identifier: "America/Chicago"))
    let formatter = GameDay.formatter(in: chicago)
    let saved = try #require(formatter.date(from: "2026-12-05"))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = chicago
    let evening = try #require(calendar.date(bySettingHour: 20, minute: 0, second: 0, of: saved))

    #expect(formatter.string(from: evening) == "2026-12-05")
    #expect(GameDay.formatter(in: .gmt).string(from: evening) == "2026-12-06")
    #expect(calendar.component(.day, from: saved) == 5)
}

@Test func teamRecordUsesCompletedGamesAndCanExcludeTournaments() throws {
    let unlabelled = sampleGame()
    var district = Game(date: "2026-01-13", opponent: "District opponent", us: 48, them: 52)
    district.label = .district
    var tournament = Game(date: "2026-01-14", opponent: "Tournament opponent", us: 60, them: 40)
    tournament.label = .tournament
    var live = Game(date: "2026-01-15", opponent: "Live opponent", us: 0, them: 0)
    live.status = "live"
    let priorYear = Game(date: "2025-12-31", opponent: "Prior season", us: 60, them: 40)

    let backup = Backup(games: [unlabelled, district, tournament, live, priorYear])
    let (restored, _) = try Backup.read(backup.package(media: [:]))
    #expect(restored.games == backup.games)
    #expect(restored.games.first?.label == nil)
    #expect(TeamRecord(games: restored.games, year: 2026).displayValue == "2–1")
    #expect(TeamRecord(games: restored.games, year: 2026, districtOnly: true).displayValue == "0–1")
    #expect(TeamRecord(games: restored.games, year: 2026, excludingTournaments: true).displayValue == "1–1")
}

@Test func sameYearTeamSeasonsKeepIndependentRecordsAfterBackup() throws {
    let school = TeamSeason(name: "School", year: 2026, grade: 9, league: .uil)
    let club = TeamSeason(name: "Club", year: 2026, grade: 9, league: .aau)
    let profile = Profile(name: "Player", teamSeasons: [school, club])
    var district = sampleGame()
    district.teamSeasonID = school.id
    district.label = .district
    var tournament = Game(date: "2026-01-14", opponent: "Club opponent", us: 30, them: 40)
    tournament.teamSeasonID = club.id
    tournament.label = .tournament
    let legacy = sampleGame()

    let backup = Backup(games: [district, tournament, legacy], profile: profile)
    let (restored, _) = try Backup.read(backup.package(media: [:]))
    #expect(restored == backup)
    #expect(TeamRecord(games: restored.games, teamSeasonID: school.id).displayValue == "1–0")
    #expect(TeamRecord(games: restored.games, teamSeasonID: club.id).displayValue == "0–1")
    #expect(TeamRecord(games: restored.games, teamSeasonID: club.id, excludingTournaments: true).displayValue == "0–0")
    #expect(TeamRecord(games: restored.games, year: 2026).displayValue == "2–1")
}
