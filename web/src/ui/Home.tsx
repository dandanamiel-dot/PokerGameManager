import { useEffect, useState } from 'react'
import { parseJoinCode } from '../core/joinCode'
import { CURRENCIES, type GameRoom, type PokerGroup, isActive } from '../core/models'
import { money, parseAmount, pluralize } from '../core/money'
import {
  createGroup,
  forgetRoom,
  getRoom,
  recentRooms,
  saveName,
  savedName,
  watchMyGroups,
} from '../services/store'
import { APP_STORE_URL, ErrorNote, Link, Modal, formatCode, friendlyError, navigate, timeAgo, useAsync } from './common'
import { NewGameModal } from './NewGame'

export function Brand({ small }: { small?: boolean }) {
  return (
    <Link to="/" className={`brand ${small ? 'small' : ''}`}>
      <span className="chip-logo" aria-hidden />
      <span>
        All-In <b>Poker</b>
      </span>
    </Link>
  )
}

export function NameSetup({ onDone }: { onDone: (name: string) => void }) {
  const [name, setName] = useState('')
  return (
    <div className="welcome">
      <Brand />
      <h1>Your home game, on any device.</h1>
      <p className="muted">
        Join groups and live games from your browser. Players on the iPhone app and on the web play at the same table.
      </p>
      <form
        className="card"
        onSubmit={(e) => {
          e.preventDefault()
          if (!name.trim()) return
          saveName(name)
          onDone(name.trim())
        }}
      >
        <label className="field">
          <span>What should other players call you?</span>
          <input autoFocus value={name} maxLength={40} onChange={(e) => setName(e.target.value)} placeholder="Your name" />
        </label>
        <button className="btn primary wide" disabled={!name.trim()}>
          Continue
        </button>
      </form>
    </div>
  )
}

export function JoinBox({ autoFocus }: { autoFocus?: boolean }) {
  const [text, setText] = useState('')
  const [error, setError] = useState<string | null>(null)
  function submit() {
    const code = parseJoinCode(text)
    if (!code) {
      setError('Enter a 6-digit game code or a 6-character group code.')
      return
    }
    navigate(`/join/${code.code}`)
  }
  return (
    <form
      className="join-box"
      onSubmit={(e) => {
        e.preventDefault()
        submit()
      }}
    >
      <input
        autoFocus={autoFocus}
        value={text}
        onChange={(e) => {
          setText(e.target.value)
          setError(null)
        }}
        placeholder="Game code, group code or invite link"
        aria-label="Code or invite link"
        autoCapitalize="characters"
        autoComplete="off"
        spellCheck={false}
      />
      <button className="btn primary">Join</button>
      <ErrorNote error={error} />
    </form>
  )
}

export function Home({ name, onRename }: { name: string; onRename: (n: string) => void }) {
  const [groups, setGroups] = useState<PokerGroup[] | null>(null)
  const [groupsError, setGroupsError] = useState<string | null>(null)
  const [creating, setCreating] = useState(false)
  const [quickGame, setQuickGame] = useState(false)
  const [renaming, setRenaming] = useState(false)
  const [recent, setRecent] = useState<GameRoom[]>([])

  useEffect(() => watchMyGroups(setGroups, (e) => setGroupsError(friendlyError(e))), [])
  useEffect(() => {
    let alive = true
    Promise.all(recentRooms().map((c) => getRoom(c).catch(() => null))).then((rooms) => {
      if (!alive) return
      const found = rooms.filter((r): r is GameRoom => !!r)
      recentRooms().forEach((c) => !found.some((r) => r.roomCode === c) && forgetRoom(c))
      setRecent(found.filter((r) => !r.groupId))
    })
    return () => void (alive = false)
  }, [])

  return (
    <div className="page">
      <header className="topbar">
        <Brand />
        <button className="chip-btn" onClick={() => setRenaming(true)} title="Change your name">
          {name}
        </button>
      </header>

      <section className="hero card glow">
        <h1>Join a game</h1>
        <p className="muted">Paste a code or invite link from the iPhone app or the web.</p>
        <JoinBox />
      </section>

      <section>
        <div className="section-head">
          <h2>Your groups</h2>
          <button className="btn ghost" onClick={() => setCreating(true)}>
            + New group
          </button>
        </div>
        <ErrorNote error={groupsError} />
        {groups === null && !groupsError && <div className="skeleton" />}
        {groups?.length === 0 && (
          <div className="empty card">
            <p>No groups yet.</p>
            <p className="muted">A group keeps your regular players, shared history and leaderboard. Join one with its code, or start your own.</p>
          </div>
        )}
        <div className="list">
          {groups?.map((g) => (
            <Link key={g.groupId} to={`/g/${g.groupId}`} className="row card">
              <span className="group-badge">{g.currencySymbol}</span>
              <span className="grow">
                <b>{g.name}</b>
                <span className="muted small">
                  {pluralize(g.memberIds.length, 'member')} · code {g.groupId}
                </span>
              </span>
              <span className="chev">›</span>
            </Link>
          ))}
        </div>
      </section>

      <section>
        <div className="section-head">
          <h2>Quick game</h2>
        </div>
        <div className="card row">
          <span className="grow">
            <b>Play without a group</b>
            <span className="muted small">Start a live game and share its 6-digit code.</span>
          </span>
          <button className="btn" onClick={() => setQuickGame(true)}>
            Start
          </button>
        </div>
        {recent.length > 0 && (
          <div className="list" style={{ marginTop: 10 }}>
            {recent.map((r) => (
              <Link key={r.roomCode} to={`/game/${r.roomCode}`} className="row card">
                <span className={`dot ${isActive(r) ? 'live' : ''}`} />
                <span className="grow">
                  <b>{r.gameName || `Game ${formatCode(r.roomCode)}`}</b>
                  <span className="muted small">
                    {isActive(r) ? 'Live' : 'Ended'} · {pluralize(r.players.length, 'player')} · pot{' '}
                    {money(r.totalPot, r.currencySymbol ?? '₪')} · {timeAgo(r.updatedAt ?? r.createdAt)}
                  </span>
                </span>
                <span className="chev">›</span>
              </Link>
            ))}
          </div>
        )}
      </section>

      <footer className="footer muted small">
        Also on iPhone: <a href={APP_STORE_URL}>All-In Poker Manager on the App Store</a>. Your web account lives in this
        browser; if you clear it, rejoin your groups with their codes.
      </footer>

      {creating && <CreateGroupModal name={name} onClose={() => setCreating(false)} />}
      {quickGame && <NewGameModal onClose={() => setQuickGame(false)} />}
      {renaming && (
        <RenameModal
          onClose={() => setRenaming(false)}
          onSave={(n) => {
            saveName(n)
            onRename(n)
            setRenaming(false)
          }}
        />
      )}
    </div>
  )
}

function RenameModal({ onClose, onSave }: { onClose: () => void; onSave: (n: string) => void }) {
  const [name, setName] = useState(savedName())
  return (
    <Modal title="Your name" onClose={onClose}>
      <form
        onSubmit={(e) => {
          e.preventDefault()
          if (name.trim()) onSave(name.trim())
        }}
      >
        <label className="field">
          <span>Shown in new games and groups you join. Each group keeps the name you joined it with; change it in the group's Members tab.</span>
          <input autoFocus value={name} maxLength={40} onChange={(e) => setName(e.target.value)} />
        </label>
        <button className="btn primary wide" disabled={!name.trim()}>
          Save
        </button>
      </form>
    </Modal>
  )
}

function CreateGroupModal({ name, onClose }: { name: string; onClose: () => void }) {
  const [groupName, setGroupName] = useState('')
  const [currency, setCurrency] = useState('ILS')
  const [buyIn, setBuyIn] = useState('')
  const { busy, error, run } = useAsync()
  return (
    <Modal title="New group" onClose={onClose}>
      <form
        onSubmit={async (e) => {
          e.preventDefault()
          const amount = buyIn ? parseAmount(buyIn) : undefined
          const group = await run(() => createGroup(groupName, name, currency, amount && amount > 0 ? amount : undefined))
          if (group) navigate(`/g/${group.groupId}`)
        }}
      >
        <label className="field">
          <span>Group name</span>
          <input autoFocus value={groupName} maxLength={40} onChange={(e) => setGroupName(e.target.value)} placeholder="Thursday night poker" />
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
            <span>Default buy-in (optional)</span>
            <input inputMode="decimal" value={buyIn} onChange={(e) => setBuyIn(e.target.value)} placeholder="100" />
          </label>
        </div>
        <ErrorNote error={error} />
        <button className="btn primary wide" disabled={busy || !groupName.trim()}>
          {busy ? 'Creating…' : 'Create group'}
        </button>
      </form>
    </Modal>
  )
}
