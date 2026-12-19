// Mirrors Tests/PokerLiveCoreTests (Swift) so the web port behaves the same
// as the iPhone app on the shared room document.
import { describe, expect, it } from 'vitest'
import { parseJoinCode } from './joinCode'
import { type GameRoom, newRoom } from './models'
import { type RoomAction, applyAction, cashOutEventId, isFinalCount, recompute } from './reducer'
import { leaderboard, sharedGameFromRoom, sharedGameId } from './sharedGame'
import { money, signedMoney } from './money'

const host = 'host-uid'
const coAdmin = 'coadmin-uid'
const viewer = 'viewer-uid'
const t0 = new Date(1_790_000_000_000)
const at = (s: number) => new Date(t0.getTime() + s * 1000)
const makeRoom = () => newRoom('123456', host, t0)
const buyIn = (eventId: string, playerId: string, playerName: string, amount: number): RoomAction => ({
  type: 'buyIn', eventId, playerId, playerName, avatar: 'person', amount,
})
function run(actions: [RoomAction, string][], room: GameRoom = makeRoom()) {
  actions.forEach(([a, uid], i) => (room = applyAction(a, room, uid, uid, at(i + 1))))
  return room
}

describe('JoinCode.parse', () => {
  const g = (code: string) => ({ kind: 'group', code })
  const game = (code: string) => ({ kind: 'game', code })
  it.each([
    ['A3F29X', g('A3F29X')],
    ['  a3f29x \n', g('A3F29X')],
    ['A3F-29X', g('A3F29X')],
    ['a3f 29x', g('A3F29X')],
    ['ABCDEF', g('ABCDEF')],
    ['123456', game('123456')],
    ['123 456', game('123456')],
    ['123-456', game('123456')],
    ['234567', game('234567')],
    ['100100', game('100100')],
    ['Join my poker group "Friday Night" using code: A3F29X', g('A3F29X')],
    ['Join my poker group "Friday Night" on All-In Poker Manager. Code: A3F29X', g('A3F29X')],
    ['Join my poker group "Code Monkeys 2025" on All-In Poker Manager. Code: ABCDEF', g('ABCDEF')],
    ['Watch my poker game live on All-In Poker Manager. Game code: 123456', game('123456')],
    ['Game code: 123 456. See you there!', game('123456')],
    ['allinpoker://join/A3F29X', g('A3F29X')],
    ['allinpoker://join/123456', game('123456')],
    ['https://example.com/join/a3f29x?ref=share', g('A3F29X')],
    ['https://dandanamiel-dot.github.io/join/?c=A3F29X', g('A3F29X')],
    ['https://dandanamiel-dot.github.io/join/?c=a3f29x', g('A3F29X')],
    ['https://dandanamiel-dot.github.io/join/?c=123456', game('123456')],
    ['https://dandanamiel-dot.github.io/join?code=A3F29X&x=1', g('A3F29X')],
    ['allinpoker://join?c=A3F29X', g('A3F29X')],
    ['Join here: https://dandanamiel-dot.github.io/join/?c=A3F29X.', g('A3F29X')],
    ['Join my poker group "Friday Night" on All-In Poker Manager: https://dandanamiel-dot.github.io/join/?c=A3F29X (code A3F29X)', g('A3F29X')],
    ['Watch my poker game live on All-In Poker Manager: https://dandanamiel-dot.github.io/join/?c=123456 (game code 123456)', game('123456')],
    ['https://allin-poker.vercel.app/join/A3F29X', g('A3F29X')],
    ['Room 123 456', game('123456')],
    ['Room #12-34-56', game('123456')],
    ['hey, join us with A3F29X tonight', g('A3F29X')],
    ['hey, join us with ABCDEF tonight', g('ABCDEF')],
  ])('%s', (text, expected) => expect(parseJoinCode(text)).toEqual(expected))

  it.each(['', '   ', 'A3F29', 'A3F29XY', '12345', '1234567', 'A0F29X', 'A1F29X', 'ABCDEI', 'ABCDEO', 'A3F29!', 'hello there', 'come and play please', 'Join the game!'])(
    'rejects %j',
    (text) => expect(parseJoinCode(text)).toBeNull(),
  )
})

describe('RoomReducer', () => {
  it('buy-ins update pot, players and timeline', () => {
    const room = run([
      [buyIn('b1', 'p1', 'Dan', 100), host],
      [buyIn('b2', 'p2', 'Avi', 50), host],
      [buyIn('b3', 'p1', 'Dan', 100), host],
    ])
    expect(room.totalPot).toBe(250)
    expect(room.players.map((p) => p.name)).toEqual(['Dan', 'Avi'])
    expect(room.players[0]).toMatchObject({ totalBuyIn: 200, buyInCount: 2, profitLoss: -200 })
    expect(room.buyInTimeline.map((e) => e.cumulativeTotal)).toEqual([100, 150, 250])
    expect(room.buyInTimeline.at(-1)?.recordedBy).toBe(host)
    expect(room.updatedBy).toBe(host)
  })

  it('ignores a replayed buy-in', () => {
    const once = run([[buyIn('b1', 'p1', 'Dan', 100), host]])
    expect(applyAction(buyIn('b1', 'p1', 'Dan', 100), once, host, undefined, at(60))).toBe(once)
  })

  it('mid-game cash-out and correction', () => {
    let room = run([
      [buyIn('b1', 'p1', 'Dan', 100), host],
      [{ type: 'cashOut', playerId: 'p1', amount: 180 }, host],
    ])
    expect(room.players[0]).toMatchObject({ cashOut: 180, profitLoss: 80 })
    expect(room.totalPot).toBe(-80)
    room = applyAction({ type: 'cashOut', playerId: 'p1', amount: 150 }, room, host, host, at(10))
    expect(room.players[0].cashOut).toBe(150)
    expect(room.buyInTimeline.filter((e) => e.isCashOut)).toHaveLength(1)
  })

  it('rejects unknown players, bad amounts and viewers', () => {
    const room = run([[buyIn('b1', 'p1', 'Dan', 100), host]])
    expect(() => applyAction({ type: 'cashOut', playerId: 'nope', amount: 1 }, room, host, host, t0)).toThrow("isn't in this game")
    expect(() => applyAction(buyIn('b2', 'p1', 'Dan', 0), room, host, host, t0)).toThrow('valid amount')
    expect(() => applyAction(buyIn('b2', 'p1', 'Dan', NaN), room, host, host, t0)).toThrow('valid amount')
    expect(() => applyAction({ type: 'cashOut', playerId: 'p1', amount: -1 }, room, host, host, t0)).toThrow('valid amount')
    expect(() => applyAction(buyIn('b2', 'p1', 'Dan', 10), room, viewer, viewer, t0)).toThrow("Only the game's admins")
  })

  it('co-admins can add admins but not remove them; host cannot be removed', () => {
    let room = run([[{ type: 'addAdmin', uid: coAdmin, name: 'Avi' }, host]])
    room = applyAction({ type: 'addAdmin', uid: viewer, name: 'Noa' }, room, coAdmin, 'Avi', at(5))
    expect(room.adminIds).toEqual([host, coAdmin, viewer])
    expect(() => applyAction({ type: 'removeAdmin', uid: viewer }, room, coAdmin, 'Avi', at(6))).toThrow('Only the host')
    expect(() => applyAction({ type: 'removeAdmin', uid: host }, room, host, 'Dan', at(6))).toThrow("can't be removed")
    room = applyAction({ type: 'removeAdmin', uid: viewer }, room, host, 'Dan', at(7))
    expect(room.adminIds).toEqual([host, coAdmin])
    expect(room.adminNames?.[viewer]).toBeUndefined()
  })

  it('two admins at once both count, same timestamp keeps arrival order', () => {
    const base = run([[{ type: 'addAdmin', uid: coAdmin, name: 'Avi' }, host]])
    const first = applyAction(buyIn('h1', 'p1', 'Dan', 100), base, host, undefined, t0)
    const merged = applyAction(buyIn('c1', 'p2', 'Avi', 50), first, coAdmin, undefined, t0)
    expect(merged.buyInTimeline.map((e) => e.id)).toEqual(['h1', 'c1'])
    expect(merged.totalPot).toBe(150)
  })

  it('ended game rejects changes until re-opened', () => {
    let room = run([
      [buyIn('b1', 'p1', 'Dan', 100), host],
      [{ type: 'endGame', finalCashOuts: { p1: 100 } }, host],
    ])
    expect(() => applyAction(buyIn('b2', 'p1', 'Dan', 100), room, host, undefined, t0)).toThrow('already ended')
    room = applyAction({ type: 'reopen' }, room, host, undefined, at(100))
    expect(room.status).toBe('active')
    expect(room.endedAt).toBeUndefined()
    expect(room.settlement).toEqual([])
  })

  it('re-open clears final counts but keeps mid-game cash-outs', () => {
    let room = run([
      [{ type: 'addAdmin', uid: coAdmin, name: 'Avi' }, host],
      [buyIn('b1', 'p1', 'Dan', 100), host],
      [buyIn('b2', 'p2', 'Avi', 100), host],
      [buyIn('b3', 'p3', 'Noa', 100), host],
      [{ type: 'cashOut', playerId: 'p1', amount: 40 }, host],
      [{ type: 'endGame', finalCashOuts: { p2: 200, p3: 60 } }, coAdmin],
    ])
    const final = room.buyInTimeline.find((e) => e.id === cashOutEventId('p2'))!
    const mid = room.buyInTimeline.find((e) => e.id === cashOutEventId('p1'))!
    expect(isFinalCount(final, room)).toBe(true)
    expect(isFinalCount(mid, room)).toBe(false)
    expect(room.settlement.map(({ from, to, amount }) => ({ from, to, amount }))).toEqual([
      { from: 'Dan', to: 'Avi', amount: 60 },
      { from: 'Noa', to: 'Avi', amount: 40 },
    ])

    room = applyAction({ type: 'reopen' }, room, coAdmin, undefined, at(100))
    expect(room.players.map((p) => p.cashOut)).toEqual([40, undefined, undefined])
    expect(room.totalPot).toBe(260)
    room = applyAction({ type: 'endGame', finalCashOuts: { p2: 150, p3: 110 } }, room, host, undefined, at(200))
    expect(room.players.map((p) => p.profitLoss)).toEqual([-60, 50, 10])
    expect(room.totalPot).toBe(0)
  })

  it('legacy rooms are read-only', () => {
    const legacy = { ...makeRoom(), schemaVersion: undefined, adminIds: undefined }
    expect(() => applyAction(buyIn('b1', 'p1', 'Dan', 100), legacy, host, undefined, t0)).toThrow('older version')
  })

  it('recompute sorts the timeline', () => {
    const room = makeRoom()
    room.players = [{ id: 'p1', name: 'Dan', avatar: 'person', totalBuyIn: 0, buyInCount: 0, profitLoss: 0 }]
    room.buyInTimeline = [
      { id: 'late', playerName: 'Dan', timestamp: at(20), amount: 50, cumulativeTotal: 0, isCashOut: false, playerId: 'p1' },
      { id: 'early', playerName: 'Dan', timestamp: t0, amount: 100, cumulativeTotal: 0, isCashOut: false, playerId: 'p1' },
    ]
    recompute(room)
    expect(room.buyInTimeline.map((e) => e.id)).toEqual(['early', 'late'])
    expect(room.buyInTimeline.map((e) => e.cumulativeTotal)).toEqual([100, 150])
  })
})

describe('shared history', () => {
  it('uses the same document id as the iPhone (room-CODE-seconds)', () => {
    expect(sharedGameId('123456', new Date(1_790_000_000_999))).toBe('room-123456-1790000000')
  })

  it('converts a finished room; final counts have no time, mid-game cash-outs do', () => {
    const room = { ...run([
      [buyIn('b1', 'p1', 'Dan', 100), host],
      [buyIn('b2', 'p2', 'Avi', 100), host],
      [{ type: 'cashOut', playerId: 'p1', amount: 30 }, host],
      [{ type: 'endGame', finalCashOuts: { p2: 170 } }, host],
    ]), groupId: 'ABCDEF' }
    const game = sharedGameFromRoom(room, 'ABCDEF', host, host, at(10))
    expect(game.id).toBe('room-123456-1790000000')
    expect(game.players.map((p) => p.name)).toEqual(['Dan', 'Avi'])
    expect(game.buyIns.map((b) => b.id)).toEqual(['b1', 'b2'])
    expect(game.cashOuts[0]).toEqual({ playerId: 'p1', amount: 30, timestamp: at(3) })
    expect(game.cashOuts[1]).toEqual({ playerId: 'p2', amount: 170 })
    expect(leaderboard([game]).map((r) => [r.name, r.net])).toEqual([['Avi', 70], ['Dan', -70]])
  })
})

describe('money', () => {
  it('formats like the iPhone', () => {
    expect(money(150, '₪')).toBe('₪150')
    expect(money(-50, '₪')).toBe('-₪50')
    expect(money(150000, '$')).toBe('$150,000')
    expect(money(12.5, '$')).toBe('$12.50')
    expect(signedMoney(50, '₪')).toBe('+₪50')
    expect(signedMoney(0.001, '₪')).toBe('₪0')
  })
})
