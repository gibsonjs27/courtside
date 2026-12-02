import CourtsideCore
import Foundation

actor MediaStore {
    let cloudContainer: String?
    private let fm = FileManager.default

    init(cloudContainer: String?) { self.cloudContainer = cloudContainer }

    private func localURL(_ name: String) throws -> URL {
        let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                 appropriateFor: nil, create: true)
        let folder = support.appendingPathComponent("Clips", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(name)
    }

    private func cloudURL(_ name: String) throws -> URL {
        guard let cloudContainer, let root = fm.url(forUbiquityContainerIdentifier: cloudContainer) else {
            throw BackupError.invalid("iCloud Drive is unavailable.")
        }
        let folder = root.appendingPathComponent("Documents/Clips", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(name)
    }

    func stage(_ files: [String: Data]) throws {
        for (name, data) in files {
            try data.write(to: localURL(name), options: .atomic)
        }
    }

    func read(_ clip: Clip) throws -> Data {
        try Backup.validate(clip, gameIDs: [clip.gameID])
        let local = try localURL(clip.storageName)
        if let data = try? Data(contentsOf: local, options: .mappedIfSafe), Backup.digest(data) == clip.sha256 {
            return data
        }
        let cloud = try cloudURL(clip.storageName)
        if try cloud.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus == .notDownloaded {
            try fm.startDownloadingUbiquitousItem(at: cloud)
            throw BackupError.invalid("iCloud Drive is downloading this clip. Try again shortly.")
        }
        let data = try coordinatedRead(cloud, securityScoped: false)
        guard Backup.digest(data) == clip.sha256 else { throw BackupError.invalid("The video checksum does not match.") }
        try data.write(to: local, options: .atomic)
        return data
    }

    func playbackURL(_ clip: Clip) throws -> URL {
        _ = try read(clip)
        return try localURL(clip.storageName)
    }

    func copyToDrive(_ clips: [Clip]) throws {
        for clip in clips {
            try Backup.validate(clip, gameIDs: [clip.gameID])
            let local = try localURL(clip.storageName)
            guard fm.fileExists(atPath: local.path) else { continue }
            let destination = try cloudURL(clip.storageName)
            if fm.fileExists(atPath: destination.path) ||
                (try? destination.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true {
                continue
            }
            let data = try Data(contentsOf: local, options: .mappedIfSafe)
            guard Backup.digest(data) == clip.sha256 else { throw BackupError.invalid("The video checksum does not match.") }
            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordinationError: NSError?
            var writeResult: Result<Void, Error>?
            coordinator.coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinationError) { url in
                writeResult = Result { try data.write(to: url, options: .atomic) }
            }
            if let coordinationError { throw coordinationError }
            guard let writeResult else { throw BackupError.invalid("iCloud Drive could not coordinate the video copy.") }
            try writeResult.get()
        }
    }

    func importClip(_ source: URL, gameID: UUID, securityScoped: Bool = true) throws -> (Clip, Data) {
        let data = try coordinatedRead(source, securityScoped: securityScoped)
        guard !data.isEmpty else { throw BackupError.invalid("The video is empty.") }
        let clip = Clip(id: UUID(), gameID: gameID, title: source.deletingPathExtension().lastPathComponent,
                        filename: source.lastPathComponent, sha256: Backup.digest(data),
                        createdAt: Date().ISO8601Format())
        try Backup.validate(clip, gameIDs: [gameID])
        return (clip, data)
    }

    private func coordinatedRead(_ url: URL, securityScoped: Bool) throws -> Data {
        let accessed = securityScoped && url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var readResult: Result<Data, Error>?
        coordinator.coordinate(readingItemAt: url, error: &coordinationError) { coordinatedURL in
            readResult = Result { try Data(contentsOf: coordinatedURL, options: .mappedIfSafe) }
        }
        if let coordinationError { throw coordinationError }
        guard let readResult else { throw BackupError.invalid("The video could not be read.") }
        return try readResult.get()
    }
}
