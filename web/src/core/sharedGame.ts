// Shared group history (groups/{id}/games/{gameId}), mirroring
// LiveCore/SharedGame.swift and Services/RoomHistoryImporter.swift.

import type { GameRoom, SharedGame } from './models'
import { DEFAULT_AVATAR, lastActivity } from './models'
import { cashOutEventId, isFinalCount } from './reducer'

/** Firestore keeps microseconds; times are rounded to the millisecond. */
export const normalized = (d: Date) => new Date(Math.round(d.getTime()))

/**
 * Same document id the iPhone uses for a game that was a live room, so the
 * host's, co-admins' and viewers' copies all land on one document.
 */
export function sharedGameId(roomCode: string, createdAt: Date): string {
  const seconds = Math.floor(createdAt.getTime() / 1000)
  return `room-${roomCode.trim()}-${seconds}`.replaceAll('/', '-')
}

/** A finished room as a shared history game. */
export function sharedGameFromRoom(room: GameRoom, groupId: string, uid: string, createdBy: string, now: Date): SharedGame {
  const players: SharedGame['players'] = []
  const buyIns: SharedGame['buyIns'] = []
  const cashOuts: SharedGame['cashOuts'] = []

  for (const p of room.players) {
    if (players.some((x) => x.id === p.id)) continue
    players.push({ id: p.id, name: p.name, avatar: p.avatar || DEFAULT_AVATAR })
    const events = room.buyInTimeline
      .filter((e) => e.playerId === p.id && e.isCashOut !== true)
      .sort((a, b) => a.timestamp.getTime() - b.timestamp.getTime())
    for (const e of events) buyIns.push({ id: e.id, playerId: p.id, amount: e.amount, timestamp: normalized(e.timestamp) })
    if (p.cashOut !== undefined && p.cashOut !== null) {
      const event = room.buyInTimeline.find((e) => e.id === cashOutEventId(p.id))
      const entry: SharedGame['cashOuts'][number] = { playerId: p.id, amount: p.cashOut }
      // Final counts from End Game have no time, as on the iPhone
      if (event && !isFinalCount(event, room)) entry.timestamp = normalized(event.timestamp)
      cashOuts.push(entry)
    }
  }

  return {
    id: sharedGameId(room.roomCode, room.createdAt),
    groupId,
    createdAt: normalized(room.createdAt),
    endedAt: normalized(room.endedAt ?? lastActivity(room)),
    createdBy,
    updatedAt: normalized(now),
    updatedBy: uid,
    roomCode: room.roomCode,
    deleted: false,
    players,
    buyIns,
    cashOuts,
    schemaVersion: 1,
  }
}

export const totalPot = (g: SharedGame) => g.buyIns.reduce((s, b) => s + b.amount, 0)
export const totalBuyIn = (g: SharedGame, playerId: string) =>
  g.buyIns.filter((b) => b.playerId === playerId).reduce((s, b) => s + b.amount, 0)
export const cashOutOf = (g: SharedGame, playerId: string) => g.cashOuts.find((c) => c.playerId === playerId)?.amount
/** No cash-out means everything was lost (same as the iPhone). */
export const profitLoss = (g: SharedGame, playerId: string) => (cashOutOf(g, playerId) ?? 0) - totalBuyIn(g, playerId)

export interface LeaderboardRow {
  name: string
  games: number
  net: number
  best: number
}

/** Players across a group's games, matched by name like the iPhone does. */
export function leaderboard(games: SharedGame[]): LeaderboardRow[] {
  const rows = new Map<string, LeaderboardRow>()
  for (const g of games) {
    if (g.deleted) continue
    for (const p of g.players) {
      const key = p.name.trim().toLowerCase()
      const pl = profitLoss(g, p.id)
      const row = rows.get(key) ?? { name: p.name, games: 0, net: 0, best: -Infinity }
      row.games++
      row.net += pl
      row.best = Math.max(row.best, pl)
      rows.set(key, row)
    }
  }
  return [...rows.values()].sort((a, b) => b.net - a.net)
}

/** Everyone who has played in the group or is a member, for the new-game picker. */
export function groupRoster(memberNames: Record<string, string>, games: SharedGame[]) {
  const roster = new Map<string, { id?: string; name: string; avatar: string }>()
  const sorted = [...games].filter((g) => !g.deleted).sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime())
  for (const g of sorted)
    for (const p of g.players) {
      const key = p.name.trim().toLowerCase()
      if (!roster.has(key)) roster.set(key, { id: p.id, name: p.name, avatar: p.avatar })
    }
  for (const name of Object.values(memberNames)) {
    const key = name.trim().toLowerCase()
    if (key && !roster.has(key)) roster.set(key, { name: name.trim(), avatar: DEFAULT_AVATAR })
  }
  return [...roster.values()].sort((a, b) => a.name.localeCompare(b.name))
}
