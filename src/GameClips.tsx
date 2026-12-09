import { useEffect, useState, type FormEvent } from 'react'
import { changeClips, type Clip, type Highlight } from './github'
import type { UpdateArchive } from './Admin'
import { allowedVideoLink, connectOneDrive, finishOneDriveConnection, oneDriveConfigured, oneDriveConnected,
  revokeOneDriveClip, shareOneDriveClip, trashOneDriveClip, uploadOneDriveClip } from './oneDrive'

const message = (error: unknown) => error instanceof Error ? error.message : String(error)

function Player({ title, url, inline }: { title: string; url: string; inline: boolean }) {
  const [playing, setPlaying] = useState(false)
  const embed = allowedVideoLink(url)
  if (!embed) return null
  const external = <a className="highlight-external" href={embed} target="_blank" rel="noreferrer"
    aria-label={'Watch ' + title + ' in OneDrive'}>{inline ? 'Open in OneDrive' : 'Play in OneDrive'} ↗</a>
  if (!inline) return external
  return <>
    <div className="highlight-actions">
      <button type="button" className="primary highlight-play" aria-expanded={playing} onClick={() => setPlaying(!playing)}>
        {playing ? 'Close player' : 'Play here'}
      </button>
      {external}
    </div>
    {playing && <iframe className="highlight-player" src={embed} title={title} allow="autoplay; fullscreen; picture-in-picture" allowFullScreen referrerPolicy="no-referrer" />}
  </>
}

export function GameHighlights({ clips }: { clips: Highlight[] }) {
  return <div className="highlight-grid">{clips.map(clip => <article key={clip.id}>
    <h3>{clip.title}</h3>
    <Player key={clip.embed_url} title={clip.title} url={clip.embed_url} inline={clip.inline_player !== false} />
  </article>)}</div>
}

export default function GameClips({ gameId, clips, updateArchive }: { gameId: string; clips: Clip[]; updateArchive: UpdateArchive }) {
  const [busy, setBusy] = useState(false)
  const [notice, setNotice] = useState('')
  const [connected, setConnected] = useState(oneDriveConnected)
  const [unsavedClip, setUnsavedClip] = useState<Clip>()
  useEffect(() => {
    if (!oneDriveConfigured) return
    let active = true
    void finishOneDriveConnection().then(() => {
      if (active) setConnected(oneDriveConnected())
    }).catch(error => { if (active) setNotice(message(error)) })
    return () => { active = false }
  }, [gameId])

  const run = async (action: () => Promise<unknown>) => {
    setBusy(true)
    setNotice('')
    try { await action() }
    catch (error) { setNotice(message(error)) }
    finally { setConnected(oneDriveConnected()); setBusy(false) }
  }

  if (!oneDriveConfigured) return null

  const saveClip = async (clip: Clip) => {
    await updateArchive(archive => {
      if (!archive.games.some(game => game.id === gameId)) throw new Error('This game was removed. Refresh before attaching a clip.')
      if (!archive.clips.some(item => item.id === clip.id)) changeClips(archive, [...archive.clips, clip])
    }, 'Attach Courtside video')
    setUnsavedClip(undefined)
  }

  const updateClip = async (clip: Clip, replacement?: Clip) => {
    await updateArchive(archive => {
      const previous = archive.clips.find(item => item.id === clip.id)
      if (!previous || previous.permission_id !== clip.permission_id) throw new Error('This clip changed. Refresh before updating it.')
      changeClips(archive, replacement
        ? archive.clips.map(item => item.id === clip.id ? replacement : item)
        : archive.clips.filter(item => item.id !== clip.id))
    }, 'Update Courtside video')
  }

  const upload = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const form = event.currentTarget
    const data = new FormData(form)
    const file = data.get('video')
    const title = String(data.get('title')).trim()
    if (!(file instanceof File) || !file.size || !title) {
      setNotice('Enter a title and choose a video.')
      return
    }
    void run(async () => {
      const item = await uploadOneDriveClip(file)
      const clip: Clip = { id: crypto.randomUUID(), game_id: gameId, item_id: item.id, title, embed_url: null, permission_id: null, inline_player: true }
      setUnsavedClip(clip)
      form.reset()
      await saveClip(clip)
    })
  }

  return <section className="edit-details clips-admin" aria-label="Video clips">
    <h3>Video clips</h3>
    <p>Upload to OneDrive, then publish individual clips to Highlights.</p>
    {!connected && <button type="button" disabled={busy} onClick={() => void run(() => connectOneDrive(gameId))}>Connect OneDrive</button>}
    {connected && !unsavedClip && <form className="game-form" onSubmit={upload}>
      <label>Clip title<input name="title" required maxLength={100} /></label>
      <label>Video<input name="video" type="file" accept="video/mp4,video/quicktime,video/x-m4v,.mp4,.mov,.m4v" required /></label>
      <button className="primary" disabled={busy}>{busy ? 'Working…' : 'Upload clip'}</button>
    </form>}
    {unsavedClip && <button type="button" disabled={busy} onClick={() => void run(() => saveClip(unsavedClip))}>Retry attaching uploaded clip</button>}
    {notice && <p role="alert">{notice}</p>}
    <ul className="clip-list">{clips.map(clip => <li key={clip.id}>
      <strong>{clip.title}</strong><span>{clip.embed_url ? 'Public' : 'Private'}</span>
      <div className="action-row">
        <button type="button" disabled={busy || !connected} onClick={() => {
          if (!clip.embed_url && !confirm('Publish this clip for anyone to watch?')) return
          void run(async () => {
            if (clip.permission_id) {
              await revokeOneDriveClip(clip.item_id, clip.permission_id)
              await updateClip(clip, { ...clip, embed_url: null, permission_id: null })
            } else {
              const link = await shareOneDriveClip(clip.item_id)
              await updateClip(clip, { ...clip, embed_url: link.url, permission_id: link.permissionId, inline_player: link.inline })
            }
          })
        }}>{clip.embed_url ? 'Unpublish clip' : 'Publish clip'}</button>
        <button type="button" disabled={busy || !connected} onClick={() => {
          if (!confirm('Remove this clip from Courtside and move its OneDrive file to the recycle bin?')) return
          void run(async () => {
            await trashOneDriveClip(clip.item_id)
            await updateClip(clip)
          })
        }}>Delete clip</button>
      </div>
    </li>)}</ul>
  </section>
}
