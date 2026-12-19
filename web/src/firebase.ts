import { initializeApp } from 'firebase/app'
import { connectAuthEmulator, getAuth, onAuthStateChanged, signInAnonymously, type User } from 'firebase/auth'
import { connectFirestoreEmulator, initializeFirestore } from 'firebase/firestore'

// The same Firebase project as the iPhone app (values from
// Poker_manager/Poker_manager/GoogleService-Info.plist; Firebase client
// config is public by design, access is enforced by firestore.rules).
const env = import.meta.env
const projectId = env.VITE_FIREBASE_PROJECT_ID ?? 'hold-em-home-game-manager'

const app = initializeApp({
  apiKey: env.VITE_FIREBASE_API_KEY ?? 'AIzaSyAkkLFVQV6rv0H3oSsd_79fqQyq9R97Wfk',
  authDomain: env.VITE_FIREBASE_AUTH_DOMAIN ?? `${projectId}.firebaseapp.com`,
  projectId,
  storageBucket: `${projectId}.firebasestorage.app`,
  messagingSenderId: '61671128409',
  ...(env.VITE_FIREBASE_APP_ID ? { appId: env.VITE_FIREBASE_APP_ID } : {}),
})

export const auth = getAuth(app)
export const db = initializeFirestore(app, { ignoreUndefinedProperties: true })

// Local testing against the Firebase emulators: VITE_USE_EMULATOR=1
if (env.VITE_USE_EMULATOR) {
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true })
  connectFirestoreEmulator(db, '127.0.0.1', 8080)
}

/** Anonymous sign-in, like the iPhone app. The account lives in this browser. */
export function ensureSignedIn(): Promise<User> {
  return new Promise((resolve, reject) => {
    const stop = onAuthStateChanged(auth, (user) => {
      if (user) {
        stop()
        resolve(user)
      } else {
        signInAnonymously(auth).catch((e) => {
          stop()
          reject(e)
        })
      }
    })
  })
}
