// Shapes of the Firestore documents the iPhone app reads and writes.
// Field names and meanings mirror the Swift models in
// Poker_manager/Poker_manager/LiveCore (RoomModels.swift, SharedGame.swift)
// and Models/PokerGroup.swift, so web and iPhone players share the same data.

/** rooms/{roomCode}: a live game. */
export interface GameRoom {
  roomCode: string
  hostId: string
  status: 'active' | 'completed' | string
  createdAt: Date
  gameName?: string
  totalPot: number
  players: PlayerSnapshot[]
  buyInTimeline: BuyInEvent[]
  settlement: SettlementEntry[]
  schemaVersion?: number
  adminIds?: string[]
  adminNames?: Record<string, string>
  groupId?: string
  currencySymbol?: string
  updatedAt?: Date
  updatedBy?: string
  endedAt?: Date
}

export interface PlayerSnapshot {
  id: string
  name: string
  avatar: string
  totalBuyIn: number
  buyInCount: number
  cashOut?: number
  profitLoss: number
}

export interface BuyInEvent {
  id: string
  playerName: string
  timestamp: Date
  amount: number
  cumulativeTotal: number
  isCashOut?: boolean
  playerId?: string
  recordedBy?: string
}

export interface SettlementEntry {
  id: string
  from: string
  to: string
  amount: number
}

/** rooms/{code}/viewers/{uid} */
export interface ViewerPresence {
  uid: string
  name: string
  lastSeen?: Date
}

/** groups/{groupId} */
export interface PokerGroup {
  groupId: string
  name: string
  currency: string
  currencySymbol: string
  defaultBuyIn?: number
  createdBy: string
  createdAt: Date
  memberIds: string[]
  memberNames: Record<string, string>
}

/** groups/{groupId}/games/{id}: a finished game in the group's history. */
export interface SharedGame {
  id: string
  groupId: string
  createdAt: Date
  endedAt?: Date
  createdBy: string
  updatedAt: Date
  updatedBy: string
  roomCode?: string
  notes?: string | null
  deleted: boolean
  players: { id: string; name: string; avatar: string }[]
  buyIns: { id: string; playerId: string; amount: number; timestamp: Date }[]
  cashOuts: { playerId: string; amount: number; timestamp?: Date }[]
  schemaVersion: number
}

export const CURRENT_ROOM_SCHEMA = 2
export const DEFAULT_AVATAR = 'person.crop.circle.fill'
/** How long after the last heartbeat someone still counts as watching. */
export const VIEWER_ACTIVE_WINDOW_MS = 150_000
/** Rooms with no activity for this long are treated as abandoned. */
export const STALE_ROOM_AGE_MS = 12 * 60 * 60 * 1000

export const CURRENCIES = [
  { code: 'ILS', symbol: '₪' },
  { code: 'USD', symbol: '$' },
  { code: 'EUR', symbol: '€' },
  { code: 'GBP', symbol: '£' },
  { code: 'THB', symbol: '฿' },
] as const

export function newRoom(roomCode: string, hostId: string, createdAt = new Date()): GameRoom {
  return {
    roomCode,
    hostId,
    status: 'active',
    createdAt,
    totalPot: 0,
    players: [],
    buyInTimeline: [],
    settlement: [],
    schemaVersion: CURRENT_ROOM_SCHEMA,
    adminIds: [hostId],
    adminNames: {},
  }
}

export const isActive = (room: GameRoom) => room.status === 'active'
export const supportsSharedControl = (room: GameRoom) => (room.schemaVersion ?? 1) >= 2

/** Host first, then co-admins in the order they were added. */
export function allAdminIds(room: GameRoom): string[] {
  const ids = [room.hostId]
  for (const id of room.adminIds ?? []) if (!ids.includes(id)) ids.push(id)
  return ids
}

export const isAdmin = (room: GameRoom, uid: string | null | undefined) =>
  !!uid && allAdminIds(room).includes(uid)

export function lastActivity(room: GameRoom): Date {
  if (room.updatedAt) return room.updatedAt
  let latest: Date | undefined
  for (const e of room.buyInTimeline) if (!latest || e.timestamp > latest) latest = e.timestamp
  return latest ?? room.createdAt
}

export function viewerIsActive(v: ViewerPresence, now: Date): boolean {
  if (!v.lastSeen) return true
  return now.getTime() - v.lastSeen.getTime() < VIEWER_ACTIVE_WINDOW_MS
}

/** Same as Swift's UUID().uuidString (uppercase). */
export function uuid(): string {
  return crypto.randomUUID().toUpperCase()
}

const GROUP_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'

export function generateRoomCode(): string {
  return String(100000 + Math.floor(Math.random() * 900000))
}

export function generateGroupCode(): string {
  let code = ''
  const bytes = crypto.getRandomValues(new Uint8Array(6))
  for (const b of bytes) code += GROUP_ALPHABET[b % GROUP_ALPHABET.length]
  return code
}
