// Reads and writes the same Firestore documents as the iPhone app's
// FirebaseService.swift and GroupHistorySync.swift.

import {
  Timestamp,
  arrayRemove,
  arrayUnion,
  collection,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getDocs,
  onSnapshot,
  query,
  runTransaction,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  type DocumentData,
  type Unsubscribe,
} from 'firebase/firestore'
import { auth, db } from '../firebase'
import {
  type GameRoom,
  type PokerGroup,
  type SharedGame,
  type ViewerPresence,
  CURRENCIES,
  DEFAULT_AVATAR,
  STALE_ROOM_AGE_MS,
  generateGroupCode,
  generateRoomCode,
  isActive,
  lastActivity,
  newRoom,
  uuid,
} from '../core/models'
import { type RoomAction, RoomActionError, applyAction, recompute } from '../core/reducer'
import { sharedGameFromRoom } from '../core/sharedGame'

// ---------------------------------------------------------------- helpers

/** Firestore Timestamps -> Date, everywhere in a document. */
function revive<T>(value: unknown): T {
  if (value instanceof Timestamp) return value.toDate() as T
  if (Array.isArray(value)) return value.map((v) => revive(v)) as T
  if (value && typeof value === 'object') {
    const out: Record<string, unknown> = {}
    for (const [k, v] of Object.entries(value)) out[k] = revive(v)
    return out as T
  }
  return value as T
}

/** Drops undefined values (Firestore rejects them; Swift omits nil). Keeps Dates. */
function clean<T>(value: T): T {
  if (value instanceof Date || value === null || typeof value !== 'object') return value
  if (Array.isArray(value)) return value.filter((v) => v !== undefined).map((v) => clean(v)) as T
  const out: Record<string, unknown> = {}
  for (const [k, v] of Object.entries(value)) if (v !== undefined) out[k] = clean(v)
  return out as T
}

const ROOM_KEYS = new Set([
  'roomCode', 'hostId', 'status', 'createdAt', 'gameName', 'totalPot', 'players', 'buyInTimeline', 'settlement',
  'schemaVersion', 'adminIds', 'adminNames', 'groupId', 'currencySymbol', 'updatedAt', 'updatedBy', 'endedAt',
])

/** The room to write, keeping any fields a newer iPhone version added. */
function roomData(room: GameRoom, raw: DocumentData = {}): DocumentData {
  const extra: DocumentData = {}
  for (const [k, v] of Object.entries(raw)) if (!ROOM_KEYS.has(k)) extra[k] = v
  return { ...extra, ...(clean(room) as DocumentData) }
}

export function toRoom(data: DocumentData): GameRoom {
  const room = revive<GameRoom>(data)
  room.players ??= []
  room.buyInTimeline ??= []
  room.settlement ??= []
  return room
}

export const uid = () => auth.currentUser?.uid ?? null

// ------------------------------------------------------------ display name

const NAME_KEY = 'allin.displayName'
export const savedName = () => localStorage.getItem(NAME_KEY) ?? ''
export const saveName = (name: string) => localStorage.setItem(NAME_KEY, name.trim())

/** Name shown to others: your name in the group, else the name you saved. */
export function displayName(group?: PokerGroup | null): string {
  const me = uid()
  const inGroup = me && group?.memberNames?.[me]
  return (inGroup || savedName() || 'Guest').slice(0, 40)
}

// ---------------------------------------------------------------- groups

export function watchMyGroups(onChange: (groups: PokerGroup[]) => void, onError?: (e: Error) => void): Unsubscribe {
  const me = uid()!
  return onSnapshot(
    query(collection(db, 'groups'), where('memberIds', 'array-contains', me)),
    (snap) => onChange(snap.docs.map((d) => revive<PokerGroup>(d.data())).sort((a, b) => a.name.localeCompare(b.name))),
    (e) => onError?.(e),
  )
}

export function watchGroup(groupId: string, onChange: (g: PokerGroup | null) => void, onError?: (e: Error) => void): Unsubscribe {
  return onSnapshot(
    doc(db, 'groups', groupId),
    (snap) => {
      if (snap.metadata.fromCache && !snap.exists()) return
      onChange(snap.exists() ? revive<PokerGroup>(snap.data()) : null)
    },
    (e) => onError?.(e),
  )
}

export async function createGroup(name: string, myName: string, currency: string, defaultBuyIn?: number): Promise<PokerGroup> {
  const me = uid()!
  for (let attempt = 0; attempt < 5; attempt++) {
    const code = generateGroupCode()
    const ref = doc(db, 'groups', code)
    if ((await getDoc(ref)).exists()) continue
    const symbol = CURRENCIES.find((c) => c.code === currency)?.symbol ?? '₪'
    const group: PokerGroup = {
      groupId: code, name: name.trim(), currency, currencySymbol: symbol,
      defaultBuyIn, createdBy: me, createdAt: new Date(), memberIds: [me], memberNames: { [me]: myName.trim() },
    }
    await setDoc(ref, clean(group) as DocumentData)
    return group
  }
  throw new Error('Could not create a group code. Try again.')
}

export class NotFoundError extends Error {}

export async function joinGroup(code: string, myName: string): Promise<PokerGroup> {
  const me = uid()!
  code = code.trim().toUpperCase()
  if (!code || code.length > 20 || code.includes('/')) throw new NotFoundError('Group not found. Check the code and try again.')
  const ref = doc(db, 'groups', code)
  const snap = await getDoc(ref)
  if (!snap.exists()) throw new NotFoundError('Group not found. Check the code and try again.')
  const group = revive<PokerGroup>(snap.data())
  if (group.memberIds.includes(me)) return group
  // Field update so nothing else in the group is rewritten (the rules check this)
  await updateDoc(ref, { memberIds: arrayUnion(me), [`memberNames.${me}`]: myName.trim().slice(0, 40) })
  return { ...group, memberIds: [...group.memberIds, me], memberNames: { ...group.memberNames, [me]: myName.trim() } }
}

export async function renameMe(groupId: string, name: string) {
  const me = uid()!
  await updateDoc(doc(db, 'groups', groupId), { [`memberNames.${me}`]: name.trim().slice(0, 40) })
}

export async function leaveGroup(groupId: string) {
  const me = uid()!
  await updateDoc(doc(db, 'groups', groupId), { memberIds: arrayRemove(me), [`memberNames.${me}`]: deleteField() })
}

export async function removeMember(groupId: string, memberUid: string) {
  await updateDoc(doc(db, 'groups', groupId), { memberIds: arrayRemove(memberUid), [`memberNames.${memberUid}`]: deleteField() })
}

export async function updateGroupSettings(group: PokerGroup, changes: { name: string; currency: string; defaultBuyIn?: number }) {
  const symbol = CURRENCIES.find((c) => c.code === changes.currency)?.symbol ?? group.currencySymbol
  await updateDoc(doc(db, 'groups', group.groupId), {
    name: changes.name.trim(),
    currency: changes.currency,
    currencySymbol: symbol,
    defaultBuyIn: changes.defaultBuyIn ?? deleteField(),
  })
}

/** Creator only: removes the group's history and your live games in it, then the group. */
export async function deleteGroup(groupId: string) {
  const me = uid()!
  const games = await getDocs(collection(db, 'groups', groupId, 'games')).catch(() => null)
  await Promise.all((games?.docs ?? []).map((d) => deleteDoc(d.ref).catch(() => undefined)))
  const rooms = await getDocs(query(collection(db, 'rooms'), where('groupId', '==', groupId), where('status', '==', 'active'))).catch(() => null)
  await Promise.all(
    (rooms?.docs ?? []).filter((d) => d.data().hostId === me).map((d) => deleteDoc(d.ref).catch(() => undefined)),
  )
  await deleteDoc(doc(db, 'groups', groupId))
}

// ---------------------------------------------------------- shared history

export function watchGroupGames(groupId: string, onChange: (games: SharedGame[]) => void, onError?: (e: Error) => void): Unsubscribe {
  return onSnapshot(
    collection(db, 'groups', groupId, 'games'),
    (snap) =>
      onChange(
        snap.docs
          .map((d) => revive<SharedGame>(d.data()))
          .filter((g) => !g.deleted)
          .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime()),
      ),
    (e) => onError?.(e),
  )
}

/**
 * Save a finished room to the group's history. `isEdit` (you just ended or
 * corrected it here) overwrites an older copy; otherwise an existing copy
 * someone else shared is left alone, like the iPhone's first upload.
 */
export async function saveRoomToHistory(room: GameRoom, isEdit: boolean) {
  const me = uid()
  if (!me || !room.groupId || isActive(room)) return
  const groupId = room.groupId
  const ref = doc(db, 'groups', groupId, 'games', sharedGameFromRoom(room, groupId, me, me, new Date()).id)
  await runTransaction(db, async (tx) => {
    const snap = await tx.get(ref)
    if (snap.exists() && !isEdit) return
    const createdBy = snap.exists() ? (snap.data().createdBy as string) : me
    const game = sharedGameFromRoom(room, groupId, me, createdBy, new Date())
    tx.set(ref, clean(game) as DocumentData)
  })
}

export async function deleteSharedGame(groupId: string, gameId: string) {
  // Tombstone, like the iPhone: every phone removes its copy too
  await updateDoc(doc(db, 'groups', groupId, 'games', gameId), {
    deleted: true, updatedBy: uid(), updatedAt: new Date(),
  })
}

// ---------------------------------------------------------------- rooms

export interface NewGamePlayer {
  id?: string
  name: string
  avatar?: string
  buyIn: number
}

export async function createRoom(opts: {
  players: NewGamePlayer[]
  groupId?: string
  currencySymbol: string
  hostName: string
  gameName?: string
}): Promise<string> {
  const me = uid()!
  for (let attempt = 0; attempt < 8; attempt++) {
    const code = generateRoomCode()
    const ref = doc(db, 'rooms', code)
    // Rooms are readable by code; a collision means try another
    const existing = await getDoc(ref)
    if (existing.exists()) continue

    const now = new Date()
    const room = newRoom(code, me, now)
    room.groupId = opts.groupId
    room.currencySymbol = opts.currencySymbol
    room.gameName = opts.gameName?.trim() || undefined
    room.adminNames = { [me]: opts.hostName }
    room.updatedAt = now
    room.updatedBy = me
    for (const p of opts.players) {
      const id = p.id ?? uuid()
      room.players.push({ id, name: p.name.trim(), avatar: p.avatar ?? DEFAULT_AVATAR, totalBuyIn: 0, buyInCount: 0, profitLoss: 0 })
      if (p.buyIn > 0)
        room.buyInTimeline.push({
          id: uuid(), playerName: p.name.trim(), timestamp: now, amount: p.buyIn, cumulativeTotal: 0,
          isCashOut: false, playerId: id, recordedBy: opts.hostName,
        })
    }
    recompute(room)
    await setDoc(ref, roomData(room))
    return code
  }
  throw new Error('Could not create a game code. Try again.')
}

export async function getRoom(code: string): Promise<GameRoom | null> {
  if (!/^\d{6}$/.test(code)) return null
  const snap = await getDoc(doc(db, 'rooms', code))
  return snap.exists() ? toRoom(snap.data()) : null
}

export function watchRoom(
  code: string,
  onChange: (room: GameRoom | null, live: boolean) => void,
  onError?: (e: Error) => void,
): Unsubscribe {
  return onSnapshot(
    doc(db, 'rooms', code),
    { includeMetadataChanges: true },
    (snap) => {
      if (!snap.exists()) {
        if (!snap.metadata.fromCache) onChange(null, true)
        return
      }
      onChange(toRoom(snap.data()), !snap.metadata.fromCache)
    },
    (e) => onError?.(e),
  )
}

/** Apply an admin action in a transaction (RoomReducer), like the iPhone. */
export async function perform(code: string, action: RoomAction, actorName: string): Promise<GameRoom> {
  const me = uid()
  if (!me) throw new Error('Not signed in. Reload the page.')
  const ref = doc(db, 'rooms', code)
  return runTransaction(db, async (tx) => {
    const snap = await tx.get(ref)
    if (!snap.exists()) throw new Error('This game room was closed.')
    const raw = snap.data()
    const room = toRoom(raw)
    const updated = applyAction(action, room, me, actorName, new Date())
    if (updated !== room) tx.set(ref, roomData(updated, raw))
    return updated
  })
}

export { RoomActionError }

export function watchGroupRooms(groupId: string, onChange: (rooms: GameRoom[]) => void): Unsubscribe {
  return onSnapshot(
    query(collection(db, 'rooms'), where('groupId', '==', groupId), where('status', '==', 'active')),
    (snap) => {
      const now = Date.now()
      onChange(
        snap.docs
          .map((d) => toRoom(d.data()))
          .filter((r) => isActive(r) && now - lastActivity(r).getTime() < STALE_ROOM_AGE_MS)
          .sort((a, b) => lastActivity(b).getTime() - lastActivity(a).getTime()),
      )
    },
    () => onChange([]),
  )
}

export async function deleteRoom(code: string) {
  await deleteDoc(doc(db, 'rooms', code))
}

// -------------------------------------------------------------- presence

/** Announce yourself in a room with a heartbeat; returns a stop function. */
export function startPresence(code: string, name: () => string, onViewers: (v: ViewerPresence[]) => void): () => void {
  const me = uid()!
  const myRef = doc(db, 'rooms', code, 'viewers', me)
  const beat = () => setDoc(myRef, { uid: me, name: name(), lastSeen: serverTimestamp() }).catch(() => undefined)
  beat()
  const timer = window.setInterval(beat, 60_000)
  const onVisible = () => document.visibilityState === 'visible' && beat()
  document.addEventListener('visibilitychange', onVisible)
  const stop = onSnapshot(
    collection(db, 'rooms', code, 'viewers'),
    (snap) =>
      onViewers(snap.docs.map((d) => revive<ViewerPresence>(d.data({ serverTimestamps: 'estimate' }))).sort((a, b) => a.name.localeCompare(b.name))),
    () => undefined,
  )
  return () => {
    window.clearInterval(timer)
    document.removeEventListener('visibilitychange', onVisible)
    stop()
  }
}

export async function leavePresence(code: string) {
  const me = uid()
  if (me) await deleteDoc(doc(db, 'rooms', code, 'viewers', me)).catch(() => undefined)
}

// ------------------------------------------------------------- recents

const RECENT_KEY = 'allin.recentRooms'
export function rememberRoom(code: string) {
  const list = recentRooms().filter((c) => c !== code)
  localStorage.setItem(RECENT_KEY, JSON.stringify([code, ...list].slice(0, 8)))
}
export function recentRooms(): string[] {
  try {
    return JSON.parse(localStorage.getItem(RECENT_KEY) ?? '[]')
  } catch {
    return []
  }
}
export function forgetRoom(code: string) {
  localStorage.setItem(RECENT_KEY, JSON.stringify(recentRooms().filter((c) => c !== code)))
}
