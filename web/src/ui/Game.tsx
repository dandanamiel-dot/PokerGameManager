import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import {
  type GameRoom,
  type PlayerSnapshot,
  type PokerGroup,
  type SharedGame,
  type ViewerPresence,
  DEFAULT_AVATAR,
  allAdminIds,
  isActive,
  isAdmin,
  supportsSharedControl,
  uuid,
  viewerIsActive,
} from '../core/models'
import { money, parseAmount, pluralize, signedMoney } from '../core/money'
import type { RoomAction } from '../core/reducer'
import { groupRoster } from '../core/sharedGame'
import {
  displayName,
  forgetRoom,
  leavePresence,
  perform,
  rememberRoom,
  saveRoomToHistory,
  startPresence,
  uid,
  watchGroup,
  watchGroupGames,
  watchRoom,
} from '../services/store'
import {
  APP_STORE_URL,
  Avatar,
  ErrorNote,
  Link,
  Modal,
  Spinner,
  Toast,
  formatCode,
  formatTime,
  friendlyError,
  inviteUrl,
  navigate,
  shareOrCopy,
  useAsync,
} from './common'
import { Brand } from './Home'

export function GamePage({ code }: { code: string }) {
  const [room, setRoom] = useState<GameRoom | null | undefined>(undefined)
  const [live, setLive] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [group, setGroup] = useState<PokerGroup | null>(null)
  const [games, setGames] = useState<SharedGame[]>([])
  const [viewers, setViewers] = useState<ViewerPresence[]>([])
  const [sheet, setSheet] = useState<
    | { kind: 'player'; player: PlayerSnapshot }
    | { kind: 'add' }
    | { kind: 'end' }
    | { kind: 'people' }
    | null
  >(null)
  const [toast, setToast] = useState<string | null>(null)
  const [showTimeline, setShowTimeline] = useState(false)
  const me = uid()!
  const groupRef = useRef<PokerGroup | null>(null)
  groupRef.current = group

  useEffect(() => {
    rememberRoom(code)
    return watchRoom(
      code,
      (r, isLive) => {
        setRoom(r)
        setLive(isLive)
      },
      (e) => setError(friendlyError(e)),
    )
  }, [code])

  const groupId = room?.groupId
  useEffect(() => {
    if (!groupId) return
    const a = watchGroup(groupId, (g) => setGroup(g && g.memberIds.includes(me) ? g : null))
    return a
  }, [groupId, me])
  const inGroup = !!group
  useEffect(() => {
    if (!groupId || !inGroup) return
    return watchGroupGames(groupId, setGames, () => undefined)
  }, [groupId, inGroup])

  // Presence: you show up in the host's "who's watching" list
  const roomExists = !!room
  useEffect(() => {
    if (!roomExists) return
    const stop = startPresence(code, () => displayName(groupRef.current), setViewers)
    return () => stop()
  }, [code, roomExists])

  // A finished group game goes into the group's shared history (like the
  // iPhone's RoomHistoryImporter); an existing copy is left alone.
  const status = room?.status
  useEffect(() => {
    if (room && inGroup && status === 'completed') saveRoomToHistory(room, false).catch(() => undefined)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [status, inGroup])

  const admin = !!room && isAdmin(room, me)
  const canControl = admin && !!room && supportsSharedControl(room)
  const symbol = room?.currencySymbol ?? group?.currencySymbol ?? '₪'
  const actor = displayName(group)

  const act = useCallback(
    async (action: RoomAction) => {
      const updated = await perform(code, action, actor)
      if (action.type === 'endGame') await saveRoomToHistory(updated, true).catch(() => undefined)
      return updated
    },
    [code, actor],
  )

  const roster = useMemo(() => groupRoster(group?.memberNames ?? {}, games), [group, games])

  if (room === undefined && !error) return <Spinner label="Opening game…" />
  if (!room)
    return (
      <div className="page narrow">
        <header className="topbar">
          <Brand />
        </header>
        <div className="card">
          <h2>This game room was closed</h2>
          <ErrorNote error={error} />
          <Link
            to="/"
            className="btn primary"
          >
            Back to home
          </Link>
        </div>
      </div>
    )

  const active = isActive(room)
  const players = [...room.players].sort((a, b) =>
    active ? a.name.localeCompare(b.name) : b.profitLoss - a.profitLoss,
  )
  const atTable = room.players.filter((p) => p.cashOut === undefined)
  const cashedOut = room.players.reduce((s, p) => s + (p.cashOut ?? 0), 0)
  const hostName = room.adminNames?.[room.hostId] ?? group?.memberNames[room.hostId] ?? 'Host'
  const activeViewers = viewers.filter((v) => viewerIsActive(v, new Date()))

  return (
    <div className="page game">
      <header className="topbar">
        <Brand small />
        {group ? (
          <Link to={`/g/${group.groupId}`} className="btn ghost small">
            ‹ {group.name}
          </Link>
        ) : (
          <Link to="/" className="btn ghost small">
            ‹ Home
          </Link>
        )}
      </header>

      <section className="game-head card glow">
        <div className="game-title">
          <div>
            <p className="eyebrow">
              <span className={`dot ${active ? 'live' : ''}`} /> {active ? 'Live game' : 'Game ended'}
              {!live && <span className="offline"> · reconnecting…</span>}
            </p>
            <h1>{room.gameName || `Game ${formatCode(room.roomCode)}`}</h1>
            <p className="muted small">
              Hosted by {hostName} · started {formatTime(room.createdAt)}
              {room.endedAt ? ` · ended ${formatTime(room.endedAt)}` : ''}
            </p>
          </div>
          <button
            className="code-pill"
            onClick={async () => {
              const how = await shareOrCopy(
                `Join my poker game on All-In Poker. Game code: ${formatCode(room.roomCode)}`,
                inviteUrl(room.roomCode),
              )
              if (how === 'copied') setToast('Invite copied')
            }}
          >
            <span className="muted small">Game code</span>
            <b>{formatCode(room.roomCode)}</b>
            <span className="small">Invite ↗</span>
          </button>
        </div>
        <div className="stats">
          <div>
            <span className="muted small">{active ? 'On the table' : 'Total pot'}</span>
            <b className="accent">{money(active ? room.totalPot : room.players.reduce((s, p) => s + p.totalBuyIn, 0), symbol)}</b>
          </div>
          <div>
            <span className="muted small">Players</span>
            <b>{active ? `${atTable.length}/${room.players.length}` : room.players.length}</b>
          </div>
          <div>
            <span className="muted small">Buy-ins</span>
            <b>{room.buyInTimeline.filter((e) => !e.isCashOut).length}</b>
          </div>
          <button className="people-btn" onClick={() => setSheet({ kind: 'people' })}>
            <span className="muted small">Watching</span>
            <b>{activeViewers.length}</b>
          </button>
        </div>
        {!admin && active && (
          <p className="role-note">You're watching. The host can make you an admin so you can record buy-ins too.</p>
        )}
        {admin && !supportsSharedControl(room) && (
          <p className="role-note">This game was started on an older app version, so it can only be watched here.</p>
        )}
      </section>

      {!active && room.settlement.length > 0 && (
        <section className="card">
          <h2>Who pays whom</h2>
          <div className="list">
            {room.settlement.map((s) => (
              <div key={s.id} className="row settle">
                <span className="grow">
                  <b>{s.from}</b> <span className="muted">pays</span> <b>{s.to}</b>
                </span>
                <b className="accent">{money(s.amount, symbol)}</b>
              </div>
            ))}
          </div>
        </section>
      )}
      {!active && room.settlement.length === 0 && room.players.length > 0 && (
        <section className="card">
          <p className="muted">Everyone broke even. Nobody owes anything.</p>
        </section>
      )}

      <section>
        <div className="section-head">
          <h2>{active ? 'Players' : 'Results'}</h2>
          {canControl && active && (
            <button className="btn ghost" onClick={() => setSheet({ kind: 'add' })}>
              + Player / buy-in
            </button>
          )}
        </div>
        {players.length === 0 && (
          <div className="empty card">
            <p>No players yet.</p>
          </div>
        )}
        <div className="list">
          {players.map((p) => {
            const out = p.cashOut !== undefined
            return (
              <button
                key={p.id}
                className={`row card player ${out && active ? 'dim' : ''}`}
                onClick={() => setSheet({ kind: 'player', player: p })}
              >
                <Avatar name={p.name} />
                <span className="grow">
                  <b>{p.name}</b>
                  <span className="muted small">
                    {money(p.totalBuyIn, symbol)} in · {pluralize(p.buyInCount, 'buy-in')}
                    {out ? ` · out ${money(p.cashOut!, symbol)}` : active ? ' · at the table' : ''}
                  </span>
                </span>
                {out || !active ? (
                  <b className={p.profitLoss > 0.005 ? 'profit' : p.profitLoss < -0.005 ? 'loss' : ''}>
                    {signedMoney(p.profitLoss, symbol)}
                  </b>
                ) : (
                  canControl && <span className="btn small">+ Buy-in</span>
                )}
              </button>
            )
          })}
        </div>
      </section>

      {canControl && (
        <section className="actions">
          {active ? (
            <button className="btn primary wide big" onClick={() => setSheet({ kind: 'end' })} disabled={room.players.length === 0}>
              End game & settle up
            </button>
          ) : (
            <ReopenButton act={act} onToast={setToast} />
          )}
        </section>
      )}

      <section>
        <button className="btn ghost wide" onClick={() => setShowTimeline(!showTimeline)}>
          {showTimeline ? 'Hide activity' : `Show activity (${room.buyInTimeline.length})`}
        </button>
        {showTimeline && (
          <div className="card timeline">
            {[...room.buyInTimeline].reverse().map((e) => (
              <div key={e.id} className="tl-row">
                <span className="muted small">{formatTime(e.timestamp)}</span>
                <span className="grow">
                  <b>{e.playerName}</b> {e.isCashOut ? 'cashed out' : 'bought in'}
                  {e.recordedBy ? <span className="muted small"> · by {e.recordedBy}</span> : null}
                </span>
                <b className={e.isCashOut ? 'loss' : 'profit'}>
                  {e.isCashOut ? '−' : '+'}
                  {money(e.amount, symbol)}
                </b>
              </div>
            ))}
          </div>
        )}
      </section>

      <footer className="footer muted small">
        {active && cashedOut > 0 ? `${money(cashedOut, symbol)} already cashed out. ` : ''}
        Playing with iPhone users? They see every change instantly in{' '}
        <a href={APP_STORE_URL}>All-In Poker Manager</a>.
        <br />
        <button
          className="link-btn"
          onClick={async () => {
            await leavePresence(code)
            forgetRoom(code)
            navigate(group ? `/g/${group.groupId}` : '/')
          }}
        >
          Leave this game
        </button>
      </footer>

      {sheet?.kind === 'player' && (
        <PlayerSheet
          room={room}
          player={room.players.find((p) => p.id === sheet.player.id) ?? sheet.player}
          symbol={symbol}
          canControl={canControl && active}
          defaultBuyIn={group?.defaultBuyIn}
          act={act}
          onClose={() => setSheet(null)}
          onToast={setToast}
        />
      )}
      {sheet?.kind === 'add' && (
        <AddPlayerSheet
          room={room}
          roster={roster}
          symbol={symbol}
          defaultBuyIn={group?.defaultBuyIn}
          act={act}
          onClose={() => setSheet(null)}
          onToast={setToast}
        />
      )}
      {sheet?.kind === 'end' && <EndGameSheet room={room} symbol={symbol} act={act} onClose={() => setSheet(null)} />}
      {sheet?.kind === 'people' && (
        <PeopleSheet room={room} viewers={activeViewers} act={act} onClose={() => setSheet(null)} onToast={setToast} />
      )}
      <Toast message={toast} onDone={() => setToast(null)} />
    </div>
  )
}

type Act = (a: RoomAction) => Promise<GameRoom>

/** The most common buy-in so far, else the group's default, else 100. */
function suggestedBuyIn(room: GameRoom, groupDefault?: number) {
  if (groupDefault) return groupDefault
  const counts = new Map<number, number>()
  for (const e of room.buyInTimeline) if (!e.isCashOut) counts.set(e.amount, (counts.get(e.amount) ?? 0) + 1)
  let best = 100
  let n = 0
  for (const [amount, c] of counts) if (c > n) [best, n] = [amount, c]
  return best
}

function AmountInput({ value, onChange, symbol, autoFocus }: { value: string; onChange: (v: string) => void; symbol: string; autoFocus?: boolean }) {
  return (
    <div className="amount-input">
      <span>{symbol}</span>
      <input autoFocus={autoFocus} inputMode="decimal" value={value} onChange={(e) => onChange(e.target.value)} />
    </div>
  )
}

function PlayerSheet({
  room, player, symbol, canControl, defaultBuyIn, act, onClose, onToast,
}: {
  room: GameRoom
  player: PlayerSnapshot
  symbol: string
  canControl: boolean
  defaultBuyIn?: number
  act: Act
  onClose: () => void
  onToast: (m: string) => void
}) {
  const suggestion = suggestedBuyIn(room, defaultBuyIn)
  const [amount, setAmount] = useState(String(suggestion))
  const [cashOut, setCashOut] = useState(player.cashOut !== undefined ? String(player.cashOut) : '')
  const buy = useAsync()
  const out = useAsync()
  const events = room.buyInTimeline.filter((e) => e.playerId === player.id)
  const onTable = player.cashOut === undefined

  return (
    <Modal title={player.name} onClose={onClose}>
      <div className="stats compact">
        <div>
          <span className="muted small">Bought in</span>
          <b>{money(player.totalBuyIn, symbol)}</b>
        </div>
        <div>
          <span className="muted small">Cashed out</span>
          <b>{player.cashOut === undefined ? '—' : money(player.cashOut, symbol)}</b>
        </div>
        <div>
          <span className="muted small">Result</span>
          <b className={player.profitLoss > 0.005 ? 'profit' : player.profitLoss < -0.005 ? 'loss' : ''}>
            {onTable && isActive(room) ? '—' : signedMoney(player.profitLoss, symbol)}
          </b>
        </div>
      </div>

      {canControl && (
        <>
          <form
            className="sheet-block"
            onSubmit={async (e) => {
              e.preventDefault()
              const value = parseAmount(amount)
              if (!value || value <= 0) return buy.setError('Enter a valid amount.')
              const ok = await buy.run(() =>
                act({ type: 'buyIn', eventId: uuid(), playerId: player.id, playerName: player.name, avatar: player.avatar || DEFAULT_AVATAR, amount: value }),
              )
              if (ok) {
                onToast(`${player.name} +${money(value, symbol)}`)
                onClose()
              }
            }}
          >
            <h3>{onTable ? 'Add buy-in' : 'Back at the table? Add a buy-in'}</h3>
            <div className="quick-amounts">
              {[suggestion / 2, suggestion, suggestion * 2].filter((v) => v > 0).map((v) => (
                <button type="button" key={v} className={`chip ${parseAmount(amount) === v ? 'on' : ''}`} onClick={() => setAmount(String(v))}>
                  {money(v, symbol)}
                </button>
              ))}
            </div>
            <div className="inline-add">
              <AmountInput value={amount} onChange={setAmount} symbol={symbol} />
              <button className="btn primary" disabled={buy.busy}>
                {buy.busy ? 'Saving…' : 'Add buy-in'}
              </button>
            </div>
            <ErrorNote error={buy.error} />
          </form>

          <form
            className="sheet-block"
            onSubmit={async (e) => {
              e.preventDefault()
              const value = parseAmount(cashOut)
              if (value === null || value < 0) return out.setError('Enter the chips they leave with.')
              const ok = await out.run(() => act({ type: 'cashOut', playerId: player.id, amount: value }))
              if (ok) {
                onToast(`${player.name} cashed out ${money(value, symbol)}`)
                onClose()
              }
            }}
          >
            <h3>{onTable ? 'Cash out (leaving early)' : 'Change cash-out'}</h3>
            <div className="inline-add">
              <AmountInput value={cashOut} onChange={setCashOut} symbol={symbol} />
              <button className="btn" disabled={out.busy}>
                {out.busy ? 'Saving…' : 'Cash out'}
              </button>
            </div>
            <ErrorNote error={out.error} />
          </form>
        </>
      )}

      <h3>History</h3>
      <div className="timeline compact">
        {events.length === 0 && <p className="muted small">Nothing yet.</p>}
        {[...events].reverse().map((e) => (
          <div key={e.id} className="tl-row">
            <span className="muted small">{formatTime(e.timestamp)}</span>
            <span className="grow">
              {e.isCashOut ? 'Cash-out' : 'Buy-in'}
              {e.recordedBy ? <span className="muted small"> · by {e.recordedBy}</span> : null}
            </span>
            <b>{money(e.amount, symbol)}</b>
          </div>
        ))}
      </div>
    </Modal>
  )
}

function AddPlayerSheet({
  room, roster, symbol, defaultBuyIn, act, onClose, onToast,
}: {
  room: GameRoom
  roster: { id?: string; name: string; avatar: string }[]
  symbol: string
  defaultBuyIn?: number
  act: Act
  onClose: () => void
  onToast: (m: string) => void
}) {
  const [name, setName] = useState('')
  const [amount, setAmount] = useState(String(suggestedBuyIn(room, defaultBuyIn)))
  const { busy, error, setError, run } = useAsync()
  const inGame = new Set(room.players.map((p) => p.name.toLowerCase()))
  const options = roster.filter((r) => !inGame.has(r.name.toLowerCase()))
  const existing = room.players.find((p) => p.name.toLowerCase() === name.trim().toLowerCase())

  return (
    <Modal title="Add player or buy-in" onClose={onClose}>
      <form
        onSubmit={async (e) => {
          e.preventDefault()
          const value = parseAmount(amount)
          const clean = name.trim()
          if (!clean) return setError('Enter a name.')
          if (!value || value <= 0) return setError('Enter a valid amount.')
          const known = roster.find((r) => r.name.toLowerCase() === clean.toLowerCase())
          const playerId = existing?.id ?? known?.id ?? uuid()
          const ok = await run(() =>
            act({
              type: 'buyIn', eventId: uuid(), playerId, playerName: existing?.name ?? known?.name ?? clean,
              avatar: existing?.avatar ?? known?.avatar ?? DEFAULT_AVATAR, amount: value,
            }),
          )
          if (ok) {
            onToast(`${clean} +${money(value, symbol)}`)
            onClose()
          }
        }}
      >
        {options.length > 0 && (
          <div className="field">
            <span>From the group</span>
            <div className="pick-list">
              {options.map((r) => (
                <button type="button" key={r.name} className={`pick ${name === r.name ? 'on' : ''}`} onClick={() => setName(r.name)}>
                  <Avatar name={r.name} size={28} />
                  <span>{r.name}</span>
                </button>
              ))}
            </div>
          </div>
        )}
        <label className="field">
          <span>Name</span>
          <input autoFocus value={name} maxLength={40} onChange={(e) => setName(e.target.value)} placeholder="Player name" list="players-in-game" />
          <datalist id="players-in-game">
            {room.players.map((p) => (
              <option key={p.id} value={p.name} />
            ))}
          </datalist>
          {existing && <span className="muted small">Already in the game: this adds a buy-in for {existing.name}.</span>}
        </label>
        <label className="field">
          <span>Buy-in</span>
          <AmountInput value={amount} onChange={setAmount} symbol={symbol} />
        </label>
        <ErrorNote error={error} />
        <button className="btn primary wide" disabled={busy}>
          {busy ? 'Saving…' : existing ? 'Add buy-in' : 'Add player'}
        </button>
      </form>
    </Modal>
  )
}

function EndGameSheet({ room, symbol, act, onClose }: { room: GameRoom; symbol: string; act: Act; onClose: () => void }) {
  const atTable = room.players.filter((p) => p.cashOut === undefined)
  const [counts, setCounts] = useState<Record<string, string>>({})
  const { busy, error, setError, run } = useAsync()
  const entered = atTable.reduce((s, p) => s + (parseAmount(counts[p.id] ?? '') ?? 0), 0)
  const expected = room.totalPot
  const diff = entered - expected
  const allFilled = atTable.every((p) => parseAmount(counts[p.id] ?? '') !== null)

  return (
    <Modal title="End game" onClose={onClose}>
      <form
        onSubmit={async (e) => {
          e.preventDefault()
          const final: Record<string, number> = {}
          for (const p of atTable) {
            const v = parseAmount(counts[p.id] ?? '')
            if (v === null || v < 0) return setError(`Enter ${p.name}'s chip count (0 if they lost everything).`)
            final[p.id] = v
          }
          const ok = await run(() => act({ type: 'endGame', finalCashOuts: final }))
          if (ok) onClose()
        }}
      >
        <p className="muted">
          {atTable.length ? "Enter each player's final chip count." : 'Everyone has cashed out.'} The pot on the table is{' '}
          <b>{money(expected, symbol)}</b>.
        </p>
        <div className="list">
          {atTable.map((p) => (
            <label key={p.id} className="row card flat">
              <Avatar name={p.name} size={30} />
              <span className="grow">
                <b>{p.name}</b>
                <span className="muted small">in {money(p.totalBuyIn, symbol)}</span>
              </span>
              <AmountInput value={counts[p.id] ?? ''} onChange={(v) => setCounts({ ...counts, [p.id]: v })} symbol={symbol} />
            </label>
          ))}
        </div>
        {atTable.length > 0 && allFilled && Math.abs(diff) > 0.005 && (
          <p className="warn">
            Chip counts are {money(Math.abs(diff), symbol)} {diff > 0 ? 'more' : 'less'} than the pot. Check the counts, or end anyway.
          </p>
        )}
        <ErrorNote error={error} />
        <button className="btn primary wide" disabled={busy || !allFilled}>
          {busy ? 'Ending…' : 'End game & settle up'}
        </button>
      </form>
    </Modal>
  )
}

function ReopenButton({ act, onToast }: { act: Act; onToast: (m: string) => void }) {
  const { busy, error, run } = useAsync()
  return (
    <>
      <button
        className="btn ghost wide"
        disabled={busy}
        onClick={async () => {
          if (!confirm('Re-open this game? Final chip counts are cleared so you can enter them again.')) return
          const ok = await run(() => act({ type: 'reopen' }))
          if (ok) onToast('Game re-opened')
        }}
      >
        Re-open game
      </button>
      <ErrorNote error={error} />
    </>
  )
}

function PeopleSheet({
  room, viewers, act, onClose, onToast,
}: {
  room: GameRoom
  viewers: ViewerPresence[]
  act: Act
  onClose: () => void
  onToast: (m: string) => void
}) {
  const me = uid()!
  const admins = allAdminIds(room)
  const amAdmin = admins.includes(me)
  const isHost = room.hostId === me
  const { error, run } = useAsync()
  const others = viewers.filter((v) => !admins.includes(v.uid))
  const name = (id: string) => room.adminNames?.[id] ?? viewers.find((v) => v.uid === id)?.name ?? 'Admin'

  return (
    <Modal title="Players & admins" onClose={onClose}>
      <h3>Admins</h3>
      <p className="muted small">Admins can record buy-ins, cash-outs and end the game, from the web or the iPhone app.</p>
      <div className="list">
        {admins.map((id) => (
          <div key={id} className="row card flat">
            <Avatar name={name(id)} size={30} />
            <span className="grow">
              <b>{name(id)}</b>
              <span className="muted small">
                {id === room.hostId ? 'Host' : 'Co-admin'}
                {id === me ? ' · you' : ''}
                {viewers.some((v) => v.uid === id) ? ' · here now' : ''}
              </span>
            </span>
            {isHost && id !== room.hostId && supportsSharedControl(room) && (
              <button
                className="btn small danger-ghost"
                onClick={() => run(() => act({ type: 'removeAdmin', uid: id })).then((ok) => ok && onToast('Admin removed'))}
              >
                Remove
              </button>
            )}
          </div>
        ))}
      </div>
      <h3>Watching now</h3>
      {others.length === 0 && <p className="muted small">Nobody else is watching. Share the game code to invite people.</p>}
      <div className="list">
        {others.map((v) => (
          <div key={v.uid} className="row card flat">
            <Avatar name={v.name} size={30} />
            <span className="grow">
              <b>{v.name}</b>
              <span className="muted small">{v.uid === me ? 'You' : 'Viewer'}</span>
            </span>
            {amAdmin && supportsSharedControl(room) && (
              <button
                className="btn small"
                onClick={() => run(() => act({ type: 'addAdmin', uid: v.uid, name: v.name })).then((ok) => ok && onToast(`${v.name} is now an admin`))}
              >
                Make admin
              </button>
            )}
          </div>
        ))}
      </div>
      <ErrorNote error={error} />
    </Modal>
  )
}
