# All-In Poker Manager on the web

A web version of the iPhone app (React + Vite + Firebase JS SDK), hosted on Vercel.
It uses the **same Firebase project and the same Firestore documents** as the iPhone app,
so iPhone and web players are in the same groups and at the same live tables.

| What | Firestore | Mirrors (Swift) |
| --- | --- | --- |
| Groups (join by 6-char code) | `groups/{code}` | `Models/PokerGroup.swift`, `FirebaseService` |
| Live games (join by 6-digit code), co-admins, presence | `rooms/{code}`, `rooms/{code}/viewers/{uid}` | `LiveCore/RoomModels.swift`, `LiveCore/RoomReducer.swift` |
| Shared group history + leaderboard | `groups/{id}/games/{id}` | `LiveCore/SharedGame.swift`, `Services/GroupHistorySync.swift` |
| Join box (codes, invite messages, links) | — | `LiveCore/JoinCode.swift` |

`src/core/` is a straight port of `LiveCore`. **If you change `RoomReducer.swift`, change
`src/core/reducer.ts` the same way** (both apply actions to the same room in Firestore
transactions). `src/core/core.test.ts` mirrors the Swift tests.

No Firestore rules change is needed: the web app writes exactly what the iPhone app writes.
Web users sign in anonymously; the account lives in the browser.

## Develop

```bash
cd web
npm install
npm run dev        # talks to the production Firebase project
npm test           # unit tests
npm run build
```

Against the Firebase emulators instead: `VITE_USE_EMULATOR=1 VITE_FIREBASE_PROJECT_ID=demo-poker npm run dev`
(with `firebase emulators:start --only auth,firestore --project demo-poker` running).

## Deploy

Vercel project with **Root Directory `web`**; `vercel.json` sets the build and the
single-page-app rewrites. Pushes to `main` deploy to production.

Invite links look like `https://<web-app>/join/CODE` and accept both group and game codes.
