import CourtsideCore
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AVKit
import MapKit
import PhotosUI
import CoreTransferable
import CloudKit
import Charts
#if canImport(FoundationModels)
import FoundationModels
#endif

extension UTType {
    static let courtside = UTType(exportedAs: "com.courtside.backup", conformingTo: .package)
}

private enum CourtsideTheme {
    static let background = Color(red: 0.045, green: 0.055, blue: 0.085)
    static let surface = Color(red: 0.10, green: 0.11, blue: 0.16)
    static let elevatedSurface = Color(red: 0.14, green: 0.15, blue: 0.21)
    static let defaultPrimary = Color(red: 0.22, green: 0.48, blue: 0.95)
    static let defaultSecondary = Color(red: 0.30, green: 0.34, blue: 0.68)
}

private struct CourtsidePalette {
    let primary: Color
    let secondary: Color
    let background: Color
    let surface: Color
    let elevatedSurface: Color

    init(primaryHex: String = "", secondaryHex: String = "") {
        let primaryComponents = Self.components(
            for: primaryHex,
            fallback: (0.22, 0.48, 0.95)
        )
        let secondaryComponents = Self.components(
            for: secondaryHex.isEmpty ? primaryHex : secondaryHex,
            fallback: (0.30, 0.34, 0.68)
        )
        primary = Color(
            red: primaryComponents.0,
            green: primaryComponents.1,
            blue: primaryComponents.2
        )
        secondary = Color(
            red: secondaryComponents.0,
            green: secondaryComponents.1,
            blue: secondaryComponents.2
        )
        background = Self.tinted(
            base: (0.025, 0.030, 0.045),
            with: primaryComponents,
            amount: 0.14
        )
        surface = Self.tinted(
            base: (0.075, 0.080, 0.115),
            with: primaryComponents,
            amount: 0.18
        )
        elevatedSurface = Self.tinted(
            base: (0.115, 0.120, 0.160),
            with: secondaryComponents,
            amount: 0.22
        )
    }

    var glow: LinearGradient {
        LinearGradient(colors: [primary, secondary], startPoint: .leading, endPoint: .trailing)
    }

    private static func components(
        for hex: String,
        fallback: (Double, Double, Double)
    ) -> (Double, Double, Double) {
        let value = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard value.count == 6, let number = UInt64(value, radix: 16) else { return fallback }
        return (
            Double((number >> 16) & 0xFF) / 255,
            Double((number >> 8) & 0xFF) / 255,
            Double(number & 0xFF) / 255
        )
    }

    private static func tinted(
        base: (Double, Double, Double),
        with accent: (Double, Double, Double),
        amount: Double
    ) -> Color {
        Color(
            red: base.0 * (1 - amount) + accent.0 * amount,
            green: base.1 * (1 - amount) + accent.1 * amount,
            blue: base.2 * (1 - amount) + accent.2 * amount
        )
    }
}

private struct CourtsidePaletteKey: EnvironmentKey {
    static let defaultValue = CourtsidePalette()
}

private extension EnvironmentValues {
    var courtsidePalette: CourtsidePalette {
        get { self[CourtsidePaletteKey.self] }
        set { self[CourtsidePaletteKey.self] = newValue }
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.courtside]
    var backup: Backup
    var media: [String: Data]

    init(backup: Backup, media: [String: Data]) { self.backup = backup; self.media = media }

    init(configuration: ReadConfiguration) throws {
        (backup, media) = try Backup.read(configuration.file)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try backup.package(media: media)
    }
}

@main
struct CourtsideApp: App {
    var body: some Scene {
        WindowGroup {
            CourtsideRootView()
        }
    }
}

private enum LibraryLoadState {
    case opening
    case ready(ModelContainer)
    case failed(String)
}

private enum ICloudReadiness: Equatable {
    case localOnly
    case checking
    case ready
    case noAccount
    case restricted
    case temporarilyUnavailable
    case driveUnavailable
    case error
}

private struct ICloudSyncStatusView: View {
    let cloudContainer: String?
    @State private var readiness: ICloudReadiness = .checking
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: symbolName)
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(symbolColor)

                Text(title)
                    .font(.title2.weight(.bold))

                Text(detail)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if readiness == .checking {
                    ProgressView()
                } else {
                    Button("Check Again", systemImage: "arrow.clockwise") {
                        Task { await refresh() }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("iCloud Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await refresh() }
    }

    private var symbolName: String {
        switch readiness {
        case .ready: "checkmark.icloud.fill"
        case .checking: "icloud.and.arrow.up"
        case .localOnly: "icloud.slash"
        case .noAccount, .restricted, .temporarilyUnavailable, .driveUnavailable, .error: "exclamationmark.icloud.fill"
        }
    }

    private var symbolColor: Color {
        readiness == .ready ? .green : readiness == .checking ? .secondary : .orange
    }

    private var title: String {
        switch readiness {
        case .ready: "iCloud is ready"
        case .checking: "Checking iCloud"
        case .localOnly: "Local build"
        case .noAccount: "Sign in to iCloud"
        case .restricted: "iCloud is restricted"
        case .temporarilyUnavailable: "iCloud is temporarily unavailable"
        case .driveUnavailable: "iCloud Drive is unavailable"
        case .error: "iCloud needs attention"
        }
    }

    private var detail: String {
        switch readiness {
        case .ready:
            "Private game metadata will sync through CloudKit, and videos can copy to your personal And 1 Stats Tracker folder in iCloud Drive."
        case .checking:
            "Checking this device’s signed-in Apple Account and iCloud Drive access."
        case .localOnly:
            "This local development build does not include the signed CloudKit configuration."
        case .noAccount:
            "Sign in to the same Apple Account on both devices, then check again."
        case .restricted:
            "An account restriction is preventing And 1 Stats Tracker from accessing iCloud."
        case .temporarilyUnavailable:
            "Keep your local records. iCloud will be checked again after it becomes available."
        case .driveUnavailable:
            "CloudKit is available, but this device cannot currently access the And 1 Stats Tracker iCloud Drive folder."
        case .error:
            "And 1 Stats Tracker could not verify the iCloud container. Confirm that this is the signed Cloud build."
        }
    }

    @MainActor
    private func refresh() async {
        guard let cloudContainer, !cloudContainer.isEmpty else {
            readiness = .localOnly
            return
        }

        readiness = .checking
        do {
            let status = try await CKContainer(identifier: cloudContainer).accountStatus()
            switch status {
            case .available:
                readiness = FileManager.default.url(forUbiquityContainerIdentifier: cloudContainer) == nil
                    ? .driveUnavailable
                    : .ready
            case .noAccount: readiness = .noAccount
            case .restricted: readiness = .restricted
            case .temporarilyUnavailable: readiness = .temporarilyUnavailable
            case .couldNotDetermine: readiness = .error
            @unknown default: readiness = .error
            }
        } catch {
            readiness = .error
        }
    }
}

private struct CourtsideRootView: View {
    private let cloud = Bundle.main.object(forInfoDictionaryKey: "CourtsideCloudContainer") as? String
    @State private var loadState = LibraryLoadState.opening

    var body: some View {
        Group {
            switch loadState {
            case .opening:
                LaunchExperience()
                    .transition(.opacity)
            case .ready(let container):
                LibraryView(container: container, cloud: cloud)
                    .modelContainer(container)
                    .tint(CourtsideTheme.defaultPrimary)
                    .preferredColorScheme(.dark)
                    .transition(.opacity)
            case .failed(let message):
                ContentUnavailableView(
                    "Couldn’t Open And 1 Stats Tracker",
                    systemImage: "externaldrive.badge.exclamationmark",
                    description: Text(message)
                )
            }
        }
        .task {
            guard case .opening = loadState else { return }
            do {
                // Commit the branded launch experience before doing any synchronous
                // persistence work. The three-second presentation is intentional;
                // it never relies on the debugger's slower device-attach path.
                await Task.yield()
                try? await Task.sleep(for: .seconds(3))
                let container = try Library.open(cloudContainer: cloud)
                withAnimation(.easeOut(duration: 0.2)) {
                    loadState = .ready(container)
                }
            } catch {
                loadState = .failed(error.localizedDescription)
            }
        }
    }
}

private struct LaunchExperience: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.02, green: 0.03, blue: 0.08), Color(red: 0.05, green: 0.16, blue: 0.35)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            CourtBackdrop()
                .opacity(0.72)
            VStack(spacing: 16) {
                Group {
                    if reduceMotion {
                        Image("CourtsideAppIcon1024")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 122, height: 122)
                            .clipShape(.rect(cornerRadius: 26))
                    } else {
                        StartupBasketball()
                            .frame(width: 240, height: 180)
                    }
                }
                .accessibilityHidden(true)
                Text("AND 1 STATS TRACKER")
                    .font(.system(.title, design: .rounded).weight(.heavy))
                    .tracking(4)
                Text("Build the story. Own the moment.")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .foregroundStyle(.white)
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("And 1 Stats Tracker loading")
    }
}

private struct StartupBasketball: View {
    @State private var startedAt = Date.now
    private let rim = CGRect(x: 77, y: 88, width: 86, height: 18)
    private let rimOrange = Color(red: 1, green: 0.38, blue: 0.12)
    private let ink = Color(red: 0.025, green: 0.05, blue: 0.12)

    var body: some View {
        TimelineView(.animation) { timeline in
            let elapsed = max(0, timeline.date.timeIntervalSince(startedAt))
            Canvas { context, _ in
                drawBackboard(in: context)
                let mesh = net(at: elapsed)
                context.stroke(mesh, with: .color(ink.opacity(0.9)),
                               style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round))
                context.stroke(mesh, with: .color(.white.opacity(0.82)),
                               style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))
                drawRim(in: context, front: false)
                drawImpact(in: context, at: elapsed)
                drawBall(in: context, at: elapsed)
                drawRim(in: context, front: true)
                if elapsed > 1.49 {
                    context.stroke(mesh, with: .color(.white.opacity(0.45)),
                                   style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    private func drawBackboard(in context: GraphicsContext) {
        let bounds = CGRect(x: 50, y: 40, width: 140, height: 58)
        let board = Path(roundedRect: bounds, cornerRadius: 8)
        context.fill(board, with: .linearGradient(
            Gradient(colors: [Color(red: 0.33, green: 0.55, blue: 0.76),
                              Color(red: 0.1, green: 0.21, blue: 0.40)]),
            startPoint: CGPoint(x: 58, y: 40), endPoint: CGPoint(x: 177, y: 100)
        ))
        context.stroke(board, with: .color(ink), lineWidth: 6)
        context.stroke(board, with: .color(Color(red: 0.61, green: 0.78, blue: 0.91)), lineWidth: 2)
        let target = Path(roundedRect: CGRect(x: 94, y: 58, width: 52, height: 34), cornerRadius: 2)
        context.stroke(target, with: .color(ink), lineWidth: 4)
        context.stroke(target, with: .color(.white.opacity(0.85)), lineWidth: 1.7)
        let mount = Path(roundedRect: CGRect(x: 111, y: 88, width: 18, height: 13), cornerRadius: 3)
        context.fill(mount, with: .color(ink))
        context.stroke(mount, with: .color(rimOrange), lineWidth: 2)
    }

    private func drawRim(in context: GraphicsContext, front: Bool) {
        let arc = rimArc(front: front)
        context.stroke(arc, with: .color(ink), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        context.stroke(arc, with: .color(front ? rimOrange : rimOrange.opacity(0.72)),
                       style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
        if front {
            let highlight = arc.offsetBy(dx: 0, dy: -1)
            context.stroke(highlight, with: .color(.yellow.opacity(0.72)),
                           style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }

    private func drawImpact(in context: GraphicsContext, at time: Double) {
        let hit = time < 0.84 ? 0.52 : 1.08
        let age = time - hit
        guard age >= 0, age < 0.15 else { return }
        let direction: CGFloat = hit < 1 ? -1 : 1
        let side: CGFloat = direction < 0 ? rim.minX : rim.maxX
        let spread = age * 24
        let marks = Path { path in
            for (dx, dy) in [(8.0, -9.0), (10.0, 0.0), (7.0, 9.0)] {
                path.move(to: CGPoint(x: side + direction * (5 + spread), y: rim.midY + dy * 0.5))
                path.addLine(to: CGPoint(x: side + direction * (5 + dx + spread), y: rim.midY + dy))
            }
        }
        context.stroke(marks, with: .color(.yellow.opacity(1 - age / 0.15)),
                       style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
    }

    private func rimArc(front: Bool) -> Path {
        let sign: CGFloat = front ? 1 : -1
        return Path { path in
            path.move(to: CGPoint(x: rim.minX, y: rim.midY))
            path.addCurve(to: CGPoint(x: rim.maxX, y: rim.midY),
                          control1: CGPoint(x: rim.minX, y: rim.midY + sign * 12),
                          control2: CGPoint(x: rim.maxX, y: rim.midY + sign * 12))
        }
    }

    private func net(at time: Double) -> Path {
        let swish = max(0, time - 1.38)
        let swing = time > 1.38 ? sin(swish * 19) * exp(-swish * 5) * 8 : 0
        let rows: [[CGPoint]] = (0...4).map { row in
            let progress = CGFloat(row) / 4
            let width = 78 - 38 * progress
            return (0...6).map { column in
                let fraction = CGFloat(column) / 6
                let offset = row % 2 == 1 && (1...5).contains(column) ? width / 12 : 0
                return CGPoint(x: 120 - width / 2 + fraction * width + offset + swing * progress,
                               y: 101 + progress * 49 + sin(fraction * .pi) * 5)
            }
        }
        return Path { path in
            for row in 0..<4 {
                for column in 0...6 {
                    path.move(to: rows[row][column])
                    path.addLine(to: rows[row + 1][column])
                    let neighbor = row % 2 == 0 ? column - 1 : column + 1
                    if (0...6).contains(neighbor) {
                        path.move(to: rows[row][column])
                        path.addLine(to: rows[row + 1][neighbor])
                    }
                }
            }
            path.addLines(rows[4])
        }
    }

    private func drawBall(in context: GraphicsContext, at time: Double) {
        guard time < 1.92 else { return }
        let center = ballCenter(at: time)
        let radius: CGFloat = 15
        let shape = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        var ball = context
        ball.opacity = min(1, (1.92 - time) / 0.2)
        ball.translateBy(x: center.x, y: center.y)
        ball.rotate(by: .degrees(time * 175))
        ball.fill(shape, with: .radialGradient(
            Gradient(colors: [Color(red: 1, green: 0.67, blue: 0.26), .orange,
                              Color(red: 0.65, green: 0.19, blue: 0.04)]),
            center: CGPoint(x: -5, y: -7), startRadius: 0, endRadius: 24
        ))
        ball.stroke(shape, with: .color(ink), lineWidth: 2.4)
        ball.clip(to: shape)
        let grain = Path { path in
            for row in 0..<7 {
                for column in 0..<7 {
                    let x = -12.5 + CGFloat(column) * 4
                    let y = -12.5 + CGFloat(row) * 4 + (column % 2 == 0 ? 0 : 1)
                    path.addEllipse(in: CGRect(x: x, y: y, width: 0.8, height: 0.8))
                }
            }
        }
        ball.fill(grain, with: .color(ink.opacity(0.23)))
        let seams = Path { path in
            path.move(to: CGPoint(x: -15, y: 0))
            path.addLine(to: CGPoint(x: 15, y: 0))
            path.move(to: CGPoint(x: 0, y: -15))
            path.addLine(to: CGPoint(x: 0, y: 15))
            path.move(to: CGPoint(x: -10, y: -12))
            path.addQuadCurve(to: CGPoint(x: -10, y: 12), control: CGPoint(x: 2, y: 0))
            path.move(to: CGPoint(x: 10, y: -12))
            path.addQuadCurve(to: CGPoint(x: 10, y: 12), control: CGPoint(x: -2, y: 0))
        }
        ball.stroke(seams, with: .color(.black.opacity(0.72)), lineWidth: 1.1)
    }

    private func ballCenter(at time: Double) -> CGPoint {
        switch time {
        case ..<0.52:
            let t = time / 0.52
            return CGPoint(x: 43 + 36 * t, y: 15 + 67 * t * t)
        case ..<1.08:
            let t = (time - 0.52) / 0.56
            return CGPoint(x: 79 + 81 * t, y: 82 - 176 * t * (1 - t))
        case ..<1.45:
            let t = (time - 1.08) / 0.37
            return CGPoint(x: 160 - 40 * t, y: 82 - 84 * t * (1 - t))
        default:
            let t = (time - 1.45) / 0.47
            return CGPoint(x: 120, y: 82 + 110 * t * t)
        }
    }
}

private struct Playback: Identifiable {
    let id = UUID()
    let url: URL
}

private struct SelectedProfilePhoto: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { data in
            Self(data: data)
        }
    }
}

private struct SelectedPhotoVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("Photo Library Video")
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return Self(url: destination)
        }
    }
}

private struct PhotosVideoImportButton: View {
    let isDisabled: Bool
    let onSelection: (URL) -> Void
    let onError: (String) -> Void

    @State private var selection: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $selection, matching: .videos) {
            Label("Add Video from Photos", systemImage: "photo.on.rectangle")
        }
        .disabled(isDisabled)
        .onChange(of: selection) { _, item in
            guard let item else { return }
            Task {
                do {
                    guard let video = try await item.loadTransferable(type: SelectedPhotoVideo.self) else {
                        throw BackupError.invalid("The selected video could not be loaded.")
                    }
                    await MainActor.run {
                        selection = nil
                        onSelection(video.url)
                    }
                } catch {
                    let description = error.localizedDescription
                    await MainActor.run {
                        selection = nil
                        onError(description)
                    }
                }
            }
        }
    }
}

struct LibraryView: View {
    let container: ModelContainer
    let cloud: String?
    @State private var media: MediaStore

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query private var records: [LibraryRecord]
    @State private var backup = Backup()
    @State private var document: BackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var choosingReplacement = false
    @State private var pendingReplacement: (backup: Backup, files: [String: Data])?
    @State private var replacementAfterExport: (backup: Backup, files: [String: Data], current: Backup)?
    @State private var clipGame: Game?
    @State private var clipToEdit: Clip?
    @State private var newGame = false
    @State private var startingLiveGame = false
    @State private var gameToEdit: Game?
    @State private var liveGame: Game?
    @State private var editingProfile = false
    @State private var showingPlayerCard = false
    @State private var libraryDestination: LibraryDestination?
    @State private var showingICloudStatus = false
    @State private var opponent = ""
    @State private var us = ""
    @State private var them = ""
    @State private var newGameVenue = ""
    @State private var newGameLabel: GameLabel?
    @State private var newGameTeamSeasonID: UUID?
    @AppStorage("selectedTeamSeasonID") private var selectedTeamSeasonKey = ""

    private var teamSeasons: [TeamSeason] { backup.profile?.teamSeasons ?? [] }

    private var selectedTeamSeason: Binding<UUID?> {
        Binding {
            teamSeasons.first { $0.id.uuidString == selectedTeamSeasonKey }?.id
        } set: { id in
            selectedTeamSeasonKey = id?.uuidString ?? ""
        }
    }
    @AppStorage("excludeTournamentGamesFromRecord") private var excludeTournamentGames = false
    @State private var busy = false
    @State private var message: String?
    @State private var playback: Playback?

    init(container: ModelContainer, cloud: String?) {
        self.container = container
        self.cloud = cloud
        _media = State(initialValue: MediaStore(cloudContainer: cloud))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LibraryOverview(
                        profile: backup.profile,
                        summary: AnalyticsSummary(games: backup.games),
                        games: backup.games,
                        excludeTournamentGames: excludeTournamentGames,
                        selectedTeamSeasonID: selectedTeamSeason,
                        onShowPlayer: { showingPlayerCard = true }
                    )
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                Section("Player") {
                    if let profile = backup.profile {
                        PlayerSummary(
                            name: profile.name,
                            team: profile.team,
                            number: profile.number,
                            position: profile.position
                        )
                    } else {
                        Button("Set Up Player Profile", systemImage: "person.crop.circle") {
                            editingProfile = true
                        }
                    }
                    playerShortcuts
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                }
                GameListSection(games: backup.games) { game in
                    gameDetails(game)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(CourtBackdrop())
            .frame(maxWidth: horizontalSizeClass == .regular ? 960 : .infinity)
            .frame(maxWidth: .infinity)
            .navigationDestination(item: $libraryDestination) { destination in
                switch destination {
                case .games:
                    List {
                        GameListSection(games: backup.games) { game in
                            gameDetails(game)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .background(CourtBackdrop())
                    .navigationTitle("Games")
                case .videos:
                    videosList
                case .stats:
                    AnalyticsView(games: backup.games)
                case .settings:
                    settings
                case .help:
                    CourtsideHelpView(page: .help)
                case .about:
                    CourtsideHelpView(page: .about)
                }
            }
            .navigationTitle("And 1 Stats Tracker")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu("Library", systemImage: "ellipsis.circle") {
                        Button("Player Profile", systemImage: "person.crop.circle") { editingProfile = true }
                        Button("Settings", systemImage: "gearshape") { libraryDestination = .settings }
                        Button("How to Use", systemImage: "questionmark.circle") { libraryDestination = .help }
                        Button("About And 1 Stats Tracker", systemImage: "info.circle") { libraryDestination = .about }
                    }
                    .disabled(busy)
                    Menu("Add Game", systemImage: "plus") {
                        Button("Start Live Game", systemImage: "record.circle") { startingLiveGame = true }
                        Button("Add Final Score", systemImage: "square.and.pencil") { newGame = true }
                    }
                    .disabled(busy)
                }
            }
            .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: .rect(cornerRadius: 12)) } }
        }
        .tint(activePalette.primary)
        .environment(\.courtsidePalette, activePalette)
        .task { reload(); syncVideos() }
        .onChange(of: records.map(\.payload)) { reload() }
        .onChange(of: scenePhase) {
            if scenePhase == .active { reload(); syncVideos() }
        }
        .sheet(isPresented: $newGame) { gameForm }
        .sheet(isPresented: $startingLiveGame) {
            LiveGameSetup(teamSeasons: teamSeasons, initialTeamSeasonID: selectedTeamSeason.wrappedValue) {
                opponent, venue, label, teamSeasonID in
                startLiveGame(opponent: opponent, venue: venue, label: label, teamSeasonID: teamSeasonID)
            }
        }
        .sheet(isPresented: $editingProfile) {
            ProfileEditor(profile: backup.profile) { profile in
                perform {
                    try Library.saveProfile(profile, into: container)
                    reload()
                    message = "Player profile saved."
                }
            }
        }
        .sheet(isPresented: $showingPlayerCard) {
            PlayerProfileCard(profile: backup.profile, summary: AnalyticsSummary(games: backup.games)) {
                showingPlayerCard = false
                editingProfile = true
            }
        }
        .sheet(isPresented: $showingICloudStatus) {
            ICloudSyncStatusView(cloudContainer: cloud)
        }
        .sheet(item: $gameToEdit) { game in
            GameEditor(game: game, teamSeasons: teamSeasons) { updated in
                try Library.update(updated, into: container, replacing: game)
                reload()
                message = "Game saved."
            }
        }
        .sheet(item: $clipToEdit) { clip in
            ClipEditor(clip: clip) { updated in
                perform {
                    try Library.update(updated, into: container)
                    reload()
                    message = "Highlight saved."
                }
            }
        }
        .fullScreenCover(item: $liveGame) { game in
            LiveGameTracker(game: game, onUpdate: persistLiveGame)
                .tint(activePalette.primary)
                .environment(\.courtsidePalette, activePalette)
        }
        .sheet(item: $playback) { VideoPlayer(player: AVPlayer(url: $0.url)) }
        .fileImporter(isPresented: $importing, allowedContentTypes: clipGame == nil ? [.courtside] : [.movie]) { result in
            let game = clipGame
            let replacing = choosingReplacement
            clipGame = nil
            choosingReplacement = false
            perform {
                let url = try result.get()
                if let game {
                    let (clip, data) = try await media.importClip(url, gameID: game.id)
                    try await media.stage([clip.storageName: data])
                    try Library.merge(Backup(games: [game], clips: [clip]), into: container)
                } else {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    let (incoming, files) = try await Task.detached { try Self.readBackup(url) }.value
                    if replacing {
                        pendingReplacement = (incoming, files)
                        return
                    }
                    try await media.stage(files)
                    try Library.merge(incoming, into: container)
                    message = "Backup imported."
                }
                reload()
                syncVideos()
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentTypes: [.courtside],
                      defaultFilename: replacementAfterExport == nil ? "And 1 Stats Tracker Backup" : "And 1 Stats Tracker Before Replacement",
                      onCompletion: finishExport,
                      onCancellation: {
                          document = nil
                          replacementAfterExport = nil
                      })
        .alert("Replace Library from Backup?", isPresented: Binding(
            get: { pendingReplacement != nil },
            set: { if !$0 { pendingReplacement = nil } }
        ), presenting: pendingReplacement) { replacement in
            Button("Save Backup and Replace", role: .destructive) {
                pendingReplacement = nil
                prepareReplacement(replacement)
            }
            Button("Cancel", role: .cancel) {}
        } message: { replacement in
            Text("Replace the current profile, games, and clips with the selected backup (\(replacement.backup.games.count) games and \(replacement.backup.clips.count) clips). Save a copy of the current library first. If iCloud sync is enabled, these changes can sync to your other devices.")
        }
        .alert("And 1 Stats Tracker", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var playerShortcuts: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            shortcut("Games", symbol: "sportscourt", count: backup.games.count, destination: .games)
            shortcut("Videos", symbol: "play.rectangle", count: backup.clips.count, destination: .videos)
            shortcut("Stats", symbol: "chart.bar.xaxis", destination: .stats)
        }
    }

    private func shortcut(_ label: String, symbol: String, count: Int? = nil,
                          destination: LibraryDestination) -> some View {
        Button { libraryDestination = destination } label: {
            LibraryMetric(value: count, label: label, symbol: symbol)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .accessibilityValue(count.map { $0.formatted() } ?? "")
    }

    private var settings: some View {
        List {
            Section("Support & Privacy") {
                Link("Privacy Policy", destination: URL(string: "https://gibsonjs27.github.io/privacy.html")!)
                Link("Contact Support", destination: URL(string: "https://gibsonjs27.github.io/privacy.html#support")!)
            }
            Section("Player") {
                Button("Player Profile", systemImage: "person.crop.circle") { editingProfile = true }
            }
            Section {
                Toggle("Exclude tournament games", isOn: $excludeTournamentGames)
            } header: {
                Text("Team Record")
            } footer: {
                Text("Show the regular-season record on the dashboard. Tournament games stay in your library and player stats.")
            }
            Section {
                Button("iCloud Sync Status", systemImage: "icloud") { showingICloudStatus = true }
                if cloud != nil {
                    Button("Copy Videos to iCloud Drive", systemImage: "icloud.and.arrow.up") {
                        perform {
                            try await media.copyToDrive(backup.clips)
                            message = "Local videos are staged in the iCloud Drive folder."
                        }
                    }
                }
            } header: {
                Text("iCloud")
            } footer: {
                if cloud == nil {
                    Text("This build stores the library on this device.")
                } else {
                    Text("Game, player, and clip details sync automatically when iCloud is available. Video files use the And 1 Stats Tracker folder in iCloud Drive.")
                }
            }
            Section {
                Button("Import Backup", systemImage: "square.and.arrow.down") { chooseBackup() }
                Button("Export Backup", systemImage: "square.and.arrow.up", action: export)
            } header: {
                Text("Backups")
            } footer: {
                Text("Import adds records and skips identical copies. Export saves a portable .courtside backup with the original videos.")
            }
            Section {
                Button(role: .destructive) { chooseBackup(replacing: true) } label: {
                    Label("Replace Library from Backup", systemImage: "arrow.trianglehead.clockwise")
                }
            } header: {
                Text("Library Replacement")
            } footer: {
                Text("Replacing the library requires confirmation and a backup of your current library.")
            }
        }
        .disabled(busy)
        .scrollContentBackground(.hidden)
        .background(CourtBackdrop())
        .navigationTitle("Settings")
    }

    private func chooseBackup(replacing: Bool = false) {
        choosingReplacement = replacing
        clipGame = nil
        importing = true
    }

    private var activePalette: CourtsidePalette {
        CourtsidePalette(
            primaryHex: backup.profile?.themePrimary ?? "",
            secondaryHex: backup.profile?.themeSecondary ?? ""
        )
    }

    private var gameForm: some View {
        NavigationStack {
            Form {
                TextField("Opponent", text: $opponent)
                TextField("Our score", text: $us).keyboardType(.numberPad)
                TextField("Their score", text: $them).keyboardType(.numberPad)
                GameVenuePicker(venue: $newGameVenue)
                GameLabelPicker(label: $newGameLabel)
                TeamSeasonPicker(seasons: teamSeasons, selection: $newGameTeamSeasonID)
            }
            .navigationTitle("Add Game")
            .onAppear { newGameTeamSeasonID = selectedTeamSeason.wrappedValue }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { newGame = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let home = Int(us), let away = Int(them), home >= 0, away >= 0 else { return }
                        var game = Game(date: GameDay.formatter().string(from: .now),
                                        opponent: opponent.trimmingCharacters(in: .whitespacesAndNewlines),
                                        us: home, them: away)
                        game.venue = newGameVenue.nilIfBlank
                        game.label = newGameLabel
                        game.teamSeasonID = newGameTeamSeasonID
                        game.playerID = backup.profile?.id
                        newGame = false
                        perform {
                            try Library.merge(Backup(games: [game]), into: container)
                            reload()
                            opponent = ""
                            us = ""
                            them = ""
                            newGameVenue = ""
                            newGameLabel = nil
                        }
                    }.disabled(opponent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                               (Int(us) ?? -1) < 0 || (Int(them) ?? -1) < 0)
                }
            }
        }
    }

    private var videosList: some View {
        let games = Dictionary(uniqueKeysWithValues: backup.games.map { ($0.id, $0) })
        return List {
            if backup.clips.isEmpty {
                ContentUnavailableView(
                    "No videos yet",
                    systemImage: "play.rectangle",
                    description: Text("Add a video from a game to see it here.")
                )
                .listRowBackground(Color.clear)
            }
            ForEach(backup.clips) { clip in
                let game = games[clip.gameID]
                HighlightClipRow(clip: clip, onPlay: { play(clip) }, onEdit: {
                    clipToEdit = clip
                }, gameContext: game.map { game in
                    [game.opponent.nilIfBlank, game.date].compactMap { $0 }.joined(separator: " · ")
                })
                .disabled(busy)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(CourtBackdrop())
        .navigationTitle("Videos")
    }

    private func play(_ clip: Clip) {
        perform { playback = Playback(url: try await media.playbackURL(clip)) }
    }

    private func gameDetails(_ selectedGame: Game) -> some View {
        let game = backup.games.first { $0.id == selectedGame.id } ?? selectedGame
        let stats = AnalyticsGameValues(game: game)
        let clips = backup.clips.filter { $0.gameID == game.id }
        return List {
            Section {
                GameScoreSummary(game: game, stats: stats)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            if let season = teamSeasons.first(where: { $0.id == game.teamSeasonID }) {
                Section("Team Season") {
                    Text(season.title)
                }
            }
            if let time = game.playingTime {
                Section("Playing Time by Period") {
                    ForEach(Set(1...4).union(time.secondsByPeriod.keys).union([game.period]).sorted(), id: \.self) { period in
                        LabeledContent(playingTimePeriodLabel(period),
                                       value: playingTimeLabel(game.playingSeconds(in: period)))
                    }
                }
            }
            Section("Shooting") {
                GameStatLine(label: "2PT Made", count: stats.counts["two", default: 0])
                GameStatLine(label: "2PT Missed", count: stats.counts["missTwo", default: 0])
                GameStatLine(label: "3PT Made", count: stats.threePointersMade)
                GameStatLine(label: "3PT Missed", count: stats.counts["missThree", default: 0])
                GameStatLine(label: "Free Throws Made", count: stats.freeThrowsMade)
                GameStatLine(label: "Free Throws Missed", count: stats.counts["missFree", default: 0])
            }
            Section("Other Stats") {
                GameStatLine(label: "Rebounds", count: stats.rebounds)
                GameStatLine(label: "Assists", count: stats.assists)
                GameStatLine(label: "Steals", count: stats.steals)
                GameStatLine(label: "Blocks", count: stats.blocks)
                GameStatLine(label: "Turnovers", count: stats.turnovers)
                GameStatLine(label: "Fouls", count: stats.counts["foul", default: 0])
            }
            if !game.notes.isEmpty {
                Section("Notes") { Text(game.notes) }
            }
            if !game.corrections.isEmpty {
                Section("Correction History") {
                    CorrectionHistorySection(corrections: game.corrections)
                }
            }
            Section("Video") {
                ForEach(clips) { clip in
                    HighlightClipRow(clip: clip, onPlay: { play(clip) }, onEdit: {
                        clipToEdit = clip
                    })
                    .disabled(busy)
                }
                PhotosVideoImportButton(isDisabled: busy, onSelection: { source in
                    importPhotoVideo(source, for: game)
                }, onError: { error in
                    message = error
                })
                Button("Add Video from Files", systemImage: "folder") {
                    clipGame = game
                    importing = true
                }
                .disabled(busy)
            }
            Section {
                DeleteGameButton(game: game, hasClips: !clips.isEmpty) {
                    try Library.deleteGame(game.id, from: container)
                    reload()
                }
                .disabled(busy)
            }
        }
        .scrollContentBackground(.hidden)
        .background(CourtBackdrop())
        .navigationTitle(game.opponent)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { gameToEdit = game }.disabled(busy)
            }
            if game.status == "live" {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Resume", systemImage: "record.circle") { liveGame = game }.disabled(busy)
                }
            }
        }
    }

    private func importPhotoVideo(_ source: URL, for game: Game) {
        perform {
            defer { try? FileManager.default.removeItem(at: source) }
            let (clip, data) = try await media.importClip(source, gameID: game.id, securityScoped: false)
            try await media.stage([clip.storageName: data])
            try Library.merge(Backup(games: [game], clips: [clip]), into: container)
            reload()
            syncVideos()
            message = "Video added from Photos."
        }
    }

    private func startLiveGame(opponent: String, venue: String?, label: GameLabel?, teamSeasonID: UUID?) {
        var game = Game(date: GameDay.formatter().string(from: .now), opponent: opponent, us: 0, them: 0)
        game.venue = venue
        game.label = label
        game.teamSeasonID = teamSeasonID
        game.status = "live"
        game.mode = "live"
        game.period = 1
        game.playerID = backup.profile?.id

        do {
            try Library.merge(Backup(games: [game]), into: container)
            reload()
            liveGame = game
        } catch {
            message = error.localizedDescription
        }
    }

    private func persistLiveGame(_ game: Game, replacing previous: Game) throws {
        try Library.update(game, into: container, replacing: previous)
        reload()
    }

    private nonisolated static func readBackup(_ url: URL) throws -> (Backup, [String: Data]) {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: Result<(Backup, [String: Data]), Error>?
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { source in
            result = Result { try Backup.read(FileWrapper(url: source, options: [])) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw BackupError.invalid("The backup could not be read.") }
        return try result.get()
    }

    private func reload() {
        do { backup = try Library.snapshot(ModelContext(container)) }
        catch { message = error.localizedDescription }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await operation() }
            catch { message = error.localizedDescription }
        }
    }

    private func syncVideos() {
        guard cloud != nil else { return }
        let clips = backup.clips
        Task {
            // A later foreground session retries local media if the Drive is unavailable.
            try? await media.copyToDrive(clips)
        }
    }

    private func backupDocument(for snapshot: Backup) async throws -> BackupDocument {
        var files: [String: Data] = [:]
        for clip in snapshot.clips where files[clip.storageName] == nil {
            files[clip.storageName] = try await media.read(clip)
        }
        return BackupDocument(backup: snapshot, media: files)
    }

    private func export() {
        perform {
            let snapshot = try Library.snapshot(ModelContext(container))
            document = try await backupDocument(for: snapshot)
            exporting = true
        }
    }

    private func prepareReplacement(_ replacement: (backup: Backup, files: [String: Data])) {
        perform {
            let current = try Library.snapshot(ModelContext(container))
            document = try await backupDocument(for: current)
            replacementAfterExport = (replacement.backup, replacement.files, current)
            exporting = true
        }
    }

    private func finishExport(_ result: Result<URL, Error>) {
        let replacement = replacementAfterExport
        replacementAfterExport = nil
        document = nil
        if case .failure(let error) = result {
            message = error.localizedDescription
        } else if let replacement {
            perform {
                try await media.stage(replacement.files)
                try Library.replace(replacement.backup, ifCurrent: replacement.current, in: container)
                reload()
                syncVideos()
                message = "Library replaced."
            }
        }
    }
}

private struct LiveGameSetup: View {
    let teamSeasons: [TeamSeason]
    let onStart: (String, String?, GameLabel?, UUID?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var opponent = ""
    @State private var venue = ""
    @State private var label: GameLabel?
    @State private var teamSeasonID: UUID?

    init(teamSeasons: [TeamSeason], initialTeamSeasonID: UUID?,
         onStart: @escaping (String, String?, GameLabel?, UUID?) -> Void) {
        self.teamSeasons = teamSeasons
        _teamSeasonID = State(initialValue: initialTeamSeasonID)
        self.onStart = onStart
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Game") {
                    TextField("Opponent", text: $opponent)
                        .textInputAutocapitalization(.words)
                    GameVenuePicker(venue: $venue)
                    GameLabelPicker(label: $label)
                    TeamSeasonPicker(seasons: teamSeasons, selection: $teamSeasonID)
                }
                Section {
                    Text("The game is saved immediately and can be resumed even without a connection.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Start Live Game")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        onStart(opponent.trimmingCharacters(in: .whitespacesAndNewlines), venue.nilIfBlank, label, teamSeasonID)
                        dismiss()
                    }
                    .disabled(opponent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct LiveGameTracker: View {
    let onUpdate: (Game, Game) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.courtsidePalette) private var palette
    @State private var game: Game
    @State private var editingPlayingTime = false
    @State private var playingTimeEdits = PlayingTimeEdits()
    @State private var saveError: String?

    init(game: Game, onUpdate: @escaping (Game, Game) throws -> Void) {
        _game = State(initialValue: game)
        self.onUpdate = onUpdate
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    scoreboard
                    periodPicker
                    playingTimePanel
                    statGrid
                    controls
                }
                .padding()
            }
            .background(palette.background)
            .navigationTitle(game.opponent.isEmpty ? "Live Game" : "vs. \(game.opponent)")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $editingPlayingTime) {
                NavigationStack {
                    Form { PlayingTimeFields(game: game, edits: $playingTimeEdits) }
                        .navigationTitle("Edit Playing Time")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { editingPlayingTime = false }
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Save") {
                                    var updated = game
                                    playingTimeEdits.apply(to: &updated)
                                    if save(updated) { editingPlayingTime = false }
                                }
                                .disabled(!playingTimeEdits.isValid)
                            }
                        }
                        .alert("Couldn’t Save Game", isPresented: showingSaveError(inEditor: true)) {
                            Button("OK", role: .cancel) { saveError = nil }
                        } message: {
                            Text(saveError ?? "")
                        }
                }
            }
            .alert("Couldn’t Save Game", isPresented: showingSaveError(inEditor: false)) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Finalize", action: finalize)
                }
            }
        }
    }

    private func showingSaveError(inEditor: Bool) -> Binding<Bool> {
        Binding(get: { saveError != nil && editingPlayingTime == inEditor },
                set: { if !$0 { saveError = nil } })
    }

    private var playingTimePanel: some View {
        VStack(spacing: 12) {
            Text("Playing Time").font(.headline)
            TimelineView(.animation(minimumInterval: 1, paused: game.playingTime?.isRunning != true)) { context in
                VStack(spacing: 4) {
                    let now = max(context.date, .now)
                    Text(playingTimeLabel(game.totalPlayingSeconds(at: now) ?? 0))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                        .accessibilityLabel("Total playing time")
                        .accessibilityValue(playingTimeLabel(game.totalPlayingSeconds(at: now) ?? 0))
                    Text("\(periodTitle) · \(playingTimeLabel(game.playingSeconds(in: game.period, at: now)))")
                        .font(.subheadline.monospacedDigit())
                }
            }
            if game.playingTime?.isCheckedIn == true {
                let running = game.playingTime?.isRunning == true
                Text(running ? "Checked in" : "Checked in · Paused")
                    .font(.subheadline)
                ViewThatFits {
                    HStack {
                        checkOutButton
                        pauseButton(running: running)
                    }
                    VStack {
                        checkOutButton
                        pauseButton(running: running)
                    }
                }
            } else {
                Button {
                    var updated = game
                    updated.checkIn()
                    save(updated)
                } label: {
                    Text("Check In")
                        .font(.headline)
                        .frame(minWidth: 88, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
            }
            Button("Edit Playing Time") {
                playingTimeEdits = PlayingTimeEdits()
                editingPlayingTime = true
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    private var checkOutButton: some View {
        Button {
            var updated = game
            updated.checkOut()
            save(updated)
        } label: {
            Text("Check Out")
                .font(.headline)
                .frame(minWidth: 88, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
    }

    private func pauseButton(running: Bool) -> some View {
        Button {
            var updated = game
            if running { updated.pausePlayingTime() } else { updated.resumePlayingTime() }
            save(updated)
        } label: {
            Text(running ? "Pause" : "Resume")
                .font(.headline)
                .frame(minWidth: 88, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
    }

    private var scoreboard: some View {
        VStack(spacing: 14) {
            Text(periodTitle)
                .font(.caption.weight(.bold))
                .foregroundStyle(.tint)
            HStack(alignment: .top, spacing: 12) {
                ScoreColumn(title: "US", score: game.us) { updateScore(us: $0) }
                ScoreColumn(title: "THEM", score: game.them) { updateScore(them: $0) }
            }
        }
        .padding()
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(palette.secondary.opacity(0.35), lineWidth: 1)
        }
    }

    private var periodPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Period")
                .font(.headline)
            Picker("Period", selection: Binding(get: { game.period }, set: { updatePeriod($0) })) {
                ForEach(1...5, id: \.self) { period in
                    Text(title(for: period)).tag(period)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var statGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Record a Stat")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(Game.liveStats, id: \.self) { stat in
                    Button {
                        record(stat)
                    } label: {
                        VStack(spacing: 5) {
                            Text(statLabel(stat))
                                .font(.headline)
                            Text("\(count(for: stat))")
                                .font(.caption.monospacedDigit())
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(tint(for: stat))
                    .accessibilityLabel("Record \(statLabel(stat))")
                    .accessibilityValue("\(count(for: stat)) recorded")
                }
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            Button("Undo Last Stat", systemImage: "arrow.uturn.backward", action: undo)
                .buttonStyle(.bordered)
                .disabled(game.events.isEmpty)
            if let last = game.events.last {
                Text("Last: \(statLabel(last.stat)) · \(title(for: last.period))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var periodTitle: String { title(for: game.period) }

    private func record(_ stat: String) {
        var updated = game
        updated.events.append(Play(id: UUID().uuidString, stat: stat, period: updated.period, time: Date().timeIntervalSince1970))
        updated.us = Game.teamScore(updated.us, adjustingForShotPointChange: Play.points(for: stat))
        save(updated)
    }

    private func undo() {
        var updated = game
        guard let last = updated.events.popLast() else { return }
        updated.us = Game.teamScore(updated.us, adjustingForShotPointChange: -last.points)
        updated.corrections.append(GameCorrection(kind: "undo", summary: "Removed \(statLabel(last.stat)) from \(title(for: last.period))."))
        save(updated)
    }

    private func updatePeriod(_ period: Int) {
        var updated = game
        updated.selectPeriod(period)
        save(updated)
    }

    private func updateScore(us: Int? = nil, them: Int? = nil) {
        var updated = game
        if let us { updated.us = us }
        if let them { updated.them = them }
        if updated.us != game.us || updated.them != game.them {
            updated.corrections.append(GameCorrection(
                kind: "score",
                summary: "Score changed from \(game.us)–\(game.them) to \(updated.us)–\(updated.them)."
            ))
        }
        save(updated)
    }

    private func finalize() {
        var updated = game
        updated.finalize()
        if save(updated) { dismiss() }
    }

    @discardableResult
    private func save(_ updated: Game) -> Bool {
        guard updated != game else { return true }
        var updated = updated
        updated.rev += 1
        do {
            try onUpdate(updated, game)
            game = updated
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    private func count(for stat: String) -> Int {
        game.events.filter { $0.stat == stat }.count
    }

    private func title(for period: Int) -> String {
        playingTimePeriodLabel(period)
    }

    private func tint(for stat: String) -> Color {
        switch stat {
        case "two", "three", "free": .green
        case "missTwo", "missThree", "missFree": .orange
        case "tov", "foul": .red
        default: palette.primary
        }
    }
}

private func statLabel(_ stat: String) -> String {
    switch stat {
    case "two": "2 PT Made"
    case "three": "3 PT Made"
    case "free": "FT Made"
    case "missTwo": "2 PT Missed"
    case "missThree": "3 PT Missed"
    case "missFree": "FT Missed"
    case "reb": "Rebound"
    case "oreb": "Offensive Rebound"
    case "dreb": "Defensive Rebound"
    case "ast": "Assist"
    case "stl": "Steal"
    case "blk": "Block"
    case "tov": "Turnover"
    case "foul": "Foul"
    default: stat.uppercased()
    }
}

private func playingTimeLabel(_ seconds: TimeInterval) -> String {
    Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .minuteSecond))
}

private func playingTimePeriodLabel(_ period: Int) -> String {
    period == 5 ? "OT" : "Q\(period)"
}

private struct PlayingTimeEdits {
    var fields: [Int: String] = [:]

    var isValid: Bool {
        fields.values.allSatisfy { $0.isEmpty || seconds(from: $0) != nil }
    }

    func apply(to game: inout Game) {
        let now = Date.now
        for period in fields.keys.sorted() {
            if let input = fields[period], let seconds = seconds(from: input) {
                game.correctPlayingTime(in: period, seconds: seconds, at: now)
            }
        }
    }

    private func seconds(from input: String) -> Int? {
        let parts = input.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]),
              minutes >= 0, minutes <= 9999, (0...59).contains(seconds) else { return nil }
        return minutes * 60 + seconds
    }
}

private struct PlayingTimeFields: View {
    let game: Game
    @Binding var edits: PlayingTimeEdits

    private var periods: [Int] {
        Set(1...5).union([game.period]).union(game.playingTime?.secondsByPeriod.keys.map { $0 } ?? []).sorted()
    }

    var body: some View {
        Section {
            ForEach(periods, id: \.self) { period in
                LabeledContent(playingTimePeriodLabel(period)) {
                    TextField(playingTimeLabel(game.playingSeconds(in: period)), text: Binding(
                        get: { edits.fields[period, default: ""] },
                        set: { edits.fields[period] = $0 }
                    ))
                    .keyboardType(.numbersAndPunctuation)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("\(playingTimePeriodLabel(period)) playing time")
                }
            }
        } header: {
            Text("Playing Time")
        } footer: {
            Text("Enter the corrected time as minutes:seconds (for example, 4:30). Leave a field blank to keep its current value.")
        }
    }
}

private struct ScoreColumn: View {
    let title: String
    let score: Int
    let onChange: (Int) -> Void

    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Text(score, format: .number)
                .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
            scoreButtons([1, 2, 3])
            scoreButtons([-1, -2, -3])
        }
        .frame(maxWidth: .infinity)
    }

    private func scoreButtons(_ changes: [Int]) -> some View {
        HStack(spacing: 3) {
            ForEach(changes, id: \.self) { change in
                let (newScore, overflow) = score.addingReportingOverflow(change)
                Button {
                    onChange(newScore)
                } label: {
                    Text(change > 0 ? "+\(change)" : "−\(-change)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .disabled(overflow || newScore < 0)
                .accessibilityLabel("\(change > 0 ? "Add" : "Subtract") \(abs(change)) to \(title == "US" ? "our score" : "their score")")
            }
        }
    }
}

private struct CorrectionHistorySection: View {
    let corrections: [GameCorrection]

    var body: some View {
        ForEach(corrections.reversed()) { correction in
            CorrectionHistoryRow(
                summary: correction.summary,
                timestamp: Date(timeIntervalSince1970: correction.timestamp)
            )
        }
    }
}

private struct CorrectionHistoryRow: View {
    let summary: String
    let timestamp: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(summary)
            Text(timestamp, format: .dateTime.month().day().year().hour().minute())
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct GameEditor: View {
    let game: Game
    let teamSeasons: [TeamSeason]
    let onSave: (Game) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var opponent: String
    @State private var us: String
    @State private var them: String
    @State private var notes: String
    @State private var grade: String
    @State private var venue: String
    @State private var label: GameLabel?
    @State private var teamSeasonID: UUID?
    @State private var counts: [String: Int]
    @State private var events: [Play]
    @State private var scoreReferencePoints: Int
    @State private var saveError: String?
    @State private var playingTimeEdits = PlayingTimeEdits()

    init(game: Game, teamSeasons: [TeamSeason], onSave: @escaping (Game) throws -> Void) {
        self.game = game
        self.teamSeasons = teamSeasons
        self.onSave = onSave
        _date = State(initialValue: GameDay.formatter().date(from: game.date) ?? .now)
        _opponent = State(initialValue: game.opponent)
        _us = State(initialValue: String(game.us))
        _them = State(initialValue: String(game.them))
        _notes = State(initialValue: game.notes)
        _grade = State(initialValue: game.grade ?? "")
        _venue = State(initialValue: game.venue ?? "")
        _label = State(initialValue: game.label)
        _teamSeasonID = State(initialValue: game.teamSeasonID)
        _counts = State(initialValue: game.counts)
        _events = State(initialValue: game.events)
        _scoreReferencePoints = State(initialValue: game.events.reduce(0) { $0 + $1.points })
    }

    var body: some View {
        NavigationStack {
            Form {
                GameDetailsEditor(
                    date: $date,
                    opponent: $opponent,
                    us: ourScore,
                    them: $them,
                    notes: $notes,
                    grade: $grade,
                    venue: $venue,
                    label: $label,
                    teamSeasonID: $teamSeasonID,
                    teamSeasons: teamSeasons
                )
                if game.mode == "live" {
                    LiveEventsEditor(events: $events, gamePeriod: game.period)
                } else {
                    BoxScoreEditor(counts: $counts)
                }
                if game.status == "final" { PlayingTimeFields(game: game, edits: $playingTimeEdits) }
            }
            .navigationTitle("Edit Game")
            .alert("Couldn’t Save Game", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!hasValidScores || !playingTimeEdits.isValid)
                }
            }
        }
    }

    private var shotPoints: Int { events.reduce(0) { $0 + $1.points } }

    private var ourScore: Binding<String> {
        Binding {
            guard game.mode == "live", let score = Int(us), score >= 0 else { return us }
            let change = shotPoints - scoreReferencePoints
            return change == 0 ? us : String(Game.teamScore(score, adjustingForShotPointChange: change))
        } set: { value in
            us = value
            scoreReferencePoints = shotPoints
        }
    }

    private var hasValidScores: Bool {
        !opponent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (Int(ourScore.wrappedValue) ?? -1) >= 0 && (Int(them) ?? -1) >= 0
    }

    private func save() {
        guard let home = Int(ourScore.wrappedValue), let away = Int(them), home >= 0, away >= 0 else { return }
        var updated = game
        updated.rev += 1
        updated.date = GameDay.formatter().string(from: date)
        updated.opponent = opponent.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.us = home
        updated.them = away
        updated.notes = notes
        updated.grade = grade.nilIfBlank
        updated.venue = venue.nilIfBlank
        updated.label = label
        updated.teamSeasonID = teamSeasonID
        if updated.mode == "box" { updated.counts = counts }
        if updated.mode == "live" { updated.events = events }
        playingTimeEdits.apply(to: &updated)
        if let summary = correctionSummary(from: game, to: updated) {
            updated.corrections.append(GameCorrection(kind: "manualEdit", summary: summary))
        }
        do {
            try onSave(updated)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func correctionSummary(from original: Game, to updated: Game) -> String? {
        var changes: [String] = []
        if original.us != updated.us || original.them != updated.them {
            changes.append("score \(original.us)–\(original.them) to \(updated.us)–\(updated.them)")
        }
        if original.opponent != updated.opponent { changes.append("opponent") }
        if original.date != updated.date { changes.append("date") }
        if original.notes != updated.notes { changes.append("notes") }
        if original.grade != updated.grade { changes.append("grade") }
        if original.venue != updated.venue { changes.append("venue") }
        if original.label != updated.label { changes.append("game label") }
        if original.teamSeasonID != updated.teamSeasonID { changes.append("team season") }
        if original.mode == "box" && original.counts != updated.counts { changes.append("manual box score") }
        if original.events != updated.events { changes.append("live-game events") }
        guard !changes.isEmpty else { return nil }
        return "Updated \(changes.joined(separator: ", "))."
    }

}

private struct ProfileEditor: View {
    let id: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var team: String
    @State private var number: String
    @State private var position: String
    @State private var season: String
    @State private var school: String
    @State private var schoolWebsite: String
    @State private var themePrimary: String
    @State private var themeSecondary: String
    @State private var graduationYear: String
    @State private var height: String
    @State private var weight: String
    @State private var gpa: String
    @State private var email: String
    @State private var phone: String
    @State private var recruitingBio: String
    @State private var photoData: Data?
    @State private var teamSeasons: [TeamSeason]
    let onSave: (Profile) -> Void

    init(profile: Profile?, onSave: @escaping (Profile) -> Void) {
        let profile = profile ?? Profile(name: "")
        id = profile.id
        _name = State(initialValue: profile.name)
        _team = State(initialValue: profile.team)
        _number = State(initialValue: profile.number)
        _position = State(initialValue: profile.position)
        _season = State(initialValue: profile.season)
        _school = State(initialValue: profile.school)
        _schoolWebsite = State(initialValue: profile.schoolWebsite)
        _themePrimary = State(initialValue: profile.themePrimary)
        _themeSecondary = State(initialValue: profile.themeSecondary)
        _graduationYear = State(initialValue: profile.graduationYear)
        _height = State(initialValue: profile.height)
        _weight = State(initialValue: profile.weight)
        _gpa = State(initialValue: profile.gpa)
        _email = State(initialValue: profile.email)
        _phone = State(initialValue: profile.phone)
        _recruitingBio = State(initialValue: profile.recruitingBio)
        _photoData = State(initialValue: profile.photoData)
        _teamSeasons = State(initialValue: profile.teamSeasons)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                ProfilePhotoEditor(photoData: $photoData)
                AthleteDetailsEditor(
                    name: $name,
                    school: $school,
                    graduationYear: $graduationYear,
                    team: $team,
                    number: $number,
                    position: $position,
                    season: $season,
                    height: $height,
                    weight: $weight
                )
                TeamSeasonsSection(seasons: $teamSeasons)
                SchoolBrandingEditor(school: $school, website: $schoolWebsite, primary: $themePrimary, secondary: $themeSecondary)
                RecruitingDetailsEditor(
                    gpa: $gpa,
                    email: $email,
                    phone: $phone,
                    recruitingBio: $recruitingBio
                )
            }
            .navigationTitle("Player Profile")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        let profile = Profile(
            id: id,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            team: team.trimmingCharacters(in: .whitespacesAndNewlines),
            number: number.trimmingCharacters(in: .whitespacesAndNewlines),
            position: position.trimmingCharacters(in: .whitespacesAndNewlines),
            season: season.trimmingCharacters(in: .whitespacesAndNewlines),
            school: school.trimmingCharacters(in: .whitespacesAndNewlines),
            graduationYear: graduationYear.trimmingCharacters(in: .whitespacesAndNewlines),
            height: height.trimmingCharacters(in: .whitespacesAndNewlines),
            weight: weight.trimmingCharacters(in: .whitespacesAndNewlines),
            schoolWebsite: schoolWebsite.trimmingCharacters(in: .whitespacesAndNewlines),
            themePrimary: themePrimary,
            themeSecondary: themeSecondary,
            gpa: gpa.trimmingCharacters(in: .whitespacesAndNewlines),
            email: email.trimmingCharacters(in: .whitespacesAndNewlines),
            phone: phone.trimmingCharacters(in: .whitespacesAndNewlines),
            recruitingBio: recruitingBio.trimmingCharacters(in: .whitespacesAndNewlines),
            photoData: photoData,
            teamSeasons: teamSeasons
        )
        onSave(profile)
        dismiss()
    }
}

private struct ProfilePhotoEditor: View {
    @Binding var photoData: Data?
    @State private var selection: PhotosPickerItem?
    @State private var imageToCrop: UIImage?
    @State private var showingCropEditor = false
    @State private var photoLoadError: String?

    var body: some View {
        let pickerLabel = photoData == nil ? "Choose from Photos" : "Change Photo"
        Section("Profile Photo") {
            HStack(spacing: 16) {
                PlayerAvatar(name: "Player", photoData: photoData, size: 72)
                VStack(alignment: .leading, spacing: 8) {
                    PhotosPicker(selection: $selection, matching: .images) {
                        Label(pickerLabel, systemImage: "photo.on.rectangle")
                    }
                    if photoData != nil {
                        Button("Remove Photo", role: .destructive) {
                            photoData = nil
                            selection = nil
                        }
                    }
                }
            }
        }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            Task { @MainActor in
                defer { selection = nil }
                do {
                    guard let selectedPhoto = try await item.loadTransferable(type: SelectedProfilePhoto.self),
                          let image = UIImage(data: selectedPhoto.data) else {
                        throw BackupError.invalid("The selected image could not be opened.")
                    }
                    imageToCrop = image
                    showingCropEditor = true
                } catch {
                    photoLoadError = error.localizedDescription
                }
            }
        }
        .alert("Couldn’t Load Photo", isPresented: Binding(
            get: { photoLoadError != nil },
            set: { if !$0 { photoLoadError = nil } }
        )) {
            Button("OK", role: .cancel) { photoLoadError = nil }
        } message: {
            Text(photoLoadError ?? "Please try another image.")
        }
        .sheet(isPresented: $showingCropEditor, onDismiss: { imageToCrop = nil }) {
            if let imageToCrop {
                ProfilePhotoCropEditor(image: imageToCrop) { croppedPhoto in
                    photoData = croppedPhoto
                    self.imageToCrop = nil
                    showingCropEditor = false
                }
            }
        }
    }
}

private struct ProfilePhotoCropEditor: View {
    private let cropSize: CGFloat = 300
    let image: UIImage
    let onSave: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var magnifyBy: CGFloat = 1
    @GestureState private var dragTranslation: CGSize = .zero

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("Pinch to zoom and drag to position your athlete in the frame.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                cropPreview
                    .frame(width: cropSize, height: cropSize)
                    .background(.black, in: Circle())
                    .clipShape(Circle())
                    .overlay { Circle().stroke(.white.opacity(0.7), lineWidth: 2) }
                    .gesture(magnificationGesture)
                    .simultaneousGesture(dragGesture)
                    .accessibilityLabel("Profile photo crop area")
                    .accessibilityHint("Pinch to zoom and drag to position the photo")

                Text("Pinch to zoom · Drag to reposition")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)

                Button("Reset Crop", systemImage: "arrow.counterclockwise") {
                    withAnimation {
                        scale = 1
                        offset = .zero
                    }
                }
                .buttonStyle(.bordered)

                Spacer()
            }
            .padding(.top, 28)
            .navigationTitle("Adjust Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use Photo", action: save)
                }
            }
        }
    }

    private var cropPreview: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: cropSize, height: cropSize)
            .scaleEffect(currentScale)
            .offset(displayedOffset)
            .frame(width: cropSize, height: cropSize)
            .clipped()
    }

    private var currentScale: CGFloat {
        min(max(scale * magnifyBy, 1), 4)
    }

    private var displayedOffset: CGSize {
        clamped(adding(offset, dragTranslation), for: currentScale)
    }

    private var magnificationGesture: some Gesture {
        MagnifyGesture()
            .updating($magnifyBy) { value, state, _ in
                state = value.magnification
            }
            .onEnded { value in
                scale = min(max(scale * value.magnification, 1), 4)
                offset = clamped(offset, for: scale)
            }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .updating($dragTranslation) { value, state, _ in
                state = value.translation
            }
            .onEnded { value in
                offset = clamped(adding(offset, value.translation), for: scale)
            }
    }

    private func adding(_ lhs: CGSize, _ rhs: CGSize) -> CGSize {
        CGSize(width: lhs.width + rhs.width, height: lhs.height + rhs.height)
    }

    private func clamped(_ candidate: CGSize, for scale: CGFloat) -> CGSize {
        let maximumOffset = cropSize * (scale - 1) / 2
        return CGSize(
            width: min(max(candidate.width, -maximumOffset), maximumOffset),
            height: min(max(candidate.height, -maximumOffset), maximumOffset)
        )
    }

    @MainActor
    private func save() {
        guard let data = ProfilePhoto.renderCroppedJPEG(
            image: image,
            displayCropSize: cropSize,
            scale: scale,
            offset: offset
        ) else {
            return
        }
        onSave(data)
    }
}

@MainActor
private enum ProfilePhoto {
    static func renderCroppedJPEG(
        image: UIImage,
        displayCropSize: CGFloat,
        scale: CGFloat,
        offset: CGSize
    ) -> Data? {
        let outputSize: CGFloat = 768
        let outputScale = outputSize / displayCropSize
        let crop = Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: displayCropSize, height: displayCropSize)
            .scaleEffect(scale)
            .offset(offset)
            .frame(width: displayCropSize, height: displayCropSize)
            .clipped()
        let renderer = ImageRenderer(content: crop)
        renderer.scale = outputScale
        return renderer.uiImage?.jpegData(compressionQuality: 0.82)
    }
}

private struct AthleteDetailsEditor: View {
    @Binding var name: String
    @Binding var school: String
    @Binding var graduationYear: String
    @Binding var team: String
    @Binding var number: String
    @Binding var position: String
    @Binding var season: String
    @Binding var height: String
    @Binding var weight: String

    var body: some View {
        Section("Athlete") {
            TextField("Player name", text: $name)
            TextField("School", text: $school)
            TextField("Graduation year", text: $graduationYear).keyboardType(.numberPad)
            TextField("Team or league", text: $team)
            TextField("Jersey number", text: $number)
            TextField("Position", text: $position)
            TextField("Season", text: $season)
            TextField("Height", text: $height)
            TextField("Weight", text: $weight)
        }
    }
}

private struct SchoolBrandingEditor: View {
    @Binding var school: String
    @Binding var website: String
    @Binding var primary: String
    @Binding var secondary: String
    @State private var results: [SchoolSearchResult] = []
    @State private var isSearching = false

    var body: some View {
        Section("School & Theme") {
            TextField("Official school website", text: $website)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .autocorrectionDisabled()
            Button("Find School", systemImage: "magnifyingglass", action: search)
                .disabled(school.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
            if isSearching { ProgressView("Searching Apple Maps") }
            ForEach(results) { result in
                Button {
                    school = result.name
                    if !result.website.isEmpty { website = result.website }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.name).foregroundStyle(.primary)
                        Text(result.address).font(.caption).foregroundStyle(.secondary)
                        if !result.website.isEmpty {
                            Text(result.website).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Text("Choose a primary and secondary color for this athlete's And 1 Stats Tracker theme.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            SchoolColorPalette(title: "Primary", selection: $primary)
            SchoolColorPalette(title: "Secondary", selection: $secondary)
            if !primary.isEmpty || !secondary.isEmpty {
                Button("Clear Theme Colors", role: .destructive) {
                    primary = ""
                    secondary = ""
                }
            }
        }
    }

    private func search() {
        isSearching = true
        Task {
            defer { isSearching = false }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = "\(school) school"
            request.resultTypes = .pointOfInterest
            do {
                let response = try await MKLocalSearch(request: request).start()
                results = response.mapItems.prefix(5).map {
                    SchoolSearchResult(name: $0.name ?? school, address: $0.placemark.title ?? "", website: $0.url?.absoluteString ?? "")
                }
            } catch {
                results = []
            }
        }
    }

}

private struct SchoolSearchResult: Identifiable {
    let id = UUID()
    let name: String
    let address: String
    let website: String
}

private enum SchoolBrandingService {
    enum BrandingError: LocalizedError {
        case invalidWebsite
        case noColorsFound
        case colorsNotConfirmed
        case intelligenceUnavailable

        var errorDescription: String? {
            switch self {
            case .invalidWebsite:
                return "Enter a valid school website first."
            case .noColorsFound:
                return "No usable colors were found on that site. Pick custom colors below."
            case .colorsNotConfirmed:
                return "The site did not provide enough evidence to confirm its official colors. Pick custom colors below."
            case .intelligenceUnavailable:
                return "AI color confirmation is unavailable on this device. Pick custom colors below."
            }
        }
    }

    static func websiteURL(from website: String) -> URL? {
        let trimmed = website.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let address = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: address),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else { return nil }
        return url
    }

    struct ColorSuggestion {
        let colors: [String]
        let usedOnDeviceIntelligence: Bool
    }

    static func suggestions(from website: String, schoolName: String) async throws -> ColorSuggestion {
        guard let url = websiteURL(from: website) else { throw BrandingError.invalidWebsite }
        let session = URLSession(configuration: .ephemeral)
        let (pageData, response) = try await session.data(from: url)
        guard let page = String(data: pageData, encoding: .utf8) else {
            throw BrandingError.noColorsFound
        }

        var sources = [page]
        let responseURL = (response as? HTTPURLResponse)?.url ?? url
        for stylesheet in stylesheetURLs(in: page, relativeTo: responseURL).prefix(4) {
            if let (data, _) = try? await session.data(from: stylesheet),
               let content = String(data: data, encoding: .utf8) {
                sources.append(content)
            }
        }

        let logo = await logoEvidence(
            in: page,
            relativeTo: responseURL,
            schoolName: schoolName,
            session: session
        )
        // Generic CSS and district-wide logos are deliberately excluded. They
        // caused unrelated schools to inherit the same blue template palette.
        let candidates = uniqueColors(logo.colors).prefix(6).map { $0 }
        guard candidates.count >= 2 else { throw BrandingError.colorsNotConfirmed }

        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            var evidence = brandingEvidence(in: sources, candidates: candidates)
            if !logo.colors.isEmpty {
                evidence += "\nOfficial logo color candidates: \(logo.colors.formatted())."
            }
            guard !evidence.isEmpty || logo.image != nil else {
                throw BrandingError.colorsNotConfirmed
            }
            if let refined = try? await SchoolColorIntelligence.selectBrandColors(
                candidates: candidates,
                evidence: evidence,
                logoImage: logo.image
            ),
            refined.count >= 2 {
                return ColorSuggestion(colors: refined, usedOnDeviceIntelligence: true)
            }
            throw BrandingError.colorsNotConfirmed
        }
        #endif

        throw BrandingError.intelligenceUnavailable
    }

    private static func uniqueColors(_ colors: [String]) -> [String] {
        var seen = Set<String>()
        return colors.filter { seen.insert($0).inserted }
    }

    private struct LogoEvidence {
        let colors: [String]
        let image: CGImage?
    }

    private static func logoEvidence(
        in page: String,
        relativeTo baseURL: URL,
        schoolName: String,
        session: URLSession
    ) async -> LogoEvidence {
        var collectedColors: [String] = []
        var selectedImage: CGImage?

        for logoURL in logoImageURLs(
            in: page,
            relativeTo: baseURL,
            schoolName: schoolName
        ).prefix(3) {
            guard let (data, _) = try? await session.data(from: logoURL) else { continue }

            if let image = UIImage(data: data), let cgImage = image.cgImage {
                collectedColors += dominantColors(in: cgImage)
                selectedImage = selectedImage ?? cgImage
            } else if let vectorMarkup = String(data: data, encoding: .utf8) {
                // Many school sites publish vector logos. Their markup is stronger
                // branding evidence than a page's generic CSS template.
                collectedColors += rankedColors(in: vectorMarkup, limit: 6)
            }
        }

        return LogoEvidence(colors: uniqueColors(collectedColors), image: selectedImage)
    }

    private static func logoImageURLs(
        in page: String,
        relativeTo baseURL: URL,
        schoolName: String
    ) -> [URL] {
        guard let tagExpression = try? NSRegularExpression(
            pattern: #"<img\b[^>]*>"#,
            options: [.caseInsensitive]
        ),
        let sourceExpression = try? NSRegularExpression(
            pattern: #"\bsrc\s*=\s*[\"']([^\"']+)[\"']"#,
            options: [.caseInsensitive]
        ) else { return [] }

        let schoolTerms = schoolName.lowercased().split { !$0.isLetter && !$0.isNumber }
            .filter { $0.count >= 4 }
            .map(String.init)
        let brandTerms = ["logo", "mascot", "crest", "athletics", "rangers", "eagles", "wildcats"]
        let pageRange = NSRange(page.startIndex..., in: page)
        var references: [(url: URL, score: Int)] = []

        for match in tagExpression.matches(in: page, range: pageRange) {
            guard let tagRange = Range(match.range, in: page) else { continue }
            let tag = String(page[tagRange])
            guard let sourceMatch = sourceExpression.firstMatch(
                in: tag,
                range: NSRange(tag.startIndex..., in: tag)
            ),
            let sourceRange = Range(sourceMatch.range(at: 1), in: tag),
            let url = URL(string: String(tag[sourceRange]), relativeTo: baseURL)?.absoluteURL else {
                continue
            }

            let description = "\(tag) \(url.absoluteString)".lowercased()
            let schoolHits = schoolTerms.filter(description.contains).count
            let brandHits = brandTerms.contains(where: description.contains) ? 1 : 0
            // A generic district logo can contain “logo” but not identify the
            // selected school. Require an actual school-name match.
            guard schoolHits > 0 else { continue }
            references.append((url, score: schoolHits * 10 + brandHits))
        }

        return references.sorted {
            $0.score == $1.score ? $0.url.absoluteString < $1.url.absoluteString : $0.score > $1.score
        }.map(\.url)
    }

    private static func dominantColors(in image: CGImage) -> [String] {
        let width = 48
        let height = 48
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }

        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var counts: [String: Int] = [:]
        for pixel in stride(from: 0, to: pixels.count, by: bytesPerPixel) {
            let red = Double(pixels[pixel]) / 255
            let green = Double(pixels[pixel + 1]) / 255
            let blue = Double(pixels[pixel + 2]) / 255
            let alpha = pixels[pixel + 3]
            let maximum = max(red, green, blue)
            let minimum = min(red, green, blue)
            guard alpha > 220, maximum - minimum > 0.18, maximum > 0.16, maximum < 0.94 else { continue }

            let quantized = [red, green, blue].map { Int(($0 * 7).rounded()) * 36 }
            let color = String(format: "#%02X%02X%02X", quantized[0], quantized[1], quantized[2])
            counts[color, default: 0] += 1
        }

        return counts.sorted { lhs, rhs in
            lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
        }.prefix(4).map(\.key)
    }

    private static func stylesheetURLs(in page: String, relativeTo baseURL: URL) -> [URL] {
        guard let expression = try? NSRegularExpression(
            pattern: #"<link[^>]+href\s*=\s*[\"']([^\"']+\.css(?:\?[^\"']*)?)[\"'][^>]*>"#,
            options: [.caseInsensitive]
        ) else { return [] }

        let range = NSRange(page.startIndex..., in: page)
        return expression.matches(in: page, range: range).compactMap { match in
            guard let hrefRange = Range(match.range(at: 1), in: page) else { return nil }
            return URL(string: String(page[hrefRange]), relativeTo: baseURL)?.absoluteURL
        }
    }

    private static func brandingEvidence(in sources: [String], candidates: [String]) -> String {
        let indicators = ["brand", "school", "athletic", "mascot", "logo", "primary", "secondary", "team"]
        var excerpts: [String] = []

        for source in sources {
            let lowercased = source.lowercased()
            for color in candidates {
                var searchRange = lowercased.startIndex..<lowercased.endIndex
                while let range = lowercased.range(of: color.lowercased(), options: [], range: searchRange) {
                    let start = lowercased.index(range.lowerBound, offsetBy: -120, limitedBy: lowercased.startIndex) ?? lowercased.startIndex
                    let end = lowercased.index(range.upperBound, offsetBy: 120, limitedBy: lowercased.endIndex) ?? lowercased.endIndex
                    let excerpt = String(lowercased[start..<end])
                    if indicators.contains(where: excerpt.contains) {
                        excerpts.append("\(color): \(excerpt)")
                    }
                    searchRange = range.upperBound..<lowercased.endIndex
                    if excerpts.count >= 16 { return excerpts.joined(separator: "\n") }
                }
            }
        }
        return excerpts.joined(separator: "\n")
    }

    private static func rankedColors(in source: String, limit: Int) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: "#[0-9A-Fa-f]{6}") else { return [] }
        let matches = expression.matches(in: source, range: NSRange(source.startIndex..., in: source))
        let values = matches.compactMap { match -> String? in
            guard let range = Range(match.range, in: source) else { return nil }
            return String(source[range]).uppercased()
        }
        let ignored: Set<String> = ["#FFFFFF", "#000000", "#F5F5F5", "#CCCCCC", "#EEEEEE", "#F8F8F8"]
        var counts: [String: Int] = [:]
        for value in values where !ignored.contains(value) {
            counts[value, default: 0] += 1
        }
        return counts.sorted { lhs, rhs in
            lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
        }.prefix(limit).map(\.key)
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
private enum SchoolColorIntelligence {
    static func selectBrandColors(
        candidates: [String],
        evidence: String,
        logoImage: CGImage?
    ) async throws -> [String] {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else { return [] }

        let session = LanguageModelSession(
            model: model,
            instructions: """
            You select official school brand colors only when website evidence is explicit.
            If a school-logo image is attached, treat its visible colors as the strongest evidence; select colors that form the logo's identity.
            Generic website CSS, including backgrounds, buttons, borders, and vendor templates, is not school-brand evidence.
            Return NONE unless you can confirm two distinct colors from the candidate list.
            Never invent a color outside the candidate list.
            """
        )

        let prompt = """
        Candidate colors: \(candidates.formatted()).
        Evidence excerpts: \(evidence)
        """

        let responseContent: String
        if #available(iOS 27.0, *), let logoImage {
            responseContent = try await session.respond {
                """
                Candidate colors: \(candidates.formatted()).
                Evidence excerpts: \(evidence)
                """
                Attachment(logoImage).label("school-logo")
            }.content
        } else {
            responseContent = try await session.respond(to: prompt).content
        }

        return hexColors(in: responseContent).filter { candidates.contains($0) }
    }

    private static func hexColors(in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: "#[0-9A-Fa-f]{6}") else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var seen = Set<String>()
        return expression.matches(in: text, range: range).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            let color = String(text[range]).uppercased()
            return seen.insert(color).inserted ? color : nil
        }.prefix(2).map { $0 }
    }
}
#endif

private struct SchoolColorPalette: View {
    let title: String
    @Binding var selection: String
    @State private var showingPicker = false

    var body: some View {
        HStack(spacing: 12) {
            Button("Choose \(title.lowercased()) color", systemImage: "paintpalette") {
                showingPicker = true
            }
            Spacer()
            Circle()
                .fill(pickerColor)
                .frame(width: 30, height: 30)
                .overlay { Circle().stroke(.white.opacity(0.55), lineWidth: 1) }
                .accessibilityLabel("\(title) color \(displayedColor)")
        }
        .sheet(isPresented: $showingPicker) {
            NavigationStack {
                Form {
                    ColorPicker("\(title) color", selection: colorBinding, supportsOpacity: false)
                }
                .navigationTitle("\(title) Color")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingPicker = false }
                    }
                }
            }
            .presentationDetents([.height(220)])
        }
    }

    private var displayedColor: String {
        selection.isEmpty ? "Not set" : selection
    }

    private var pickerColor: Color {
        Color(hex: selection.isEmpty ? "#808080" : selection)
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { pickerColor },
            set: { color in
                selection = UIColor(color).hexString ?? selection
            }
        )
    }
}

private extension UIColor {
    var hexString: String? {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return String(
            format: "#%02X%02X%02X",
            Int((red * 255).rounded()),
            Int((green * 255).rounded()),
            Int((blue * 255).rounded())
        )
    }
}

private struct HighlightClipRow: View {
    let clip: Clip
    let onPlay: () -> Void
    let onEdit: () -> Void
    var gameContext: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Play \(clip.title)")

            VStack(alignment: .leading, spacing: 3) {
                Text(clip.title)
                    .foregroundStyle(.primary)
                if let gameContext {
                    Text(gameContext)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(clip.category)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if clip.isFeatured {
                Image(systemName: "star.fill")
                    .foregroundStyle(.yellow)
                    .accessibilityLabel("Featured recruiting highlight")
            }

            Button("Edit", action: onEdit)
                .buttonStyle(.borderless)
        }
    }
}

private struct ClipEditor: View {
    let clip: Clip
    let onSave: (Clip) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var category: String
    @State private var isFeatured: Bool

    private let categories = [
        "Uncategorized", "Shooting", "Finishing", "Defense",
        "Rebounding", "Passing", "Ball Handling", "Athleticism"
    ]

    init(clip: Clip, onSave: @escaping (Clip) -> Void) {
        self.clip = clip
        self.onSave = onSave
        _title = State(initialValue: clip.title)
        _category = State(initialValue: clip.category)
        _isFeatured = State(initialValue: clip.isFeatured)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Clip") {
                    TextField("Title", text: $title)
                    Picker("Play category", selection: $category) {
                        ForEach(categories, id: \.self) { Text($0) }
                    }
                }

                Section("Recruiting") {
                    Toggle("Featured recruiting highlight", isOn: $isFeatured)
                    Text("Featured clips can be used in a future recruiting reel.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Edit Highlight")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var updated = clip
                        updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        updated.category = category
                        updated.isFeatured = isFeatured
                        onSave(updated)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct RecruitingDetailsEditor: View {
    @Binding var gpa: String
    @Binding var email: String
    @Binding var phone: String
    @Binding var recruitingBio: String

    var body: some View {
        Section("Recruiting") {
            TextField("GPA", text: $gpa).keyboardType(.decimalPad)
            TextField("Contact email", text: $email).textInputAutocapitalization(.never).keyboardType(.emailAddress)
            TextField("Contact phone", text: $phone).keyboardType(.phonePad)
            TextField("Recruiting bio", text: $recruitingBio, axis: .vertical).lineLimit(4...8)
        }
    }
}

private enum GameResult: String {
    case win, loss, tie

    init?(_ game: Game) {
        guard game.status == "final" else { return nil }
        if game.us == game.them {
            self = .tie
        } else {
            self = game.us > game.them ? .win : .loss
        }
    }

    var color: Color {
        switch self {
        case .win: .green
        case .loss: .red
        case .tie: .secondary
        }
    }
}

private struct DeleteGameButton: View {
    let game: Game
    let hasClips: Bool
    let onDelete: () throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false
    @State private var deletionError: String?

    var body: some View {
        Button("Delete Game", systemImage: "trash", role: .destructive) {
            confirming = true
        }
        .alert("Delete this game?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Game", role: .destructive) {
                do {
                    try onDelete()
                    dismiss()
                } catch {
                    deletionError = error.localizedDescription
                }
            }
        } message: {
            if hasClips {
                Text("The game against \(game.opponent), its stats, and its attached video entries will be removed from And 1 Stats Tracker.")
            } else {
                Text("The game against \(game.opponent) and its stats will be removed from And 1 Stats Tracker.")
            }
        }
        .alert("Couldn’t Delete Game", isPresented: Binding(
            get: { deletionError != nil },
            set: { if !$0 { deletionError = nil } }
        )) {
            Button("OK", role: .cancel) { deletionError = nil }
        } message: {
            Text(deletionError ?? "")
        }
    }
}

private struct GameScoreSummary: View {
    let game: Game
    let stats: AnalyticsGameValues

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(GameResult(game).map { $0.rawValue.capitalized } ?? "Live")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text([game.date, game.venue?.nilIfBlank, game.label?.rawValue].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
            }

            HStack(spacing: 12) {
                score("Our Team", points: game.us)
                Text("–").accessibilityHidden(true)
                    .foregroundStyle(.white.opacity(0.65))
                score("Opponent", points: game.them)
            }
            .padding(.vertical, 4)

            Divider().overlay(.white.opacity(0.16))

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                HomeStatMetric(title: "Player Points", value: String(stats.points), symbol: "basketball")
                HomeStatMetric(title: "Rebounds", value: String(stats.rebounds), symbol: "arrow.up.circle")
                HomeStatMetric(title: "Assists", value: String(stats.assists), symbol: "arrow.triangle.branch")
                if let seconds = game.totalPlayingSeconds() {
                    HomeStatMetric(title: "Playing Time", value: playingTimeLabel(seconds), symbol: "timer")
                }
            }
        }
        .padding(18)
        .foregroundStyle(.white)
        .background(CourtCardBackground(cornerRadius: 22))
    }

    private func score(_ label: String, points: Int) -> some View {
        VStack(spacing: 4) {
            Text(points.formatted())
                .font(.largeTitle.weight(.heavy).monospacedDigit())
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(points.formatted())
    }
}

private struct GameStatLine: View {
    let label: String
    let count: Int

    var body: some View {
        LabeledContent {
            Text(count.formatted())
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
        } label: {
            Text(label)
        }
    }
}

private struct GameRow: View {
    let game: Game
    @Environment(\.courtsidePalette) private var palette

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 2) {
                Text(game.date.prefix(4))
                    .font(.caption2.weight(.bold))
                Text(String(game.date.suffix(5)))
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(palette.primary)
            .frame(width: 50, height: 50)
            .background(palette.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 5) {
                Text(game.opponent.isEmpty ? "Unnamed opponent" : game.opponent)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                HStack(spacing: 6) {
                    Text(game.status == "final" ? "Final" : "Live")
                    Text("•")
                    Text(game.mode == "live" ? "Live stats" : "Box score")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                let details = [game.venue?.nilIfBlank, game.label?.rawValue].compactMap { $0 }
                if !details.isEmpty {
                    Text(details.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                Text("\(game.us)–\(game.them)")
                    .font(.headline.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary)
                if let result = GameResult(game) {
                    Text(result.rawValue.capitalized)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(result.color)
                }
            }
        }
        .padding(14)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(palette.secondary.opacity(0.45), lineWidth: 1)
        }
    }
}

private enum LibraryDestination: Hashable {
    case games, videos, stats, settings, help, about
}

private struct LibraryOverview: View {
    @Environment(\.courtsidePalette) private var palette
    let profile: Profile?
    let summary: AnalyticsSummary
    let games: [Game]
    let excludeTournamentGames: Bool
    @Binding var selectedTeamSeasonID: UUID?
    let onShowPlayer: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button(action: onShowPlayer) {
                HStack(alignment: .center, spacing: 14) {
                    PlayerAvatar(name: playerName, photoData: profile?.photoData, size: 54)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("PLAYER DASHBOARD")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(palette.primary)
                        Text(playerName)
                            .font(.title3.weight(.bold))
                        Text(identity)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the full player card")

            if let seasons = profile?.teamSeasons, !seasons.isEmpty {
                Picker("Record Season", selection: $selectedTeamSeasonID) {
                    Text("All Teams (\(String(recordYear)))").tag(nil as UUID?)
                    ForEach(seasons) { season in
                        Text(season.title).tag(Optional(season.id))
                    }
                }
                .pickerStyle(.menu)
                .tint(.white)
            }

            HStack {
                Label {
                    Text(selectedTeamSeasonID == nil ? "Team Record (\(String(recordYear)))" : "Team Record")
                } icon: {
                    Image(systemName: "sportscourt")
                }
                .font(.subheadline.weight(.semibold))
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(teamRecord)
                        .font(.subheadline.weight(.bold).monospacedDigit())
                    Text(excludeTournamentGames ? "Regular season (district)" : "Overall (district)")
                        .font(.caption2)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(recordAccessibilityLabel)
            }
            .foregroundStyle(.white)

            HomePerformanceGrid(summary: summary)
        }
        .padding(18)
        .background(CourtCardBackground(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .stroke(palette.primary.opacity(0.45), lineWidth: 1)
        }
    }

    private var recordYear: Int {
        Calendar(identifier: .gregorian).component(.year, from: Date())
    }

    private var overallRecord: TeamRecord {
        TeamRecord(games: games, year: selectedTeamSeasonID == nil ? recordYear : nil,
                   teamSeasonID: selectedTeamSeasonID, excludingTournaments: excludeTournamentGames)
    }

    private var districtRecord: TeamRecord {
        TeamRecord(games: games, year: selectedTeamSeasonID == nil ? recordYear : nil,
                   teamSeasonID: selectedTeamSeasonID, districtOnly: true)
    }

    private var teamRecord: String {
        "\(overallRecord.displayValue) (\(districtRecord.displayValue))"
    }

    private var recordAccessibilityLabel: String {
        let scope = excludeTournamentGames ? "Regular season" : "Overall"
        return "\(scope), \(overallRecord.displayValue). District, \(districtRecord.displayValue)."
    }

    private var playerName: String { profile?.name.isEmpty == false ? profile?.name ?? "Your player" : "Your player" }

    private var identity: String {
        let profile = profile
        return [profile?.team ?? "Build the career record", profile?.number.isEmpty == false ? "#\(profile?.number ?? "")" : ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

private struct HomePerformanceGrid: View {
    let summary: AnalyticsSummary

    var body: some View {
        HStack(spacing: 8) {
            HomeStatMetric(title: "FG%", value: percentage(summary.fieldGoalsMade, summary.fieldGoalAttempts), symbol: "scope")
            HomeStatMetric(title: "RPG", value: average(summary.reboundsPerGame), symbol: "hands.and.sparkles")
            HomeStatMetric(title: "APG", value: average(summary.assistsPerGame), symbol: "arrow.triangle.branch")
            HomeStatMetric(title: "3PT", value: percentage(summary.threePointersMade, summary.threePointerAttempts), symbol: "target")
        }
    }

    private func percentage(_ made: Int, _ attempts: Int) -> String {
        guard attempts > 0 else { return "—" }
        return (Double(made) / Double(attempts)).formatted(.percent.precision(.fractionLength(0)))
    }

    private func average(_ value: Double) -> String {
        guard summary.games > 0 else { return "—" }
        return value.formatted(.number.precision(.fractionLength(1)))
    }
}

private struct HomeStatMetric: View {
    @Environment(\.courtsidePalette) private var palette
    let title: LocalizedStringKey
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(palette.primary)
            Text(value)
                .font(.headline.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.62))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 13))
    }
}

private struct CourtBackdrop: View {
    @Environment(\.courtsidePalette) private var palette

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                palette.background
                RadialGradient(
                    colors: [palette.primary.opacity(0.24), .clear],
                    center: .topTrailing,
                    startRadius: 10,
                    endRadius: proxy.size.width * 0.85
                )
                Path { path in
                    let width = proxy.size.width
                    let height = proxy.size.height
                    path.addEllipse(in: CGRect(x: -width * 0.18, y: height * 0.16, width: width * 1.36, height: width * 1.36))
                    path.move(to: CGPoint(x: 0, y: height * 0.64))
                    path.addLine(to: CGPoint(x: width, y: height * 0.64))
                    path.addRect(CGRect(x: width * 0.18, y: height * 0.43, width: width * 0.64, height: height * 0.42))
                }
                .stroke(palette.secondary.opacity(0.13), lineWidth: 1.5)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct CourtCardBackground: View {
    @Environment(\.courtsidePalette) private var palette
    let cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(palette.surface)
            .overlay(alignment: .bottomTrailing) {
                Circle()
                    .stroke(palette.secondary.opacity(0.22), lineWidth: 1)
                    .frame(width: 170, height: 170)
                    .offset(x: 58, y: 76)
            }
            .overlay(alignment: .topTrailing) {
                Rectangle()
                    .fill(palette.primary.opacity(0.15))
                    .frame(width: 115, height: 2)
                    .rotationEffect(.degrees(-38))
                    .offset(x: 18, y: 30)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}

private struct PlayerProfileCard: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.courtsidePalette) private var palette
    let profile: Profile?
    let summary: AnalyticsSummary
    let onEdit: () -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                CourtBackdrop()
                ScrollView {
                    VStack(spacing: 20) {
                        VStack(spacing: 12) {
                            PlayerAvatar(
                                name: profile?.name ?? "Your player",
                                photoData: profile?.photoData,
                                size: 92
                            )
                            .padding(.bottom, 8)
                            Text(profile?.name.isEmpty == false ? profile?.name ?? "Your player" : "Your player")
                                .font(.title.weight(.bold))
                            Text(identity)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.68))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(28)
                        .background(CourtCardBackground(cornerRadius: 28))

                        VStack(alignment: .leading, spacing: 14) {
                            Text("Career Snapshot")
                                .font(.headline)
                            HomePerformanceGrid(summary: summary)
                            HStack(spacing: 12) {
                                PlayerDetail(label: "Graduates", value: profile?.graduationYear.nilIfBlank ?? "Not set")
                                PlayerDetail(label: "Position", value: profile?.position.nilIfBlank ?? "Not set")
                                PlayerDetail(label: "Height", value: profile?.height.nilIfBlank ?? "Not set")
                            }
                        }
                        .padding(18)
                        .background(CourtCardBackground(cornerRadius: 22))

                        if let bio = profile?.recruitingBio.nilIfBlank {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("About")
                                    .font(.headline)
                                Text(bio)
                                    .foregroundStyle(.white.opacity(0.76))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(18)
                            .background(CourtCardBackground(cornerRadius: 22))
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Player Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Edit") { onEdit() }
                }
            }
        }
        .tint(palette.primary)
        .preferredColorScheme(.dark)
    }

    private var identity: String {
        [profile?.school, profile?.team, profile?.number.nilIfBlank.map { "#\($0)" }, profile?.position]
            .compactMap { $0?.nilIfBlank }
            .joined(separator: " · ")
    }
}

private struct PlayerDetail: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.58))
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PlayerAvatar: View {
    let name: String
    let photoData: Data?
    let size: CGFloat
    @Environment(\.courtsidePalette) private var palette

    var body: some View {
        Group {
            if let photoData, let image = UIImage(data: photoData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(name.prefix(1).uppercased())
                    .font(.system(size: size * 0.42, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.glow)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay { Circle().stroke(.white.opacity(0.55), lineWidth: 2) }
        .accessibilityLabel("Player profile photo")
    }
}

private struct LibraryMetric: View {
    @Environment(\.courtsidePalette) private var palette
    let value: Int?
    let label: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .foregroundStyle(palette.primary)
                    .accessibilityHidden(true)
                if let value {
                    Text(value, format: .number)
                        .monospacedDigit()
                }
            }
            .font(.subheadline.weight(.semibold))
            Text(label)
                .font(.subheadline.weight(.medium))
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(10)
        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct PlayerSummary: View {
    let name: String
    let team: String
    let number: String
    let position: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.fill")
                .foregroundStyle(.tint)
                .frame(width: 38, height: 38)
                .background(.tint.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text([team, number.isEmpty ? "" : "#\(number)", position]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct CourtsideHelpView: View {
    enum Page {
        case help, about
    }

    let page: Page

    var body: some View {
        List {
            switch page {
            case .help:
                topic("Set up your player", "Open Player Profile from the dashboard menu or Settings. Add the player’s name, team, number, position, photo, and school colors.")
                topic("Add a team season", "In Player Profile, go to Team Seasons and tap Add Team Season. Enter a team name and year, choose UIL or AAU, and set the player’s grade if applicable. Tap Add, then Save on the profile. You can add more than one team for the same year and grade.")
                topic("Compare team records", "Use Record Season on the dashboard to choose a team or view All Teams for the current year. The record in parentheses is the district record. To exclude tournament games from the first record, go to Settings, then Team Record, and turn on Exclude tournament games. The player stat tiles show career totals.")
                topic("Set up and label a game", "Use Add Game (+) to start a live game or add a final score. Choose a Team Season and optionally label the game District or Tournament. To assign an older game to a team or change its label or date, open the game and tap Edit.")
                topic("Track a live game", "Select the quarter, then use Check In and Check Out to track playing time. Use Pause and Resume when needed. Tap a stat to log it or use the score buttons to adjust either team’s score. Tap Finalize when the game ends.")
                topic("Fix or add a stat after the game", "Open the game and tap Edit. Under Game Events, tap an event to correct its stat or period, or tap Add Missed Event to record a play. Made-shot changes adjust your team’s score. Tap Save on the game to apply your edits. For a final-score game, change the box-score totals directly in Edit.")
                topic("Explore stats", "Open Stats under Player. Career includes all finalized games. Use Grade or Games to select one or more entries, then choose the stats to compare. Drag across a chart or use Inspect Game to read individual values. Set a game’s grade in its Edit screen.")
                topic("Add and watch videos", "Open a game and add a video from Photos or Files. Browse or play clips from the game or the Videos shortcut under Player.")
                topic("Back up and restore", "Use Settings to export a .courtside backup to Files. Import Backup adds records, skips identical copies, and reports conflicts. Replace Library from Backup restores the selected library after confirmation and saving a backup of the current one.")
                topic("Use iCloud", "Check iCloud Sync Status in Settings. With iCloud available in a Cloud build, game, player, and clip details sync automatically. Copy Videos to iCloud Drive retries copying local clips to the And 1 Stats Tracker folder in Files.")
            case .about:
                Section("And 1 Stats Tracker") {
                    Text("Track basketball games, review player performance, and keep game videos together.")
                    LabeledContent("Version", value: bundleValue("CFBundleShortVersionString"))
                    LabeledContent("Build", value: bundleValue("CFBundleVersion"))
                }
                topic("On this device", "And 1 Stats Tracker stores its library locally, so you can record games and use downloaded videos offline. Export a portable backup from Settings.")
                topic("Optional iCloud", "Cloud builds use the private iCloud database of your signed-in Apple Account for player, game, and clip details. Video files use the And 1 Stats Tracker folder in iCloud Drive and download on demand on another device.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(CourtBackdrop())
        .navigationTitle(page == .help ? "How to Use" : "About And 1 Stats Tracker")
    }

    private func topic(_ title: String, _ detail: String) -> some View {
        Section(title) {
            Text(detail)
        }
    }

    private func bundleValue(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "Unavailable"
    }
}

private enum AnalyticsScope: String, CaseIterable {
    case career = "Career"
    case grade = "Grade"
    case games = "Games"
}

private enum AnalyticsMetric: String, CaseIterable, Identifiable {
    case points = "Points"
    case rebounds = "Rebounds"
    case assists = "Assists"
    case steals = "Steals"
    case blocks = "Blocks"
    case turnovers = "Turnovers"
    case fouls = "Fouls"
    case fieldGoals = "Field goal %"
    case threePointers = "Three-point %"
    case freeThrows = "Free throw %"

    var id: String { rawValue }

    var isPercentage: Bool {
        switch self {
        case .fieldGoals, .threePointers, .freeThrows: true
        default: false
        }
    }

    var color: Color {
        switch self {
        case .points, .fieldGoals: .blue
        case .rebounds, .threePointers: .orange
        case .assists, .freeThrows: .mint
        case .steals: .pink
        case .blocks: .purple
        case .turnovers: .yellow
        case .fouls: .cyan
        }
    }

    func value(in stats: AnalyticsGameValues) -> Double? {
        switch self {
        case .points: Double(stats.points)
        case .rebounds: Double(stats.rebounds)
        case .assists: Double(stats.assists)
        case .steals: Double(stats.steals)
        case .blocks: Double(stats.blocks)
        case .turnovers: Double(stats.turnovers)
        case .fouls: Double(stats.counts["foul", default: 0])
        case .fieldGoals: rate(stats.fieldGoalsMade, stats.fieldGoalAttempts)
        case .threePointers: rate(stats.threePointersMade, stats.threePointerAttempts)
        case .freeThrows: rate(stats.freeThrowsMade, stats.freeThrowAttempts)
        }
    }

    func formatted(_ value: Double?) -> String {
        guard let value else { return "No attempts" }
        return isPercentage ? value.formatted(.percent.precision(.fractionLength(1))) : value.formatted()
    }

    private func rate(_ made: Int, _ attempts: Int) -> Double? {
        guard attempts > 0 else { return nil }
        return Double(made) / Double(attempts)
    }
}

private struct AnalyticsView: View {
    let games: [Game]
    @State private var scope: AnalyticsScope = .career
    @State private var grades: Set<String> = []
    @State private var gameIDs: Set<UUID> = []
    @State private var metrics: Set<AnalyticsMetric> = [.points, .rebounds, .assists]
    @State private var inspectedIndex: Int?

    private var finalGames: [Game] {
        games.filter { $0.status == "final" }.sorted {
            ($0.date, $0.opponent, $0.id.uuidString) < ($1.date, $1.opponent, $1.id.uuidString)
        }
    }

    private func gradeLabel(_ game: Game) -> String {
        game.grade?.nilIfBlank?.capitalized ?? "No grade recorded"
    }

    var body: some View {
        let completed = finalGames
        let filtered = completed.filter { game in
            switch scope {
            case .career: true
            case .grade: grades.contains(gradeLabel(game))
            case .games: gameIDs.contains(game.id)
            }
        }
        let selected = AnalyticsMetric.allCases.filter(metrics.contains)
        let summary = AnalyticsSummary(games: filtered)
        List {
            if completed.isEmpty {
                ContentUnavailableView("No completed games", systemImage: "chart.bar.xaxis",
                                       description: Text("Finalized games will appear here."))
                    .listRowBackground(Color.clear)
            } else {
                Section("Filters") {
                    Picker("Scope", selection: $scope) {
                        ForEach(AnalyticsScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    if scope == .grade {
                        let options = Set(completed.map(gradeLabel)).sorted()
                        NavigationLink {
                            selectionList("Select Grades", options: options, selection: $grades, label: { $0 })
                        } label: {
                            LabeledContent("Grades", value: options.filter(grades.contains).count.formatted())
                        }
                    }
                    if scope == .games {
                        let titles = Dictionary(uniqueKeysWithValues: completed.map { ($0.id, gameLabel($0)) })
                        NavigationLink {
                            selectionList("Select Games", options: completed.reversed().map(\.id), selection: $gameIDs) {
                                titles[$0, default: ""]
                            }
                        } label: {
                            LabeledContent("Games", value: filtered.count.formatted())
                        }
                    }
                    NavigationLink {
                        selectionList("Select Statistics", options: AnalyticsMetric.allCases, selection: $metrics, label: \.rawValue)
                    } label: {
                        LabeledContent("Statistics", value: selected.count.formatted())
                    }
                }
                if filtered.isEmpty {
                    ContentUnavailableView("No games selected", systemImage: "line.3.horizontal.decrease",
                                           description: Text("Choose grades or games to see their stats."))
                        .listRowBackground(Color.clear)
                } else {
                    if selected.isEmpty {
                        Section("Charts") { Text("Select at least one statistic to see a chart.") }
                    } else {
                        charts(filtered, metrics: selected)
                    }
                    summarySections(summary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(CourtBackdrop())
        .navigationTitle("Stats & Analytics")
        .onChange(of: filtered.map(\.id)) { inspectedIndex = nil }
    }

    private func gameLabel(_ game: Game) -> String {
        "\(game.opponent) · \(game.date)"
    }

    private func selectionList<Option: Hashable>(_ title: String, options: [Option],
                                                  selection: Binding<Set<Option>>,
                                                  label: @escaping (Option) -> String) -> some View {
        List(options, id: \.self) { option in
            Toggle(label(option), isOn: Binding(
                get: { selection.wrappedValue.contains(option) },
                set: { included in
                    if included {
                        selection.wrappedValue.insert(option)
                    } else {
                        selection.wrappedValue.remove(option)
                    }
                }
            ))
        }
        .scrollContentBackground(.hidden)
        .background(CourtBackdrop())
        .navigationTitle(title)
    }

    @ViewBuilder
    private func charts(_ games: [Game], metrics: [AnalyticsMetric]) -> some View {
        let values = games.map(AnalyticsGameValues.init)
        let counts = metrics.filter { !$0.isPercentage }
        let percentages = metrics.filter(\.isPercentage)
        if !counts.isEmpty {
            Section("Counts by Game") {
                chart(values, metrics: counts, percentages: false)
                ForEach(counts) { metric in
                    let total = values.compactMap { metric.value(in: $0) }.reduce(0, +)
                    LabeledContent("\(metric.rawValue) per game",
                                   value: (total / Double(values.count)).formatted(.number.precision(.fractionLength(1))))
                }
            }
        }
        if !percentages.isEmpty {
            Section("Shooting by Game") {
                if values.contains(where: { value in percentages.contains { $0.value(in: value) != nil } }) {
                    chart(values, metrics: percentages, percentages: true)
                } else {
                    Text("No attempts recorded for these statistics.")
                }
            }
        }
        Section("Game Values") {
            Picker("Inspect Game", selection: $inspectedIndex) {
                Text("Choose a game").tag(nil as Int?)
                ForEach(games.indices, id: \.self) { index in
                    Text(gameLabel(games[index])).tag(Optional(index + 1))
                }
            }
            if let index = inspectedIndex, values.indices.contains(index - 1) {
                ForEach(metrics) { metric in
                    LabeledContent(metric.rawValue, value: metric.formatted(metric.value(in: values[index - 1])))
                }
                if let time = games[index - 1].totalPlayingSeconds() {
                    LabeledContent("Playing Time", value: playingTimeLabel(time))
                }
            }
        }
    }

    private func chart(_ values: [AnalyticsGameValues], metrics: [AnalyticsMetric], percentages: Bool) -> some View {
        let count = values.count
        let xDomain = count == 1 ? 0.5...1.5 : 1.0...Double(count)
        let ticks = Array(stride(from: 1, through: count, by: max(1, (count + 4) / 5)))
        let names = metrics.map(\.rawValue)
        let colors = metrics.map(\.color)
        let maximum = percentages ? 1 : metrics.flatMap { metric in
            values.compactMap { metric.value(in: $0) }
        }.max() ?? 1
        return trendMarks(values, metrics: metrics)
            .chartForegroundStyleScale(domain: names, range: colors)
            .chartXScale(domain: xDomain)
            .chartYScale(domain: 0...max(1, maximum))
        .chartXAxis {
            AxisMarks(values: ticks.map(Double.init)) { axis in
                AxisGridLine()
                if let value = axis.as(Double.self) {
                    AxisValueLabel { Text(Int(value).formatted()) }
                }
            }
        }
        .chartYAxis {
            if percentages {
                AxisMarks(values: [0.0, 0.25, 0.5, 0.75, 1.0]) { axis in
                    AxisGridLine()
                    if let value = axis.as(Double.self) {
                        AxisValueLabel { Text(value.formatted(.percent)) }
                    }
                }
            } else {
                AxisMarks()
            }
        }
        .chartXAxisLabel("Game in date order")
        .chartXSelection(value: Binding<Double?>(
            get: { inspectedIndex.map(Double.init) },
            set: { value in
                if let value { inspectedIndex = min(count, max(1, Int(value.rounded()))) }
            }
        ))
        .frame(height: 235)
        .accessibilityLabel(percentages ? "Shooting percentages by game" : "Stat counts by game")
    }

    private func trendMarks(_ values: [AnalyticsGameValues], metrics: [AnalyticsMetric]) -> some View {
        Chart {
            ForEach(metrics) { metric in
                marks(for: metric, values: values)
            }
            if let inspectedIndex, (1...values.count).contains(inspectedIndex) {
                RuleMark(x: .value("Selected game", Double(inspectedIndex)))
                    .foregroundStyle(Color.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    @ChartContentBuilder
    private func marks(for metric: AnalyticsMetric, values: [AnalyticsGameValues]) -> some ChartContent {
        ForEach(values.indices, id: \.self) { index in
            if let value = metric.value(in: values[index]) {
                let game = PlottableValue.value("Game", Double(index + 1))
                let statistic = PlottableValue.value(metric.rawValue, value)
                let series = PlottableValue.value("Statistic", metric.rawValue)
                if !metric.isPercentage {
                    LineMark(x: game, y: statistic, series: series)
                        .foregroundStyle(by: series)
                }
                PointMark(x: game, y: statistic)
                    .foregroundStyle(by: series)
                    .symbol(by: series)
            }
        }
    }

    @ViewBuilder
    private func summarySections(_ summary: AnalyticsSummary) -> some View {
        AnalyticsOverviewSection(
            games: summary.games,
            pointsPerGame: summary.pointsPerGame,
            reboundsPerGame: summary.reboundsPerGame,
            assistsPerGame: summary.assistsPerGame
        )
        if summary.gamesWithPlayingTime > 0 {
            Section("Playing Time") {
                LabeledContent("Total", value: playingTimeLabel(summary.totalPlayingSeconds))
                LabeledContent("Average per timed game",
                               value: playingTimeLabel(summary.totalPlayingSeconds / Double(summary.gamesWithPlayingTime)))
                LabeledContent("Games with playing time", value: summary.gamesWithPlayingTime.formatted())
            }
        }
        AnalyticsShootingSection(
            fieldGoalsMade: summary.fieldGoalsMade,
            fieldGoalAttempts: summary.fieldGoalAttempts,
            threePointersMade: summary.threePointersMade,
            threePointerAttempts: summary.threePointerAttempts,
            freeThrowsMade: summary.freeThrowsMade,
            freeThrowAttempts: summary.freeThrowAttempts
        )
        AnalyticsTotalsSection(
            points: summary.points,
            rebounds: summary.rebounds,
            assists: summary.assists,
            steals: summary.steals,
            blocks: summary.blocks,
            turnovers: summary.turnovers
        )
    }
}

private struct AnalyticsOverviewSection: View {
    let games: Int
    let pointsPerGame: Double
    let reboundsPerGame: Double
    let assistsPerGame: Double

    var body: some View {
        Section("Averages") {
            LabeledContent("Games", value: String(games))
            LabeledContent("Points per game", value: pointsPerGame.formatted(.number.precision(.fractionLength(1))))
            LabeledContent("Rebounds per game", value: reboundsPerGame.formatted(.number.precision(.fractionLength(1))))
            LabeledContent("Assists per game", value: assistsPerGame.formatted(.number.precision(.fractionLength(1))))
        }
    }
}

private struct AnalyticsShootingSection: View {
    let fieldGoalsMade: Int
    let fieldGoalAttempts: Int
    let threePointersMade: Int
    let threePointerAttempts: Int
    let freeThrowsMade: Int
    let freeThrowAttempts: Int

    var body: some View {
        Section("Shooting") {
            LabeledContent("Field goals", value: percentage(fieldGoalsMade, fieldGoalAttempts))
            LabeledContent("Three-pointers", value: percentage(threePointersMade, threePointerAttempts))
            LabeledContent("Free throws", value: percentage(freeThrowsMade, freeThrowAttempts))
        }
    }

    private func percentage(_ made: Int, _ attempts: Int) -> String {
        guard attempts > 0 else { return "—" }
        return (Double(made) / Double(attempts)).formatted(.percent.precision(.fractionLength(1)))
    }
}

private struct AnalyticsTotalsSection: View {
    let points: Int
    let rebounds: Int
    let assists: Int
    let steals: Int
    let blocks: Int
    let turnovers: Int

    var body: some View {
        Section("Totals") {
            LabeledContent("Points", value: String(points))
            LabeledContent("Rebounds", value: String(rebounds))
            LabeledContent("Assists", value: String(assists))
            LabeledContent("Steals", value: String(steals))
            LabeledContent("Blocks", value: String(blocks))
            LabeledContent("Turnovers", value: String(turnovers))
        }
    }
}

private struct AnalyticsSummary {
    let gamesWithPlayingTime: Int
    let totalPlayingSeconds: TimeInterval
    let games: Int
    let points: Int
    let rebounds: Int
    let assists: Int
    let steals: Int
    let blocks: Int
    let turnovers: Int
    let fieldGoalsMade: Int
    let fieldGoalAttempts: Int
    let threePointersMade: Int
    let threePointerAttempts: Int
    let freeThrowsMade: Int
    let freeThrowAttempts: Int

    init(games: [Game]) {
        let finalGames = games.filter { $0.status == "final" }
        self.games = finalGames.count
        let playingTimes = finalGames.compactMap { $0.totalPlayingSeconds() }
        gamesWithPlayingTime = playingTimes.count
        totalPlayingSeconds = playingTimes.reduce(0, +)
        let values = finalGames.map(AnalyticsGameValues.init)
        points = values.reduce(0) { $0 + $1.points }
        rebounds = values.reduce(0) { $0 + $1.rebounds }
        assists = values.reduce(0) { $0 + $1.assists }
        steals = values.reduce(0) { $0 + $1.steals }
        blocks = values.reduce(0) { $0 + $1.blocks }
        turnovers = values.reduce(0) { $0 + $1.turnovers }
        fieldGoalsMade = values.reduce(0) { $0 + $1.fieldGoalsMade }
        fieldGoalAttempts = values.reduce(0) { $0 + $1.fieldGoalAttempts }
        threePointersMade = values.reduce(0) { $0 + $1.threePointersMade }
        threePointerAttempts = values.reduce(0) { $0 + $1.threePointerAttempts }
        freeThrowsMade = values.reduce(0) { $0 + $1.freeThrowsMade }
        freeThrowAttempts = values.reduce(0) { $0 + $1.freeThrowAttempts }
    }

    var pointsPerGame: Double { average(points) }
    var reboundsPerGame: Double { average(rebounds) }
    var assistsPerGame: Double { average(assists) }

    private func average(_ value: Int) -> Double {
        guard games > 0 else { return 0 }
        return Double(value) / Double(games)
    }
}

private struct AnalyticsGameValues {
    let counts: [String: Int]
    let points: Int
    let rebounds: Int
    let assists: Int
    let steals: Int
    let blocks: Int
    let turnovers: Int
    let fieldGoalsMade: Int
    let fieldGoalAttempts: Int
    let threePointersMade: Int
    let threePointerAttempts: Int
    let freeThrowsMade: Int
    let freeThrowAttempts: Int

    init(game: Game) {
        counts = game.statCounts
        let twos = counts["two", default: 0]
        let threes = counts["three", default: 0]
        let frees = counts["free", default: 0]
        let missedTwos = counts["missTwo", default: 0]
        let missedThrees = counts["missThree", default: 0]
        let missedFrees = counts["missFree", default: 0]
        points = twos * 2 + threes * 3 + frees
        rebounds = game.rebounds
        assists = counts["ast", default: 0]
        steals = counts["stl", default: 0]
        blocks = counts["blk", default: 0]
        turnovers = counts["tov", default: 0]
        fieldGoalsMade = twos + threes
        fieldGoalAttempts = twos + threes + missedTwos + missedThrees
        threePointersMade = threes
        threePointerAttempts = threes + missedThrees
        freeThrowsMade = frees
        freeThrowAttempts = frees + missedFrees
    }
}

private struct GameListSection<Destination: View>: View {
    let games: [Game]
    @ViewBuilder let destination: (Game) -> Destination

    var body: some View {
        Section("Games") {
            if games.isEmpty {
                ContentUnavailableView(
                    "No games yet",
                    systemImage: "basketball",
                    description: Text("Add a final score to start your library.")
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .listRowBackground(Color.clear)
            }
            ForEach(games) { game in
                NavigationLink {
                    destination(game)
                } label: {
                    GameRow(game: game)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            }
        }
    }
}

private struct GameVenuePicker: View {
    @Binding var venue: String

    private let options = ["Home", "Away", "Neutral"]

    var body: some View {
        Picker("Venue", selection: $venue) {
            Text("Not set").tag("")
            ForEach(options, id: \.self) { option in
                Text(option).tag(option)
            }
            if !venue.isEmpty, !options.contains(venue) {
                Text(venue).tag(venue)
            }
        }
    }
}

private struct GameLabelPicker: View {
    @Binding var label: GameLabel?

    var body: some View {
        Picker("Game Label", selection: $label) {
            Text("No Label").tag(nil as GameLabel?)
            ForEach(GameLabel.allCases, id: \.self) { option in
                Text(option.rawValue).tag(Optional(option))
            }
        }
    }
}

private struct TeamSeasonPicker: View {
    let seasons: [TeamSeason]
    @Binding var selection: UUID?

    var body: some View {
        if !seasons.isEmpty || selection != nil {
            Picker("Team Season", selection: $selection) {
                Text("Unassigned").tag(nil as UUID?)
                ForEach(seasons) { season in
                    Text(season.title).tag(Optional(season.id))
                }
                if let selection, !seasons.contains(where: { $0.id == selection }) {
                    Text("Unavailable Season").tag(Optional(selection))
                }
            }
        }
    }
}

private struct TeamSeasonsSection: View {
    @Binding var seasons: [TeamSeason]

    var body: some View {
        Section("Team Seasons") {
            ForEach(seasons) { season in
                NavigationLink(season.title) {
                    TeamSeasonEditor(season: season) { updated in
                        guard let index = seasons.firstIndex(where: { $0.id == updated.id }) else { return }
                        seasons[index] = updated
                    }
                }
            }
            NavigationLink {
                TeamSeasonEditor { seasons.append($0) }
            } label: {
                Label("Add Team Season", systemImage: "plus.circle")
            }
        }
    }
}

private struct TeamSeasonEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var season: TeamSeason
    @State private var year: String
    @State private var validationMessage = ""
    @State private var showingValidation = false
    let isNew: Bool
    let onSave: (TeamSeason) -> Void

    init(season: TeamSeason? = nil, onSave: @escaping (TeamSeason) -> Void) {
        let draft = season ?? TeamSeason(name: "", year: Calendar(identifier: .gregorian).component(.year, from: .now),
                                         league: .uil)
        _season = State(initialValue: draft)
        _year = State(initialValue: String(draft.year))
        isNew = season == nil
        self.onSave = onSave
    }

    var body: some View {
        Form {
            LabeledContent("Team Name") {
                TextField("Required", text: $season.name)
                    .textInputAutocapitalization(.words)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("Team Name")
            }
            Picker("League", selection: $season.league) {
                ForEach(TeamSeason.League.allCases, id: \.self) { league in
                    Text(league.rawValue).tag(league)
                }
            }
            LabeledContent("Year") {
                TextField("Year", text: $year)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            Picker("High School Grade", selection: $season.grade) {
                Text("No Grade").tag(nil as Int?)
                ForEach(9...12, id: \.self) { grade in
                    Text("Grade \(grade)").tag(Optional(grade))
                }
            }
        }
        .navigationTitle(isNew ? "Add Team Season" : "Edit Team Season")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isNew ? "Add" : "Done", action: save)
            }
        }
        .alert("Check Team Season", isPresented: $showingValidation) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(validationMessage)
        }
    }

    private func save() {
        guard let name = season.name.nilIfBlank else {
            validationMessage = "Enter a team name, such as your school or AAU club."
            showingValidation = true
            return
        }
        guard let validYear else {
            validationMessage = "Enter a four-digit year, such as 2026."
            showingValidation = true
            return
        }
        season.name = name
        season.year = validYear
        onSave(season)
        dismiss()
    }

    private var validYear: Int? {
        guard let year = Int(year.trimmingCharacters(in: .whitespacesAndNewlines)), (1000...9999).contains(year) else { return nil }
        return year
    }
}

private struct GameDetailsEditor: View {
    @Binding var date: Date
    @Binding var opponent: String
    @Binding var us: String
    @Binding var them: String
    @Binding var notes: String
    @Binding var grade: String
    @Binding var venue: String
    @Binding var label: GameLabel?
    @Binding var teamSeasonID: UUID?
    let teamSeasons: [TeamSeason]

    var body: some View {
        Section("Game") {
            DatePicker("Date", selection: $date, displayedComponents: .date)
            TextField("Opponent", text: $opponent)
            TextField("Our score", text: $us).keyboardType(.numberPad)
            TextField("Their score", text: $them).keyboardType(.numberPad)
            GameVenuePicker(venue: $venue)
            GameLabelPicker(label: $label)
            TeamSeasonPicker(seasons: teamSeasons, selection: $teamSeasonID)
            TextField("Grade", text: $grade)
            TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...6)
        }
    }
}

private struct BoxScoreEditor: View {
    @Binding var counts: [String: Int]

    var body: some View {
        Section("Stats") {
            ForEach(Game.stats, id: \.self) { stat in
                Stepper(stat, value: Binding(
                    get: { counts[stat, default: 0] },
                    set: { counts[stat] = $0 }
                ), in: 0...999)
            }
        }
    }
}

private struct LiveEventsEditor: View {
    @Binding var events: [Play]
    let gamePeriod: Int

    var body: some View {
        Section {
            NavigationLink {
                LiveEventForm(
                    event: Play(id: UUID().uuidString, stat: "", period: gamePeriod,
                                time: Date().timeIntervalSince1970),
                    onSave: { events.append($0) }
                )
            } label: {
                Label("Add Missed Event", systemImage: "plus.circle")
            }

            if events.isEmpty {
                Text("No recorded events")
                    .foregroundStyle(.secondary)
            }
            ForEach(events) { event in
                NavigationLink {
                    LiveEventForm(event: event) { updated in
                        guard let index = events.firstIndex(where: { $0.id == updated.id }) else { return }
                        events[index] = updated
                    } onDelete: {
                        events.removeAll { $0.id == event.id }
                    }
                } label: {
                    LabeledContent(statLabel(event.stat), value: playingTimePeriodLabel(event.period))
                }
            }
        } header: {
            Text("Game Events")
        } footer: {
            Text("Tap an event to change its stat or period, or to remove it. Editing made shots adjusts our score. Tap Save to apply your changes to the game.")
        }
    }
}

private struct LiveEventForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var event: Play
    @State private var confirmingDelete = false
    let onSave: (Play) -> Void
    let onDelete: (() -> Void)?

    private let shotStats = ["two", "missTwo", "three", "missThree", "free", "missFree"]
    private let reboundStats = ["oreb", "dreb", "reb"]

    init(event: Play, onSave: @escaping (Play) -> Void, onDelete: (() -> Void)? = nil) {
        _event = State(initialValue: event)
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        Form {
            Section("Period") {
                Picker("Period", selection: $event.period) {
                    ForEach(1...5, id: \.self) { period in
                        Text(playingTimePeriodLabel(period)).tag(period)
                    }
                    if event.period > 5 {
                        Text(playingTimePeriodLabel(event.period)).tag(event.period)
                    }
                }
                .pickerStyle(.segmented)
            }
            statSection("Shots", stats: shotStats)
            statSection("Rebounds", stats: reboundStats)
            statSection("Other Stats", stats: Game.liveStats.filter {
                !shotStats.contains($0) && !reboundStats.contains($0)
            })

            if onDelete != nil {
                Section {
                    Button("Remove Event", role: .destructive) { confirmingDelete = true }
                }
            }
        }
        .navigationTitle(onDelete == nil ? "Add Missed Event" : "Edit Event")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(onDelete == nil ? "Add" : "Done") {
                    onSave(event)
                    dismiss()
                }
                .disabled(event.stat.isEmpty)
            }
        }
        .alert("Remove this event?", isPresented: $confirmingDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                onDelete?()
                dismiss()
            }
        }
    }

    private func statSection(_ title: String, stats: [String]) -> some View {
        Section(title) {
            ForEach(stats, id: \.self) { stat in
                Button {
                    event.stat = stat
                } label: {
                    HStack {
                        Text(statLabel(stat))
                            .foregroundStyle(.primary)
                        Spacer()
                        if event.stat == stat {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(event.stat == stat ? .isSelected : [])
            }
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

private extension Color {
    init(hex: String) {
        let value = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let number = UInt64(value, radix: 16) ?? 0
        self.init(
            red: Double((number >> 16) & 0xFF) / 255,
            green: Double((number >> 8) & 0xFF) / 255,
            blue: Double(number & 0xFF) / 255
        )
    }
}
