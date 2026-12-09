import { stats, summary, type Game, type GameWrite, type Profile, type PublicGame } from './model'
import { allowedVideoLink } from './oneDrive'

export type Highlight = { id: string; game_id: string; title: string; embed_url: string; inline_player: boolean }
export type Clip = { id: string; game_id: string; title: string; item_id: string; embed_url: string | null; permission_id: string | null; inline_player: boolean }
export type Snapshot = { version: 1; revision: number; profile: Profile; games: PublicGame[]; highlights: Highlight[] }
export type Archive = { version: 1; games: Game[]; clips: Clip[]; published: Snapshot }

const publicRepo = 'gibsonjs27/courtside'
const privateRepo = 'gibsonjs27/courtside-data'
const publicPath = 'public/data/courtside.json'
const privatePath = 'courtside.json'

function pickGame(game: PublicGame): PublicGame {
  const { id, date, opponent, us, them, pts, reb, ast, stl, blk, grade, venue, label, box } = game
  return { id, date, opponent, us, them, pts, reb, ast, stl, blk, grade, venue, label,
    box: box && Object.fromEntries(stats.map(stat => [stat, box[stat]])) as PublicGame['box'] }
}

export function snapshot(data: Snapshot): Snapshot {
  const { name, team, number, position, season } = data.profile
  return {
    version: 1, revision: data.revision, profile: { name, team, number, position, season },
    games: data.games.map(pickGame),
    highlights: data.highlights.flatMap(({ id, game_id, title, embed_url, inline_player }) =>
      allowedVideoLink(embed_url) ? [{ id, game_id, title, embed_url, inline_player }] : []),
  }
}

export function readSnapshot(data: Snapshot): Snapshot {
  if (data?.version !== 1 || !Number.isSafeInteger(data.revision) || data.revision < 0 ||
    !data.profile || !Array.isArray(data.games) || !Array.isArray(data.highlights)) {
    throw new Error('The published Courtside file has an unsupported format.')
  }
  return snapshot(data)
}

export function changeGame(archive: Archive, kind: GameWrite, game: Game) {
  const previous = archive.games.find(item => item.id === game.id)
  if ((previous?.rev ?? 0) !== game.rev) throw new Error('This game changed on another device. Refresh and reopen it.')
  if (kind === 'delete') {
    if (!previous || previous.published || archive.clips.some(clip => clip.game_id === game.id)) {
      throw new Error('Only unpublished games without clips can be deleted.')
    }
    archive.games = archive.games.filter(item => item.id !== game.id)
    return
  }
  const publish = kind === 'publish' || kind === 'save-and-publish'
  if (publish && game.status !== 'final') throw new Error('Enter the final box score before publishing.')
  const next = { ...game, rev: game.rev + 1, published: publish || (kind === 'save' && Boolean(previous?.published)) }
  archive.games = [next, ...archive.games.filter(item => item.id !== game.id)]
  if (kind === 'save') return
  archive.published.games = archive.published.games.filter(item => item.id !== game.id)
  if (publish) archive.published.games.push(summary(next))
  archive.published.revision++
}

export function changeClips(archive: Archive, clips: Clip[]) {
  archive.clips = clips
  const highlights = clips.flatMap(({ id, game_id, title, embed_url, inline_player }) =>
    embed_url ? [{ id, game_id, title, embed_url, inline_player }] : [])
  if (JSON.stringify(highlights) !== JSON.stringify(archive.published.highlights.map(clip => ({
    id: clip.id, game_id: clip.game_id, title: clip.title, embed_url: clip.embed_url, inline_player: clip.inline_player,
  })))) {
    archive.published.highlights = highlights
    archive.published.revision++
  }
}

type FileData<T> = { sha: string; data: T }

export class GitHubArchive {
  constructor(private readonly token: string) {}

  private async request<T>(repo: string, path: string, init?: RequestInit): Promise<T> {
    const response = await fetch('https://api.github.com/repos/' + repo + path, {
      ...init, cache: 'no-store', redirect: 'error',
      headers: { Authorization: 'Bearer ' + this.token, Accept: 'application/vnd.github+json',
        ...(init?.body && { 'Content-Type': 'application/json' }) },
    })
    if (!response.ok) {
      if (response.status === 409 || response.status === 422) throw new Error('GitHub rejected the update. Refresh the game before retrying.')
      throw new Error('GitHub could not access ' + repo + ' (' + response.status + '). Check the token and repository access.')
    }
    return response.json() as Promise<T>
  }

  private async file<T>(repo: string, path: string): Promise<FileData<T>> {
    const file = await this.request<{ sha: string; encoding: string; content: string }>(repo, '/contents/' + path)
    const blob = file.encoding === 'base64' ? file :
      await this.request<{ content: string }>(repo, '/git/blobs/' + file.sha)
    const bytes = Uint8Array.from(atob(blob.content), character => character.charCodeAt(0))
    return { sha: file.sha, data: JSON.parse(new TextDecoder().decode(bytes)) as T }
  }

  private async save<T>(repo: string, path: string, file: FileData<T>, message: string) {
    const bytes = new TextEncoder().encode(JSON.stringify(file.data, null, 2) + '\n')
    let binary = ''
    for (let offset = 0; offset < bytes.length; offset += 8192) {
      binary += String.fromCharCode(...bytes.subarray(offset, offset + 8192))
    }
    await this.request(repo, '/contents/' + path, {
      method: 'PUT', body: JSON.stringify({ message, sha: file.sha, content: btoa(binary) }),
    })
  }

  private async checkPrivateRepo() {
    const repo = await this.request<{ private: boolean }>(privateRepo, '')
    if (!repo.private) throw new Error('The Courtside data repository must be private.')
  }

  async open() {
    await Promise.all([this.checkPrivateRepo(), this.file<Snapshot>(publicRepo, publicPath)])
    return this.load()
  }

  private async archive() {
    const file = await this.file<Archive>(privateRepo, privatePath)
    if (file.data?.version !== 1 || !Array.isArray(file.data.games) || !Array.isArray(file.data.clips)) {
      throw new Error('The private Courtside file has an unsupported format.')
    }
    readSnapshot(file.data.published)
    return file
  }

  async load() { return (await this.archive()).data }

  async update(change: (data: Archive) => void, message: string) {
    await this.checkPrivateRepo()
    const file = await this.archive()
    change(file.data)
    await this.save(privateRepo, privatePath, file, message)
    return file.data
  }

  async publish() {
    const publicFile = await this.file<Snapshot>(publicRepo, publicPath)
    const approved = readSnapshot((await this.archive()).data.published)
    if (readSnapshot(publicFile.data).revision >= approved.revision) return
    await this.save(publicRepo, publicPath, { sha: publicFile.sha, data: approved }, 'Publish Courtside reports')
  }
}
