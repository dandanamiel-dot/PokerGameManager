import { useEffect, useMemo, useState } from 'react'
import { CURRENCIES, type GameRoom, type PokerGroup, type SharedGame } from '../core/models'
import { money, parseAmount, pluralize, signedMoney } from '../core/money'
import { cashOutOf, groupRoster, leaderboard, profitLoss, totalBuyIn, totalPot } from '../core/sharedGame'
import {
  deleteGroup,
  deleteSharedGame,
  leaveGroup,
  removeMember,
  renameMe,
  uid,
  updateGroupSettings,
  watchGroup,
  watchGroupGames,
  watchGroupRooms,
} from '../services/store'
import {
  Avatar,
  ErrorNote,
  Link,
  Modal,
  Spinner,
  Toast,
  formatCode,
  formatDate,
  formatTime,
  friendlyError,
  inviteUrl,
  navigate,
  shareOrCopy,
  timeAgo,
  useAsync,
} from './common'
import { Brand } from './Home'
import { NewGameModal } from './NewGame'

type Tab = 'live' | 'history' | 'leaderboard' | 'members'

export function GroupPage({ groupId }: { groupId: string }) {
  const [group, setGroup] = useState<PokerGroup | null | undefined>(undefined)
  const [error, setError] = useState<string | null>(null)
  const [rooms, setRooms] = useState<GameRoom[]>([])
  const [games, setGames] = useState<SharedGame[] | null>(null)
  const [tab, setTab] = useState<Tab>('live')
  const [newGame, setNewGame] = useState(false)
  const [settings, setSettings] = useState(false)
  const [openGame, setOpenGame] = useState<SharedGame | null>(null)
  const [toast, setToast] = useState<string | null>(null)
  const me = uid()!
  const isMember = !!group?.memberIds.includes(me)

  useEffect(() => watchGroup(groupId, setGroup, (e) => setError(friendlyError(e))), [groupId])
  useEffect(() => {
    if (!isMember) return
    const a = watchGroupRooms(groupId, setRooms)
    const b = watchGroupGames(groupId, setGames, (e) => setError(friendlyError(e)))
    return () => {
      a()
      b()
    }
  }, [groupId, isMember])

  const roster = useMemo(() => groupRoster(group?.memberNames ?? {}, games ?? []), [group, games])

  if (group === undefined && !error) return <Spinner label="Loading group…" />
  if (group === null || (group && !isMember)) {
    return (
      <div className="page narrow">
        <header className="topbar">
          <Brand />
        </header>
        <div className="card">
          <h2>{group === null ? 'This group no longer exists' : `You're not in "${group?.name}"`}</h2>
          <p className="muted">
            {group === null ? 'The host deleted it.' : 'You left or were removed. Ask the host for the code to join again.'}
          </p>
          {group && (
            <button className="btn primary" onClick={() => navigate(`/join/${group.groupId}`)}>
              Join again
            </button>
          )}
          <Link to="/" className="btn ghost">
            Back to home
          </Link>
        </div>
      </div>
    )
  }
  if (!group) return <ErrorNote error={error} />

  const symbol = group.currencySymbol
  const isCreator = group.createdBy === me

  return (
    <div className="page">
      <header className="topbar">
        <Brand small />
        <Link to="/" className="btn ghost small">
          ‹ Groups
        </Link>
      </header>

      <section className="group-head">
        <div>
          <h1>{group.name}</h1>
          <p className="muted">
            {pluralize(group.memberIds.length, 'member')} · {group.currency} ({symbol})
            {group.defaultBuyIn ? ` · buy-in ${money(group.defaultBuyIn, symbol)}` : ''}
          </p>
        </div>
        <div className="head-actions">
          <button
            className="code-pill"
            title="Copy invite"
            onClick={async () => {
              const how = await shareOrCopy(`Join my poker group "${group.name}" on All-In Poker. Code: ${group.groupId}`, inviteUrl(group.groupId))
              setToast(how === 'copied' ? 'Invite copied' : null)
            }}
          >
            <span className="muted small">Group code</span>
            <b>{group.groupId}</b>
            <span className="small">Invite ↗</span>
          </button>
          {isCreator && (
            <button className="icon-btn" onClick={() => setSettings(true)} aria-label="Group settings" title="Group settings">
              ⚙
            </button>
          )}
        </div>
      </section>

      <nav className="tabs" role="tablist">
        {(['live', 'history', 'leaderboard', 'members'] as Tab[]).map((t) => (
          <button key={t} role="tab" aria-selected={tab === t} className={tab === t ? 'on' : ''} onClick={() => setTab(t)}>
            {t === 'live' ? `Live${rooms.length ? ` (${rooms.length})` : ''}` : t[0].toUpperCase() + t.slice(1)}
          </button>
        ))}
      </nav>

      <ErrorNote error={error} />

      {tab === 'live' && (
        <section>
          {rooms.length === 0 && (
            <div className="empty card">
              <p>No game is running in this group.</p>
              <p className="muted">Games started here, on the web or the iPhone app, show up for every member.</p>
            </div>
          )}
          <div className="list">
            {rooms.map((r) => (
              <Link key={r.roomCode} to={`/game/${r.roomCode}`} className="row card glow">
                <span className="dot live" />
                <span className="grow">
                  <b>{r.gameName || `Game ${formatCode(r.roomCode)}`}</b>
                  <span className="muted small">
                    Hosted by {r.adminNames?.[r.hostId] ?? group.memberNames[r.hostId] ?? 'someone'} ·{' '}
                    {pluralize(r.players.length, 'player')} · pot {money(r.totalPot, r.currencySymbol ?? symbol)} · started{' '}
                    {formatTime(r.createdAt)}
                  </span>
                </span>
                <span className="btn small">Open</span>
              </Link>
            ))}
          </div>
          <button className="btn primary wide big" onClick={() => setNewGame(true)}>
            Start a new game
          </button>
        </section>
      )}

      {tab === 'history' && (
        <section>
          {games === null && <div className="skeleton" />}
          {games?.length === 0 && (
            <div className="empty card">
              <p>No finished games yet.</p>
              <p className="muted">Finished games are saved here for the whole group.</p>
            </div>
          )}
          <div className="list">
            {games?.map((g) => {
              const winner = [...g.players].sort((a, b) => profitLoss(g, b.id) - profitLoss(g, a.id))[0]
              return (
                <button key={g.id} className="row card" onClick={() => setOpenGame(g)}>
                  <span className="date-badge">
                    <b>{g.createdAt.getDate()}</b>
                    <span>{g.createdAt.toLocaleDateString(undefined, { month: 'short' })}</span>
                  </span>
                  <span className="grow">
                    <b>{formatDate(g.createdAt)}</b>
                    <span className="muted small">
                      {pluralize(g.players.length, 'player')} · pot {money(totalPot(g), symbol)}
                      {winner && profitLoss(g, winner.id) > 0 ? ` · top: ${winner.name} ${signedMoney(profitLoss(g, winner.id), symbol)}` : ''}
                    </span>
                  </span>
                  <span className="chev">›</span>
                </button>
              )
            })}
          </div>
        </section>
      )}

      {tab === 'leaderboard' && <Leaderboard games={games ?? []} symbol={symbol} />}

      {tab === 'members' && <Members group={group} onToast={setToast} />}

      {newGame && <NewGameModal group={group} roster={roster} onClose={() => setNewGame(false)} />}
      {settings && <SettingsModal group={group} onClose={() => setSettings(false)} />}
      {openGame && (
        <HistoryGameModal
          game={openGame}
          symbol={symbol}
          canDelete={openGame.createdBy === me || isCreator}
          onClose={() => setOpenGame(null)}
        />
      )}
      <Toast message={toast} onDone={() => setToast(null)} />
    </div>
  )
}

function Leaderboard({ games, symbol }: { games: SharedGame[]; symbol: string }) {
  const rows = leaderboard(games)
  if (!rows.length)
    return (
      <div className="empty card">
        <p>The leaderboard fills in after your first finished game.</p>
      </div>
    )
  return (
    <section className="card table-card">
      <table className="table">
        <thead>
          <tr>
            <th>#</th>
            <th>Player</th>
            <th className="num">Games</th>
            <th className="num">Best</th>
            <th className="num">Net</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((r, i) => (
            <tr key={r.name}>
              <td className="muted">{i + 1}</td>
              <td>
                <span className="cell-player">
                  <Avatar name={r.name} size={26} /> {r.name}
                </span>
              </td>
              <td className="num">{r.games}</td>
              <td className="num">{signedMoney(r.best, symbol)}</td>
              <td className={`num ${r.net > 0.005 ? 'profit' : r.net < -0.005 ? 'loss' : ''}`}>
                <b>{signedMoney(r.net, symbol)}</b>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </section>
  )
}

function Members({ group, onToast }: { group: PokerGroup; onToast: (m: string) => void }) {
  const me = uid()!
  const isCreator = group.createdBy === me
  const [renaming, setRenaming] = useState(false)
  const [confirmLeave, setConfirmLeave] = useState(false)
  const action = useAsync()
  const members = [...group.memberIds].sort((a, b) => (group.memberNames[a] ?? '').localeCompare(group.memberNames[b] ?? ''))
  return (
    <section>
      <div className="list">
        {members.map((id) => (
          <div key={id} className="row card">
            <Avatar name={group.memberNames[id] ?? '?'} />
            <span className="grow">
              <b>{group.memberNames[id] || 'Unnamed player'}</b>
              <span className="muted small">
                {id === group.createdBy ? 'Host' : 'Member'}
                {id === me ? ' · you' : ''}
              </span>
            </span>
            {id === me && (
              <button className="btn small ghost" onClick={() => setRenaming(true)}>
                Rename
              </button>
            )}
            {isCreator && id !== me && (
              <button
                className="btn small danger-ghost"
                onClick={() =>
                  confirm(`Remove ${group.memberNames[id] ?? 'this member'} from the group?`) &&
                  action.run(() => removeMember(group.groupId, id)).then(() => onToast('Member removed'))
                }
              >
                Remove
              </button>
            )}
          </div>
        ))}
      </div>
      <ErrorNote error={action.error} />
      {!isCreator && (
        <button className="btn danger-ghost wide" onClick={() => setConfirmLeave(true)}>
          Leave group
        </button>
      )}
      {renaming && (
        <NameModal
          initial={group.memberNames[me] ?? ''}
          onClose={() => setRenaming(false)}
          onSave={async (n) => {
            await renameMe(group.groupId, n)
            setRenaming(false)
          }}
        />
      )}
      {confirmLeave && (
        <Modal title="Leave group?" onClose={() => setConfirmLeave(false)}>
          <p>You'll stop seeing "{group.name}" and its games. You can rejoin with the code {group.groupId}.</p>
          <ErrorNote error={action.error} />
          <button
            className="btn danger wide"
            disabled={action.busy}
            onClick={async () => {
              await action.run(() => leaveGroup(group.groupId))
              navigate('/')
            }}
          >
            Leave
          </button>
        </Modal>
      )}
    </section>
  )
}

function NameModal({ initial, onClose, onSave }: { initial: string; onClose: () => void; onSave: (n: string) => Promise<void> }) {
  const [name, setName] = useState(initial)
  const { busy, error, run } = useAsync()
  return (
    <Modal title="Your name in this group" onClose={onClose}>
      <form
        onSubmit={(e) => {
          e.preventDefault()
          if (name.trim()) run(() => onSave(name))
        }}
      >
        <label className="field">
          <span>Name</span>
          <input autoFocus value={name} maxLength={40} onChange={(e) => setName(e.target.value)} />
        </label>
        <ErrorNote error={error} />
        <button className="btn primary wide" disabled={busy || !name.trim()}>
          Save
        </button>
      </form>
    </Modal>
  )
}

function SettingsModal({ group, onClose }: { group: PokerGroup; onClose: () => void }) {
  const [name, setName] = useState(group.name)
  const [currency, setCurrency] = useState(group.currency)
  const [buyIn, setBuyIn] = useState(group.defaultBuyIn ? String(group.defaultBuyIn) : '')
  const [confirmDelete, setConfirmDelete] = useState('')
  const save = useAsync()
  const del = useAsync()
  return (
    <Modal title="Group settings" onClose={onClose}>
      <form
        onSubmit={async (e) => {
          e.preventDefault()
          const amount = buyIn ? parseAmount(buyIn) : null
          const ok = await save.run(() =>
            updateGroupSettings(group, { name, currency, defaultBuyIn: amount && amount > 0 ? amount : undefined }).then(() => true),
          )
          if (ok) onClose()
        }}
      >
        <label className="field">
          <span>Group name</span>
          <input value={name} maxLength={40} onChange={(e) => setName(e.target.value)} />
        </label>
        <div className="field-row">
          <label className="field">
            <span>Currency</span>
            <select value={currency} onChange={(e) => setCurrency(e.target.value)}>
              {CURRENCIES.map((c) => (
                <option key={c.code} value={c.code}>
                  {c.code} ({c.symbol})
                </option>
              ))}
            </select>
          </label>
          <label className="field">
            <span>Default buy-in</span>
            <input inputMode="decimal" value={buyIn} onChange={(e) => setBuyIn(e.target.value)} placeholder="None" />
          </label>
        </div>
        <ErrorNote error={save.error} />
        <button className="btn primary wide" disabled={save.busy || !name.trim()}>
          Save
        </button>
      </form>
      <hr />
      <div className="danger-zone">
        <b>Delete group</b>
        <p className="muted small">Deletes the group and its shared history for every member. Type the group code {group.groupId} to confirm.</p>
        <div className="inline-add">
          <input value={confirmDelete} onChange={(e) => setConfirmDelete(e.target.value.toUpperCase())} placeholder={group.groupId} />
          <button
            className="btn danger"
            disabled={confirmDelete !== group.groupId || del.busy}
            onClick={async () => {
              await del.run(() => deleteGroup(group.groupId))
              navigate('/')
            }}
          >
            Delete
          </button>
        </div>
        <ErrorNote error={del.error} />
      </div>
    </Modal>
  )
}

function HistoryGameModal({ game, symbol, canDelete, onClose }: { game: SharedGame; symbol: string; canDelete: boolean; onClose: () => void }) {
  const del = useAsync()
  const players = [...game.players].sort((a, b) => profitLoss(game, b.id) - profitLoss(game, a.id))
  return (
    <Modal title={formatDate(game.createdAt)} onClose={onClose}>
      <p className="muted">
        {formatTime(game.createdAt)}
        {game.endedAt ? ` – ${formatTime(game.endedAt)}` : ''} · pot {money(totalPot(game), symbol)}
        {game.roomCode ? ` · game ${formatCode(game.roomCode)}` : ''}
      </p>
      <div className="list">
        {players.map((p) => {
          const pl = profitLoss(game, p.id)
          const out = cashOutOf(game, p.id)
          return (
            <div key={p.id} className="row card flat">
              <Avatar name={p.name} />
              <span className="grow">
                <b>{p.name}</b>
                <span className="muted small">
                  In {money(totalBuyIn(game, p.id), symbol)} · out {out === undefined ? '—' : money(out, symbol)}
                </span>
              </span>
              <b className={pl > 0.005 ? 'profit' : pl < -0.005 ? 'loss' : ''}>{signedMoney(pl, symbol)}</b>
            </div>
          )
        })}
      </div>
      {game.notes && <p className="notes">{game.notes}</p>}
      <p className="muted small">Updated {timeAgo(game.updatedAt)}</p>
      <ErrorNote error={del.error} />
      {canDelete && (
        <button
          className="btn danger-ghost wide"
          disabled={del.busy}
          onClick={async () => {
            if (!confirm('Delete this game from the group history for everyone?')) return
            const ok = await del.run(() => deleteSharedGame(game.groupId, game.id).then(() => true))
            if (ok) onClose()
          }}
        >
          Delete game
        </button>
      )}
    </Modal>
  )
}
