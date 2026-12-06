# Courtside for iPhone

A native SwiftUI foundation for Courtside. It requires iOS 17 or later. The local SwiftData store opens without a server or account. The separate Cloud build uses the signed-in Apple Account’s private CloudKit database for game, player, and clip metadata. Videos live in the app’s local storage. A Cloud build copies local clips into the user’s Courtside folder in Files after import and retries when the app returns to the foreground. **Copy Videos to iCloud Drive** retries on demand. A second device can download a clip on demand after its metadata arrives. There is no app-operated backend.

## Run

Open `Courtside.xcodeproj` in Xcode and run **Courtside** on an iPhone simulator for local development. Debug uses a separate bundle identifier. Run `swift test` from the project directory for the synthetic backup, import, and persistence tests.

For signed cloud testing, select your Apple developer team, register the bundle ID, associate the iCloud container, and enable Push Notifications, iCloud Documents, CloudKit and remote notification background delivery. The **Cloud** build configuration includes the required entitlement and plist settings. Register bundle ID `com.gibsonjs27.and1statstracker` and associate it with the existing iCloud container `iCloud.com.gibsonjs27.courtside`. If you change the container ID, also update the key under `NSUbiquitousContainers` in `App/CloudInfo.plist`. Set the shared scheme’s Run configuration to **Cloud** for signed testing. Validate development sync on two physical devices using the same Apple Account, then deploy the generated CloudKit schema and configure the production push environment before distribution.

Start a live game to log plays, select the quarter, and use **Check In** and **Check Out** to track the player’s time on court. Use **Pause** and **Resume** for stoppages. Changing quarters pauses a running timer, and finalizing closes the active stint. Playing time continues while the app is closed if the timer was running. Use **Edit Playing Time** in the live tracker or **Edit** in a finalized game to correct quarter totals. Stats shows total and average playing time for finalized games with recorded time. Cloud metadata sync is automatic in the Cloud build.

## Backups

A version 1 `.courtside` backup is a file package. It contains a readable `manifest.json` and a `media/` directory with original video bytes. Media filenames use SHA-256 plus the original extension. Imports validate the format version, record IDs, game-to-clip references, and video checksums. Import adds new records, skips identical records, and declines conflicts. Retain the whole package when moving it between systems. ZIP the enclosing package if a service treats it as a plain directory.

Large-library import and export still need testing on a physical phone. Package import uses Foundation file wrappers, which may load media contents into memory. Private CloudKit sync is separate from the portable backup. Initial imports should run on one device and be allowed to sync to the others.

See [Migration assessment](Docs/Migration.md) for the legacy source map and cutover checks.
