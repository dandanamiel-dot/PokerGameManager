import { useState } from 'react'
import { CURRENCIES, type PokerGroup } from '../core/models'
import { money, parseAmount } from '../core/money'
import { createRoom, displayName, rememberRoom } from '../services/store'
import { Avatar, ErrorNote, Modal, navigate, useAsync } from './common'

type RosterEntry = { id?: string; name: string; avatar: string }

export function NewGameModal({ group, roster = [], onClose }: { group?: PokerGroup; roster?: RosterEntry[]; onClose: () => void }) {
  const [symbol, setSymbol] = useState(group?.currencySymbol ?? '₪')
  const [buyIn, setBuyIn] = useState(String(group?.defaultBuyIn ?? 100))
  const [gameName, setGameName] = useState('')
  const [selected, setSelected] = useState<Set<string>>(new Set())
  const [extra, setExtra] = useState<string[]>([])
  const [newName, setNewName] = useState('')
  const { busy, error, setError, run } = useAsync()

  const people: RosterEntry[] = [...roster, ...extra.map((name) => ({ name, avatar: 'person.crop.circle.fill' }))]
  const amount = parseAmount(buyIn)
  const chosen = people.filter((p) => selected.has(p.name.toLowerCase()))

  function toggle(name: string) {
    const key = name.toLowerCase()
    const next = new Set(selected)
    if (next.has(key)) next.delete(key)
    else next.add(key)
    setSelected(next)
  }

  function addPlayer() {
    const name = newName.trim()
    if (!name) return
    if (!people.some((p) => p.name.toLowerCase() === name.toLowerCase())) setExtra([...extra, name])
    setSelected(new Set(selected).add(name.toLowerCase()))
    setNewName('')
  }

  return (
    <Modal title={group ? `New game · ${group.name}` : 'New quick game'} onClose={onClose}>
      <form
        onSubmit={async (e) => {
          e.preventDefault()
          if (amount === null || amount < 0) return setError('Enter a valid buy-in.')
          const code = await run(() =>
            createRoom({
              players: chosen.map((p) => ({ id: p.id, name: p.name, avatar: p.avatar, buyIn: amount })),
              groupId: group?.groupId,
              currencySymbol: symbol,
              hostName: displayName(group),
              gameName,
            }),
          )
          if (code) {
            rememberRoom(code)
            navigate(`/game/${code}`)
          }
        }}
      >
        <div className="field-row">
          <label className="field">
            <span>Buy-in per player</span>
            <input inputMode="decimal" value={buyIn} onChange={(e) => setBuyIn(e.target.value)} />
          </label>
          {!group && (
            <label className="field">
              <span>Currency</span>
              <select value={symbol} onChange={(e) => setSymbol(e.target.value)}>
                {CURRENCIES.map((c) => (
                  <option key={c.code} value={c.symbol}>
                    {c.code} ({c.symbol})
                  </option>
                ))}
              </select>
            </label>
          )}
        </div>
        <label className="field">
          <span>Game name (optional)</span>
          <input value={gameName} maxLength={40} onChange={(e) => setGameName(e.target.value)} placeholder="Friday cash game" />
        </label>

        <div className="field">
          <span>Players at the table</span>
          {people.length > 0 && (
            <div className="pick-list">
              {people.map((p) => {
                const on = selected.has(p.name.toLowerCase())
                return (
                  <button type="button" key={p.name} className={`pick ${on ? 'on' : ''}`} onClick={() => toggle(p.name)} aria-pressed={on}>
                    <Avatar name={p.name} size={28} />
                    <span>{p.name}</span>
                    <span className="check">{on ? '✓' : '+'}</span>
                  </button>
                )
              })}
            </div>
          )}
          <div className="inline-add">
            <input
              value={newName}
              maxLength={40}
              onChange={(e) => setNewName(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter') {
                  e.preventDefault()
                  addPlayer()
                }
              }}
              placeholder="Add a player"
            />
            <button type="button" className="btn" onClick={addPlayer} disabled={!newName.trim()}>
              Add
            </button>
          </div>
          <span className="muted small">You can add more players during the game.</span>
        </div>

        <ErrorNote error={error} />
        <button className="btn primary wide" disabled={busy}>
          {busy
            ? 'Starting…'
            : chosen.length
              ? `Start game · ${chosen.length} × ${money(amount ?? 0, symbol)}`
              : 'Start game'}
        </button>
      </form>
    </Modal>
  )
}
