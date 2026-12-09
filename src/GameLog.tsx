import { useState } from 'react'
import GameSummary from './GameSummary'
import { usePublicHighlights, type Highlight } from './GameClips'
import { gameLabelText, gameResult, type Profile, type PublicGame } from './model'

const columns = [
  ['date', 'Date'], ['opponent', 'Opponent'], ['venue', 'Venue'], ['label', 'Game label'], ['result', 'Result'],
  ['pts', 'PTS'], ['reb', 'REB'], ['ast', 'AST'], ['stl', 'STL'], ['blk', 'BLK'],
] as const
type Column = typeof columns[number][0]

export default function GameLog({ games, profile }: { games: PublicGame[]; profile: Profile | null }) {
  const [sort, setSort] = useState<{ column: Column; ascending: boolean }>({ column: 'date', ascending: false })
  const [selectedId, setSelectedId] = useState<string>()
  const { clips, failed } = usePublicHighlights()
  const byGame = new Map<string, Highlight[]>()
  for (const clip of clips) {
    const list = byGame.get(clip.game_id) ?? []
    list.push(clip)
    byGame.set(clip.game_id, list)
  }
  const rows = [...games].sort((a, b) => {
    const column = sort.column
    // Missing context stays at the end in either sort direction.
    if ((column === 'venue' || column === 'label') && Boolean(a[column]) !== Boolean(b[column])) return a[column] ? -1 : 1
    const left = column === 'result' ? gameResult(a) : a[column] ?? ''
    const right = column === 'result' ? gameResult(b) : b[column] ?? ''
    const order = typeof left === 'number' && typeof right === 'number' ? left - right : String(left).localeCompare(String(right))
    return (sort.ascending ? order : -order) || b.date.localeCompare(a.date) || a.id.localeCompare(b.id)
  })
  const selected = games.find(game => game.id === selectedId)
  return <section id="game-log" className="panel game-log" aria-labelledby="log-title">
    <header className="panel-head"><div><h2 id="log-title">Game log</h2><p>Select a game for its box score or a column to sort</p></div></header>
    {failed && <p className="empty" role="status">Game highlights couldn’t load. Try refreshing the page.</p>}
    {rows.length ? <div className="table-scroll" tabIndex={0} role="region" aria-label="Sortable game log">
      <table className="game-table sortable-log">
        <thead><tr>{columns.map(([column, label]) => <th key={column} scope="col" aria-sort={sort.column === column ? sort.ascending ? 'ascending' : 'descending' : undefined}>
          <button type="button" onClick={() => setSort({ column, ascending: sort.column === column ? !sort.ascending : ['date', 'pts', 'reb', 'ast', 'stl', 'blk'].includes(column) ? false : true })}>
            {label} <span aria-hidden="true">{sort.column === column ? sort.ascending ? '↑' : '↓' : '↕'}</span>
          </button>
        </th>)}</tr></thead>
        <tbody>{rows.map(game => <tr key={game.id} className="game-log-row" onClick={() => setSelectedId(game.id)}>
          <td><time dateTime={game.date}>{game.date}</time></td>
          <th scope="row"><button type="button" className="game-summary-toggle" aria-haspopup="dialog"
            aria-label={'Box score against ' + game.opponent + ' on ' + game.date}
            onClick={event => {
              event.stopPropagation()
              setSelectedId(game.id)
            }}>{game.opponent}</button>
            {byGame.has(game.id) && <small>Highlights available</small>}
          </th>
          <td>{game.venue || 'Unspecified'}</td>
          <td>{gameLabelText(game.label)}</td>
          <td><span className={'result ' + gameResult(game)}>{gameResult(game)}</span> <span className="score">{game.us}–{game.them}</span></td>
          <td className="points">{game.pts}</td><td>{game.reb}</td><td>{game.ast}</td><td>{game.stl}</td><td>{game.blk}</td>
        </tr>)}</tbody>
      </table>
    </div> : <p className="empty">Published games will appear here.</p>}
    {selected && <GameSummary game={selected} profile={profile} highlights={byGame.get(selected.id)} onClose={() => setSelectedId(undefined)} />}
  </section>
}
