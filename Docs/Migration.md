# Courtside migration assessment

Inspected `gibsonjs27/courtside` at commit `7eaeb7d3ec0be21e23d3cd54f325a719e7c78b46`. The assessment uses the checked-in SQL migrations and the browser code that actually reads and writes those tables. The live database rows, browser queues, and original OneDrive files were not accessed during this foundation pass.

| Source | What it contains | Migration |
| --- | --- | --- |
| Supabase `private_games` | Owner, game ID, revision, authoritative `data` JSON. Includes date, opponent, scores, mode, status, period, counts, event IDs/stat/period/time, notes, grade, venue and publication flag. The delete RPC can leave tombstones. | Import the selected owner’s active rows. Preserve game IDs, revisions, event data, and the historical publication flag. |
| Browser IndexedDB | `courtside:<base pathname>`, object store `state`, keyed by authenticated user UUID. Holds local games and pending save/publish/unpublish/delete commands. Separate `demo` and `public` keys hold demo/cached data. | Sync or reconcile every device/browser first. Optional owner-scope snapshots detect nonempty queues and local records that disagree with the export. |
| Supabase `public_profile` | Singleton profile with name, team, number, position and season. | Import as private profile data. |
| Supabase `approved_games` and `published_highlights` | Published summaries and projection of link metadata. | Archive separately if needed for historical comparison. Native builds have no public publishing surface. |
| Supabase `game_clips` and OneDrive | Clip UUID, game UUID, owner, title, timestamp, OneDrive item ID, and optional sharing links and permission IDs. Original video bytes are in OneDrive. | Use item IDs to locate and download the originals with the owner’s OneDrive access. Preserve clip identity, game association, title, timestamp and video bytes. Existing sharing links and permissions stay in the legacy system. |
| `tracker_admins` and `game_command_receipts` | Legacy authorization and replay bookkeeping. | Retain in the source system for rollback and audit. |

## Read-only extraction and conversion

1. Before exporting for rehearsal, have the owner sync every legacy browser and confirm that no commands remain pending. Preserve a copy of any unresolved queue and reconcile conflicts in the legacy app. Repeat this step for the final export after writes have stopped everywhere.
2. Export JSON arrays with read-only access. Use one consistent snapshot for the Supabase data. Save the selected owner’s `id, owner_id, revision, data` rows to `private_games.json`, the same owner’s `id, owner_id, game_id, title, created_at` rows to `game_clips.json`, and the singleton `name, team, number, position, season` row to `public_profile.json`. For an empty set use `[]`. Include deleted game rows so they can be accounted for. Keep source exports outside Git.
3. Optionally export each refreshed owner-scope IndexedDB state to a separate `browser-*.json` in the same input folder. A snapshot includes its `games` and `queue` arrays. When no snapshot is supplied, queue verification depends on the owner’s manual check.
4. Download each original OneDrive file. Place it in an input subfolder named `media` with the clip UUID as the filename stem and the original video extension. Create an empty `media` folder if there are no clips. Public links by themselves cannot stand in for the original video bytes.
5. From the project root, run `swift run courtside-migrate OWNER_UUID /path/to/MigrationInput /path/to/Rehearsal.courtside`. The tool reads local exports only. It is a separate executable and is outside the iPhone target. The public-facing app uses the same generic backup import for personal migration and regular restores.

## Cutover checks

Rehearse with a separate local installation first. Compare active game IDs and totals, live event counts and timestamps, scores, notes, grade and venue, profile fields, clip counts and checksums. Play representative original clips and test large files. Export from iOS and import into a clean local store. For the signed Cloud build, verify airplane-mode writes, reconnect and two-device metadata sync, iCloud Drive visibility and download, and access isolation with a different Apple Account. After the same checks pass on a final snapshot, move daily entry to iPhone. Keep Supabase, OneDrive originals, and the legacy app available as the rollback source until the final import and cloud checks pass.
