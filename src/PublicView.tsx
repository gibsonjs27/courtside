import { curvePath } from './chartCurve'
import GameLog from './GameLog'
import type { Highlight } from './github'
import { useEffect, useState } from 'react'
import { gameDate, newest, seasonOf, teamRecord, type Profile, type PublicGame } from './model'
import rhyderJumper from './rhyder-three-point-jumper.png'

export function Court() {
  return <div className="court" aria-hidden="true"><div className="court-edge"><div className="court-arc"/><div className="court-key"/><div className="court-circle"/><div className="court-rim"/></div></div>
}

export default function PublicView({ profile, games, highlights }: { profile: Profile | null; games: PublicGame[]; highlights: Highlight[] }) {
  useEffect(() => {
    if (location.hash === '#highlights' || location.hash === '#game-log') {
      document.getElementById('game-log')?.scrollIntoView()
    }
  }, [])
  const allGames = newest(games)
  const season = allGames[0] && seasonOf(allGames[0].date)
  const sorted = allGames.filter(game => seasonOf(game.date) === season)
  const recent = sorted.slice(0, 5).reverse()
  const [excludeTournaments, setExcludeTournaments] = useState(false)
  const districtGames = sorted.filter(game => game.label === 'district')
  const hasTournamentGames = sorted.some(game => game.label === 'tournament')
  const recordGames = excludeTournaments ? sorted.filter(game => game.label !== 'tournament') : sorted
  const peak = Math.max(25, ...recent.map(game => game.pts))
  const scoringLine = curvePath(recent.map(game => game.pts),
    index => (index + 0.5) * 100 / recent.length, points => 169 * (1 - points / peak))
  const player = profile?.name.trim().split(/\s+/)
  const showPortrait = player?.[0].toLowerCase() === 'rhyder' && profile?.number.trim() === '24'
  return <>
    <section className={showPortrait ? 'hero hero-with-portrait' : 'hero'}>
      <Court />
      <div className="hero-content">
        <span className="season"><span/> {profile?.season ?? 'Player profile'}</span>
        <h1>{player?.[0] ?? 'Basketball'}<br/><em>{player?.slice(1).join(' ') || (player ? '' : 'Tracker')}</em></h1>
        {profile && <p>{profile.team}<span className="hero-dot">·</span>{profile.position}</p>}
      </div>
      {showPortrait && <img className="hero-portrait" src={rhyderJumper} alt="Rhyder, wearing No. 24, rising for a three-point jump shot" width="675" height="900" />}
      {profile && <div className="jersey" aria-label={'Jersey number ' + profile.number}><span>NO.</span>{profile.number}</div>}
    </section>
    <section className="season-section" aria-labelledby="season-title">
      <header className="section-head"><h2 id="season-title">{season ? season + " at a glance" : "Season at a glance"}</h2><span>{sorted.length} {sorted.length === 1 ? 'game' : 'games'} published</span></header>
      <div className="metrics">
        {(['pts', 'reb', 'ast'] as const).map((stat, index) => <a href={'#stats-explorer?metric=' + stat} className={'metric stat-link ' + (index === 0 ? 'featured' : '')} key={stat}>
          <span>{['Points per game', 'Rebounds per game', 'Assists per game'][index]}</span>
          <strong>{sorted.length ? (sorted.reduce((total, game) => total + game[stat], 0) / sorted.length).toFixed(1) : '—'}</strong>
          <small>{stat.toUpperCase()} / GAME</small>
        </a>)}
        <div className="metric">
          <span>{excludeTournaments && hasTournamentGames ? 'Regular-season record' : 'Team record'}</span>
          <strong>{teamRecord(recordGames)}</strong>
          <small>W / L{recordGames.some(game => game.us === game.them) && ' / T'}</small>
          {districtGames.length > 0 && <span>District record {teamRecord(districtGames)}</span>}
          {hasTournamentGames && <label className="record-option">
            <input type="checkbox" checked={excludeTournaments} onChange={event => setExcludeTournaments(event.target.checked)} />
            Exclude tournament games
          </label>}
        </div>
      </div>
    </section>
    <div className="public-grid">
      <GameLog games={allGames} profile={profile} clips={highlights} />
      <section className="panel trend" aria-labelledby="trend-title">
        <header className="panel-head"><div><h2 id="trend-title">Scoring trend</h2><p>Points over the last {recent.length || 5} games</p></div><a className="all-stats-link" href="#stats-explorer">All Stats</a></header>
        {recent.length ? <>
          <div className="chart">
            <div className="chart-scale" aria-hidden="true"><span>{peak}</span><span>{Math.round(peak / 2)}</span><span>0</span></div>
            <div className="bars">{recent.map((game, index) =>
              <div className="bar-column" key={game.id} aria-label={gameDate(game.date) + ', ' + game.pts + ' points'}>
                <div className={'bar ' + (index === recent.length - 1 ? 'latest' : '')} style={{ height: Math.max(1, game.pts / peak * 100) + '%' }}><span>{game.pts}</span></div>
                <small>{gameDate(game.date)}</small>
              </div>
            )}</div>
            {recent.length > 1 && <svg className="scoring-line" viewBox="0 0 100 169" preserveAspectRatio="none" aria-hidden="true">
              <path d={scoringLine} fill="none" stroke="currentColor" strokeWidth="2" vectorEffect="non-scaling-stroke" />
            </svg>}
          </div>
          <div className="trend-foot"><span className="trend-dot"/> Most recent game</div>
        </> : <p className="empty">A scoring trend will appear after the first published game.</p>}
      </section>
    </div>
  </>
}
