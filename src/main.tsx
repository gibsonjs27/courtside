import { disconnectOneDrive } from './oneDrive'
import { useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import Admin, { SignIn } from './Admin'
import PublicView from './PublicView'
import StatsExplorer from './StatsExplorer'
import { changeGame, GitHubArchive, readSnapshot, type Archive, type Snapshot } from './github'
import type { GameWrite, Game } from './model'
import './styles.css'

const message = (error: unknown) => error instanceof Error ? error.message : String(error)

function Ball() {
  return <span className="brand-ball" aria-hidden="true"><i/><b/></span>
}

const themes = ['System', 'Light', 'Dark'] as const
type Theme = typeof themes[number]
const themeKey = 'courtside-theme:' + new URL(import.meta.env.BASE_URL, location.href).pathname

function storedTheme(): Theme {
  try {
    return themes.find(theme => theme === localStorage.getItem(themeKey)) ?? 'System'
  } catch {
    return 'System'
  }
}

function App() {
  const [theme, setTheme] = useState(storedTheme)
  const changeTheme = (value: string) => {
    const chosen = themes.find(item => item === value)
    if (!chosen) return
    document.documentElement.dataset.theme = chosen.toLowerCase()
    setTheme(chosen)
    try { localStorage.setItem(themeKey, chosen) } catch { /* Use the choice for this visit. */ }
  }
  const [hash, setHash] = useState(() => location.hash)
  const [page, search] = hash.split('?', 2)
  const admin = page === '#admin'
  const statsPage = page === '#stats-explorer'
  const metric = new URLSearchParams(search).get('metric')
  const initialMetric = metric === 'pts' || metric === 'reb' || metric === 'ast' ? metric : undefined

  useEffect(() => {
    if (statsPage) {
      window.scrollTo(0, 0)
      document.title = 'Courtside — All Stats'
    } else {
      document.title = 'Courtside — Player Tracker'
    }
  }, [statsPage])
  const [client, setClient] = useState<GitHubArchive>()
  const [archive, setArchive] = useState<Archive>()
  const [publicState, setPublicState] = useState<Snapshot>()
  const [notice, setNotice] = useState('')
  const [publishError, setPublishError] = useState('')
  const [publishing, setPublishing] = useState(false)

  useEffect(() => {
    const navigate = () => { setHash(location.hash); setNotice('') }
    addEventListener('hashchange', navigate)
    return () => removeEventListener('hashchange', navigate)
  }, [])

  useEffect(() => {
    const controller = new AbortController()
    void fetch(new URL('data/courtside.json', document.baseURI), { signal: controller.signal, cache: 'no-cache' })
      .then(async response => {
        if (!response.ok) throw new Error('Could not load the published game records.')
        setPublicState(readSnapshot(await response.json()))
      }).catch(error => { if (!controller.signal.aborted) setNotice(message(error)) })
    return () => controller.abort()
  }, [])

  const publish = async (github: GitHubArchive) => {
    setPublishing(true)
    try {
      await github.publish()
      setPublishError('')
    } catch (error) {
      setPublishError(message(error))
    } finally {
      setPublishing(false)
    }
  }

  const updateArchive = async (change: (value: Archive) => void, description: string) => {
    if (!client) throw new Error('Sign in to GitHub to save changes.')
    const next = await client.update(change, description)
    const changed = next.published.revision !== archive?.published.revision
    setArchive(next)
    if (changed || publishError) await publish(client)
    return next
  }

  const write = async (kind: GameWrite, game: Game) => {
    setNotice('')
    try {
      await updateArchive(value => changeGame(value, kind, game), 'Update Courtside game')
      return true
    } catch (error) {
      setNotice(message(error))
      return false
    }
  }

  const signIn = async (token: string) => {
    setNotice('')
    try {
      if (!token.startsWith('github_pat_')) throw new Error('Use a fine-grained GitHub personal access token.')
      const github = new GitHubArchive(token)
      setArchive(await github.open())
      setClient(github)
      await publish(github)
    } catch (error) { setNotice(message(error)) }
  }

  const signOut = () => {
    disconnectOneDrive()
    setClient(undefined)
    setArchive(undefined)
    setNotice('')
    setPublishError('')
  }

  const reload = async () => {
    if (!client) return
    try {
      setArchive(await client.load())
      setNotice('')
      await publish(client)
    } catch (error) { setNotice(message(error)) }
  }

  return <>
    <header className="site-header"><div className="shell nav">
      <a className="brand" href="#profile" aria-label="Courtside home"><Ball/><span>COURTSIDE</span><small>PLAYER TRACKER</small></a>
      <nav aria-label="Main navigation">
        <a href="#profile" aria-current={!admin && !statsPage ? 'page' : undefined}>Player profile</a>
        <a href="#stats-explorer" aria-current={statsPage ? 'page' : undefined}>Stats</a>
        <a href="#admin" aria-current={admin ? 'page' : undefined}>Admin</a>
      </nav>
      <select className="theme-select" aria-label="Color theme" value={theme} onChange={event => changeTheme(event.target.value)}>
        {themes.map(item => <option key={item}>{item}</option>)}
      </select>
    </div></header>
    <main className="shell">
      {notice && <div className="notice" role="alert">{notice}</div>}
      {admin && publishError && <div className="notice" role="alert">
        Game data is saved in the private repository. Public publishing needs attention. {publishError}
      </div>}
      <div className="view-enter" key={statsPage ? 'stats' : admin ? 'admin' : 'profile'}>
        {statsPage ? <section className="stats-page" aria-labelledby="all-stats-title">
          <a href="#profile">Back to player profile</a>
          <h1 id="all-stats-title">All Stats</h1>
          <StatsExplorer key={initialMetric ?? 'all'} games={publicState?.games ?? []} initialMetric={initialMetric} />
        </section> : !admin ? <PublicView profile={publicState?.profile ?? null} games={publicState?.games ?? []} highlights={publicState?.highlights ?? []}/>
          : client && archive ? <Admin archive={archive} write={write} updateArchive={updateArchive}
            reload={() => void reload()} onSignOut={signOut} publishing={publishing} />
          : <SignIn onSignIn={signIn}/>}
      </div>
    </main>
    <footer className="shell site-footer"><span><Ball/> Courtside</span></footer>
  </>
}

document.documentElement.dataset.theme = storedTheme().toLowerCase()
createRoot(document.getElementById('root')!).render(<App />)
if (import.meta.env.PROD && 'serviceWorker' in navigator) {
  void navigator.serviceWorker.register(new URL('sw.js', document.baseURI)).catch(console.error)
}
