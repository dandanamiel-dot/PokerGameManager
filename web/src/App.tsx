import { useEffect, useState } from 'react'
import { ensureSignedIn } from './firebase'
import { savedName } from './services/store'
import { Spinner, usePath } from './ui/common'
import { Home, NameSetup } from './ui/Home'
import { GroupPage } from './ui/Group'
import { GamePage } from './ui/Game'
import { JoinPage } from './ui/Join'

export default function App() {
  const [ready, setReady] = useState(false)
  const [authError, setAuthError] = useState<string | null>(null)
  const [name, setName] = useState(savedName())
  const path = usePath()

  useEffect(() => {
    ensureSignedIn()
      .then(() => setReady(true))
      .catch((e) => setAuthError(e?.message ?? 'Could not sign in.'))
  }, [])

  if (authError)
    return (
      <Shell>
        <div className="card">
          <h2>Can't connect</h2>
          <p className="muted">{authError}</p>
          <button className="btn primary" onClick={() => location.reload()}>
            Try again
          </button>
        </div>
      </Shell>
    )
  if (!ready)
    return (
      <Shell>
        <Spinner label="Connecting…" />
      </Shell>
    )

  if (!name) return <Shell><NameSetup onDone={setName} /></Shell>

  const url = new URL(path, location.origin)
  const parts = url.pathname.split('/').filter(Boolean)
  const queryCode = url.searchParams.get('c') ?? url.searchParams.get('code')

  let page
  if (parts[0] === 'join') page = <JoinPage code={parts[1] ?? queryCode ?? ''} />
  else if (parts[0] === 'g' && parts[1]) page = <GroupPage groupId={decodeURIComponent(parts[1]).toUpperCase()} />
  else if (parts[0] === 'game' && parts[1]) page = <GamePage code={parts[1]} />
  else if (queryCode) page = <JoinPage code={queryCode} />
  else page = <Home name={name} onRename={setName} />

  return <Shell>{page}</Shell>
}

function Shell({ children }: { children: React.ReactNode }) {
  return <div className="app">{children}</div>
}
