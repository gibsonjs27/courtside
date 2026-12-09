# Courtside

Courtside is a basketball reporting site built with React, TypeScript and Vite. The public player profile shows published game results, box scores, season records, career stats and OneDrive highlights. Use the iOS app for live scoring and the web Admin to enter and publish completed games.

## Run locally

Use Node.js 24 and pnpm 11.25.0.

```sh
pnpm install --frozen-lockfile
pnpm dev
pnpm build
```

The public view reads [the published JSON file](public/data/courtside.json). Use a test repository or mock GitHub requests when testing Admin. Saving in Admin with production repository access changes the live data.

## Store and publish games

- The private repository, `gibsonjs27/courtside-data`, holds the full game records, notes, play logs, OneDrive metadata, and the last approved public projection in `courtside.json`. Keep that repository private.
- The public repository, `gibsonjs27/courtside`, holds only the published projection at `public/data/courtside.json`. GitHub Pages serves this file. A successful public-file commit triggers the Pages workflow, so changes can take a short time to appear on the site.
- Open **Admin** with a [fine-grained GitHub token](https://github.com/settings/personal-access-tokens/new) scoped to the two Courtside repositories with repository **Contents: Read and write** access. Enter it directly in the Admin page. Courtside keeps it in memory for the open session and sends it only to the GitHub API. Reloading or returning from a OneDrive sign-in requires re-entering it.
- Use **Post-game entry** or **Edit** to enter a completed game. **Save privately** and **Save without publishing** write to the private repository. **Save and publish** replaces the public snapshot for that game. **Refresh and sync** reloads games and retries a pending public update.
- Admin requires an internet connection to save. Public reports can be read offline after the site has cached a complete release. For an incomplete game from the former web tracker, **Enter final box score** starts with its recorded totals and retains the original play log.

## Deploy

Set GitHub Pages to use GitHub Actions. The [Pages workflow](.github/workflows/pages.yml) runs when `main` changes. If highlights are enabled, set `VITE_ONEDRIVE_CLIENT_ID` in the public repository's Actions variables. Use a personal Microsoft accounts app with delegated `Files.ReadWrite` and register the full Courtside URL including the trailing slash as a single-page application redirect. Video files remain in OneDrive. Published highlights store sharing links in JSON.

## Migration and rollback

Run [the export query](supabase/export-github-archive.sql) in the original Supabase project to produce the private repository file. Export the current approved projection separately or take it from the `published` property. Only that projection belongs in the public repository. Retain the original Supabase data and export any pending changes from the former Admin workspace before cutover. The earlier SQL migrations are kept for reference.
