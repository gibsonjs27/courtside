# Courtside

A responsive, single-player basketball tracker built with React, TypeScript and Vite. The public page shows a player profile, season averages, a scoring trend and approved game results. The admin workspace supports post-game box scores, private notes and explicit publication.

## Try the demo

Use Node.js 24 and pnpm 11.25.0. Leave both Supabase variables empty.

```sh
pnpm install --frozen-lockfile
pnpm dev
```

Open the URL printed in the terminal. In **Admin**, choose **Post-game entry**, enter a completed game, and select **Save and publish** to show its stats on the profile. The fictional Jordan Miller and five sample games are included. Demo changes stay in this browser's IndexedDB and do not transfer to production.

To try reloading offline, use `pnpm build` and `pnpm preview`. Open the preview online first and wait for the service worker to finish caching before going offline. The Vite development server does not register a service worker.

## Connect Supabase

1. Create a Supabase project. In **SQL Editor**, run the contents of [the migration](supabase/migrations/202611210001_courtside.sql) once. Check that it finishes successfully.
2. In **Authentication → Users**, create a confirmed email/password user for the scorekeeper and copy its User UID. Disable public sign-ups in Authentication if you do not need them. Only allowlisted users can access tracker data.
3. In SQL Editor, insert the scorekeeper and a public profile. Replace the placeholder UUID, then enter the player details you want visitors to see. A first name, nickname or initials work in the profile.

   ```sql
   insert into public.tracker_admins (user_id)
   values ('00000000-0000-0000-0000-000000000000');

   insert into public.public_profile (id, name, team, number, position, season)
   values (1, 'Jordan M.', 'Westfield Wolves', '24', 'Guard', '2026–27 Season')
   on conflict (id) do update set
     name = excluded.name, team = excluded.team, number = excluded.number,
     position = excluded.position, season = excluded.season;
   ```

4. Copy `.env.example` to `.env.local`. Set `VITE_SUPABASE_URL` to the project URL and `VITE_SUPABASE_PUBLISHABLE_KEY` to the project's publishable key. The values are bundled into the site. Keep the secret and service-role keys out of the frontend and GitHub repository.
5. Run `pnpm dev`. In **Admin**, sign in with the account from step 2. Save a private game, open the profile in a separate browser profile, then verify the game appears only after approval. Use **Edit** on a completed game to correct its box score. **Save without publishing** keeps the current public snapshot visible, and **Save and publish** replaces it. Previously recorded play logs remain available. For an incomplete game from the old tracker, use **Enter final box score** to review its recorded totals and finish the entry.

[Supabase password authentication](https://supabase.com/docs/guides/auth/passwords) · [Supabase row-level security](https://supabase.com/docs/guides/database/postgres/row-level-security)

## Deploy to GitHub Pages

1. Copy the project files into the root of a GitHub repository, including hidden files and `.github/workflows/pages.yml`. The workflow builds from `main` or can be run manually.
2. For production, add both Supabase values in **Settings → Secrets and variables → Actions → Variables**. Leave both unset for a public demo. A change to repository variables takes effect on the next build.
3. Under **Settings → Pages**, select **GitHub Actions** as the source. Push to `main` or run **Publish Courtside** from the Actions tab. GitHub shows the URL in the deployment job. Relative assets and hash navigation support a project path such as `https://USER.github.io/REPO/`.

[GitHub Pages publishing options](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site)

## Data and offline behavior

- Public reads are limited to `public_profile` and `approved_games`. Approved snapshots contain the opponent, date, final team score, points, rebounds, assists, steals and blocks. Private events, shooting counts, turnovers, fouls and notes stay in owner-scoped game records. Edits are private until you republish.
- Open production once and sign in online before a game. Keep the admin workspace available when expecting a loss of internet. IndexedDB stores edits and pending commands together and replays the queue when the app is open online with a valid session. If an offline reload cannot restore the session, reconnect and sign in again to resume syncing.
- Server revisions prevent a second device from silently overwriting a game. A conflicting command pauses the queue. Export pending changes, then discard the pending queue and re-enter the needed changes against the latest server version. Treat the export as private. Use one device at a time when editing a game.
- The browser retains cached data and unsynced edits on the reporting device. Use a trusted browser profile. Clearing its site data removes unsynced edits. Previously cached public stats can remain visible offline until the visitor reconnects.
- The profile overview uses the most recent published season, and **All charts** opens the career explorer. Seasons run August through July and are assigned from the game date. Set **Grade** and **Venue** when entering or editing a game. Older games without these fields appear as **Unspecified** until tagged. Save and publish a tagged game for its grade and venue to appear publicly. In Admin, **Detailed stats** includes private shooting splits, turnovers and fouls.
- Run the [career splits migration](supabase/migrations/202611210002_career_splits.sql) after the initial migration when setting up a new project or upgrading an existing one.

## Delete a private game

In **Admin → My games**, open an unpublished game and choose **Delete game**. Confirm the game shown in the prompt. Deletions made offline sync when the admin workspace reconnects. Published games are protected by the database.

Apply the [unpublished game deletion migration](supabase/migrations/202611210003_delete_unpublished.sql) after the career splits migration to enable this in Supabase.

## Connect personal OneDrive for highlights

Register a personal Microsoft accounts application in Microsoft Entra. Add the
deployed Courtside URL (including its trailing slash) as a **Single-page
application** redirect URI. Add the delegated Microsoft Graph permission
`Files.ReadWrite`; Microsoft's upload and sharing APIs document this scope
for personal accounts. Courtside writes clips to its OneDrive application
folder. Microsoft consent grants broader delegated file access than that
folder. This browser client uses PKCE and needs no client secret.

In GitHub Actions repository variables, set `VITE_ONEDRIVE_CLIENT_ID` to the
Application (client) ID. Apply
[migration 202611220001](supabase/migrations/202611220001_game_clips.sql)
in Supabase before deploying with the variable set.

In **Admin → My games**, open a synced game and select **Connect OneDrive**.
Upload a named MP4, MOV, or M4V clip up to 250 MB while online. A new clip stays
private until you choose **Publish clip**. Visitors can then play it under
**Highlights** on the profile. Unpublishing revokes the app-created sharing
link. For the first live test, check playback in Safari while signed out of
Microsoft. Video encoding support can vary with the original recording format.

## Game labels

Apply the [game labels migration](supabase/migrations/202611220005_game_labels.sql)
after the earlier migrations to show labels on the public profile. In Admin,
choose **District**, **Tournament**, or **No label** when entering or editing a
completed game. Existing games start unlabeled. Use **Save and
publish** to update a game's public label.

The season overview shows the district record when the season includes a
published District game. **Exclude tournament games** changes the displayed
team record while keeping tournament games in the game log and player stats.
