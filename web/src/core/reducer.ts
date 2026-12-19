// Port of LiveCore/RoomReducer.swift and SettlementCalculator.swift.
// Keep the two in step: iPhone and web admins apply the same actions to the
// same room document inside Firestore transactions.

import {
  type BuyInEvent,
  type GameRoom,
  type PlayerSnapshot,
  isActive,
  isAdmin,
  supportsSharedControl,
  uuid,
} from './models'

export type RoomAction =
  | { type: 'buyIn'; eventId: string; playerId: string; playerName: string; avatar: string; amount: number }
  | { type: 'cashOut'; playerId: string; amount: number }
  | { type: 'endGame'; finalCashOuts: Record<string, number> }
  | { type: 'reopen' }
  | { type: 'addAdmin'; uid: string; name: string }
  | { type: 'removeAdmin'; uid: string }

export class RoomActionError extends Error {
  constructor(public code: 'legacyRoom' | 'notAdmin' | 'notHost' | 'gameEnded' | 'unknownPlayer' | 'invalidAmount' | 'cannotRemoveHost') {
    super(MESSAGES[code])
  }
}

const MESSAGES: Record<RoomActionError['code'], string> = {
  legacyRoom: 'This game was started on an older version of the app. Ask the host to update.',
  notAdmin: "Only the game's admins can do that.",
  notHost: 'Only the host can do that.',
  gameEnded: 'This game has already ended.',
  unknownPlayer: "That player isn't in this game.",
  invalidAmount: 'Enter a valid amount.',
  cannotRemoveHost: "The host can't be removed.",
}

export const cashOutEventId = (playerId: string) => `cashout-${playerId}`

const FINAL_COUNT_TOLERANCE_MS = 500

function clone(room: GameRoom): GameRoom {
  return {
    ...room,
    players: room.players.map((p) => ({ ...p })),
    buyInTimeline: room.buyInTimeline.map((e) => ({ ...e })),
    settlement: room.settlement.map((s) => ({ ...s })),
    adminIds: room.adminIds ? [...room.adminIds] : undefined,
    adminNames: room.adminNames ? { ...room.adminNames } : undefined,
  }
}

const finite = (n: number) => typeof n === 'number' && Number.isFinite(n)

/**
 * Returns the updated room, or the same object when the action was already
 * applied (so callers can skip the write).
 */
export function applyAction(action: RoomAction, room: GameRoom, uid: string, actorName: string | undefined, now: Date): GameRoom {
  if (!supportsSharedControl(room)) throw new RoomActionError('legacyRoom')
  if (!isAdmin(room, uid)) throw new RoomActionError('notAdmin')

  const updated = clone(room)

  switch (action.type) {
    case 'buyIn': {
      if (!isActive(room)) throw new RoomActionError('gameEnded')
      if (!finite(action.amount) || action.amount <= 0) throw new RoomActionError('invalidAmount')
      if (room.buyInTimeline.some((e) => e.id === action.eventId)) return room
      const existing = updated.players.find((p) => p.id === action.playerId)
      if (existing) existing.name = action.playerName
      else
        updated.players.push({
          id: action.playerId, name: action.playerName, avatar: action.avatar,
          totalBuyIn: 0, buyInCount: 0, profitLoss: 0,
        })
      updated.buyInTimeline.push({
        id: action.eventId, playerName: action.playerName, timestamp: now, amount: action.amount,
        cumulativeTotal: 0, isCashOut: false, playerId: action.playerId, recordedBy: actorName,
      })
      break
    }
    case 'cashOut': {
      if (!isActive(room)) throw new RoomActionError('gameEnded')
      if (!finite(action.amount) || action.amount < 0) throw new RoomActionError('invalidAmount')
      const player = room.players.find((p) => p.id === action.playerId)
      if (!player) throw new RoomActionError('unknownPlayer')
      if (player.cashOut === action.amount) return room
      setCashOut(updated, action.playerId, action.amount, now, actorName)
      break
    }
    case 'endGame': {
      if (!isActive(room)) throw new RoomActionError('gameEnded')
      for (const playerId of Object.keys(action.finalCashOuts).sort()) {
        const amount = action.finalCashOuts[playerId] ?? 0
        if (!finite(amount) || amount < 0) throw new RoomActionError('invalidAmount')
        if (!room.players.some((p) => p.id === playerId)) throw new RoomActionError('unknownPlayer')
        setCashOut(updated, playerId, amount, now, actorName)
      }
      updated.status = 'completed'
      updated.endedAt = now
      break
    }
    case 'reopen': {
      if (isActive(room)) return room
      updated.buyInTimeline = updated.buyInTimeline.filter((e) => !isFinalCount(e, room))
      updated.status = 'active'
      delete updated.endedAt
      updated.settlement = []
      break
    }
    case 'addAdmin': {
      if (isAdmin(room, action.uid) && room.adminNames?.[action.uid] === action.name) return room
      const ids = room.adminIds ? [...room.adminIds] : [room.hostId]
      if (!ids.includes(action.uid)) ids.push(action.uid)
      updated.adminIds = ids
      updated.adminNames = { ...(room.adminNames ?? {}), [action.uid]: action.name }
      break
    }
    case 'removeAdmin': {
      if (uid !== room.hostId) throw new RoomActionError('notHost')
      if (action.uid === room.hostId) throw new RoomActionError('cannotRemoveHost')
      if (!(room.adminIds ?? []).includes(action.uid)) return room
      updated.adminIds = (room.adminIds ?? []).filter((id) => id !== action.uid)
      if (updated.adminNames) delete updated.adminNames[action.uid]
      break
    }
  }

  recompute(updated)
  if (action.type === 'endGame') {
    updated.settlement = settlementTransfers(updated.players).map((t) => ({ id: uuid(), ...t }))
  }
  updated.updatedAt = now
  updated.updatedBy = uid
  return updated
}

/** Rebuilds pot, running totals and per-player numbers from the timeline. */
export function recompute(room: GameRoom): void {
  const ordered = room.buyInTimeline
    .map((e, i) => ({ e, i }))
    .sort((a, b) => a.e.timestamp.getTime() - b.e.timestamp.getTime() || a.i - b.i)
    .map(({ e }) => e)

  let cumulative = 0
  room.buyInTimeline = ordered.map((e) => {
    cumulative += e.isCashOut === true ? -e.amount : e.amount
    return { ...e, cumulativeTotal: cumulative }
  })
  room.totalPot = cumulative

  room.players = room.players.map((p) => {
    const events = room.buyInTimeline.filter((e) => e.playerId === p.id)
    const buyIns = events.filter((e) => e.isCashOut !== true)
    const cashOuts = events.filter((e) => e.isCashOut === true)
    const totalBuyIn = buyIns.reduce((s, e) => s + e.amount, 0)
    const cashOut = cashOuts.length ? cashOuts[cashOuts.length - 1].amount : undefined
    const next: PlayerSnapshot = { ...p, totalBuyIn, buyInCount: buyIns.length, profitLoss: (cashOut ?? 0) - totalBuyIn }
    if (cashOut === undefined) delete next.cashOut
    else next.cashOut = cashOut
    return next
  })
}

/** A cash-out recorded by ending the game (final chip count). */
export function isFinalCount(e: BuyInEvent, room: GameRoom): boolean {
  if (e.isCashOut !== true || isActive(room) || !room.endedAt) return false
  return Math.abs(e.timestamp.getTime() - room.endedAt.getTime()) < FINAL_COUNT_TOLERANCE_MS
}

function setCashOut(room: GameRoom, playerId: string, amount: number, now: Date, actorName?: string) {
  const id = cashOutEventId(playerId)
  const name = room.players.find((p) => p.id === playerId)?.name ?? 'Unknown'
  room.buyInTimeline = room.buyInTimeline.filter((e) => e.id !== id)
  room.buyInTimeline.push({
    id, playerName: name, timestamp: now, amount, cumulativeTotal: 0, isCashOut: true, playerId, recordedBy: actorName,
  })
}

/** Greedy largest-debtor / largest-creditor match (SettlementCalculator.swift). */
export function settlementTransfers(players: { name: string; profitLoss: number }[]) {
  const debtors: { name: string; amount: number }[] = []
  const creditors: { name: string; amount: number }[] = []
  for (const p of players) {
    if (p.profitLoss < -0.01) debtors.push({ name: p.name, amount: Math.abs(p.profitLoss) })
    else if (p.profitLoss > 0.01) creditors.push({ name: p.name, amount: p.profitLoss })
  }
  debtors.sort((a, b) => b.amount - a.amount)
  creditors.sort((a, b) => b.amount - a.amount)
  const transfers: { from: string; to: string; amount: number }[] = []
  let i = 0
  let j = 0
  while (i < debtors.length && j < creditors.length) {
    const amount = Math.min(debtors[i].amount, creditors[j].amount)
    transfers.push({ from: debtors[i].name, to: creditors[j].name, amount })
    debtors[i].amount -= amount
    creditors[j].amount -= amount
    if (debtors[i].amount < 0.01) i++
    if (creditors[j].amount < 0.01) j++
  }
  return transfers
}
