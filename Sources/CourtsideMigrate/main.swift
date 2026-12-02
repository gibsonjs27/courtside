import CourtsideLegacy
import CourtsideCore
import Foundation

do {
    let args = Array(CommandLine.arguments.dropFirst())
    guard args.count == 3, let owner = UUID(uuidString: args[0]), args[2].hasSuffix(".courtside") else {
        throw BackupError.invalid("Usage: courtside-migrate OWNER_UUID INPUT_DIR OUTPUT.courtside")
    }
    let input = URL(fileURLWithPath: args[1], isDirectory: true)
    let output = URL(fileURLWithPath: args[2], isDirectory: true)
    let fm = FileManager.default
    guard !fm.fileExists(atPath: output.path) else { throw BackupError.invalid("Output already exists.") }
    let entries = try fm.contentsOfDirectory(at: input, includingPropertiesForKeys: [.isRegularFileKey])
    let snapshots = try entries.filter { $0.lastPathComponent.hasPrefix("browser-") && $0.pathExtension == "json" }
        .map { try Data(contentsOf: $0) }
    let media = try fm.contentsOfDirectory(at: input.appendingPathComponent("media", isDirectory: true),
                                          includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
    var files: [UUID: URL] = [:]
    for url in media {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
              let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), files[id] == nil else {
            throw BackupError.invalid("The media folder must contain one regular video per clip UUID.")
        }
        files[id] = url
    }
    let package = try Legacy.convert(owner: owner,
        gameRows: Data(contentsOf: input.appendingPathComponent("private_games.json")),
        clipRows: Data(contentsOf: input.appendingPathComponent("game_clips.json")),
        profiles: Data(contentsOf: input.appendingPathComponent("public_profile.json")),
        browserStates: snapshots, files: files)
    try package.write(to: output, options: .atomic, originalContentsURL: nil)
    print("Wrote Courtside backup. Browser snapshots checked: \(snapshots.count).")
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
