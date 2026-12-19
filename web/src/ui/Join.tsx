import { useEffect, useState } from 'react'
import { doc, getDoc } from 'firebase/firestore'
import { db } from '../firebase'
import { parseJoinCode } from '../core/joinCode'
import type { PokerGroup } from '../core/models'
import { pluralize } from '../core/money'
import { getRoom, joinGroup, savedName, uid } from '../services/store'
import { ErrorNote, Spinner, friendlyError, navigate, useAsync } from './common'
import { Brand, JoinBox } from './Home'

export function JoinPage({ code: raw }: { code: string }) {
  const code = parseJoinCode(decodeURIComponent(raw))
  const [group, setGroup] = useState<PokerGroup | null>(null)
  const [error, setError] = useState<string | null>(code ? null : "That doesn't look like a game or group code.")
  const [name, setName] = useState(savedName())
  const join = useAsync()

  useEffect(() => {
    if (!code) return
    let alive = true
    ;(async () => {
      try {
        if (code.kind === 'game') {
          const room = await getRoom(code.code)
          if (!alive) return
          if (room) navigate(`/game/${code.code}`, true)
          else setError(`No game with code ${code.code}. Check the code and try again.`)
          return
        }
        const snap = await getDoc(doc(db, 'groups', code.code))
        if (!alive) return
        if (!snap.exists()) {
          setError(`No group with code ${code.code}. Check the code and try again.`)
          return
        }
        const g = snap.data() as PokerGroup
        if (g.memberIds?.includes(uid()!)) navigate(`/g/${code.code}`, true)
        else setGroup(g)
      } catch (e) {
        if (alive) setError(friendlyError(e))
      }
    })()
    return () => void (alive = false)
  }, [code?.code, code?.kind])

  return (
    <div className="page narrow">
      <header className="topbar">
        <Brand />
      </header>
      {error ? (
        <div className="card">
          <h2>Couldn't join</h2>
          <ErrorNote error={error} />
          <JoinBox autoFocus />
        </div>
      ) : group ? (
        <form
          className="card glow"
          onSubmit={async (e) => {
            e.preventDefault()
            const joined = await join.run(() => joinGroup(group.groupId, name))
            if (joined) navigate(`/g/${joined.groupId}`, true)
          }}
        >
          <p className="eyebrow">You're invited to</p>
          <h1>{group.name}</h1>
          <p className="muted">
            {pluralize(group.memberIds.length, 'member')} · {group.currency} ({group.currencySymbol}) · code {group.groupId}
          </p>
          <label className="field">
            <span>Your name in this group</span>
            <input value={name} maxLength={40} onChange={(e) => setName(e.target.value)} />
          </label>
          <ErrorNote error={join.error} />
          <button className="btn primary wide" disabled={join.busy || !name.trim()}>
            {join.busy ? 'Joining…' : 'Join group'}
          </button>
          <p className="muted small center">
            On an iPhone with the app? <a href={`allinpoker://join/${group.groupId}`}>Open in the app</a>
          </p>
        </form>
      ) : (
        <Spinner label="Looking up the code…" />
      )}
    </div>
  )
}
