import Foundation
import SwiftData

/// Saves a finished live game into this phone's history, for co-admins and
/// viewers who didn't host it.
enum RoomHistoryImporter {

    static func hasSaved(roomCode: String, in context: ModelContext) -> Bool {
        let code: String? = roomCode
        let descriptor = FetchDescriptor<GameSession>(predicate: #Predicate { $0.roomCode == code })
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    /// Returns the saved game, or nil if this room was already saved.
    @discardableResult
    static func save(_ room: GameRoom, groupId: String, in context: ModelContext) throws -> GameSession? {
        guard !hasSaved(roomCode: room.roomCode, in: context) else { return nil }

        let gId = groupId
        let knownPlayers = (try? context.fetch(FetchDescriptor<Player>(predicate: #Predicate { $0.groupId == gId }))) ?? []

        let session = GameSession(groupId: groupId)
        session.date = room.createdAt
        session.roomCode = room.roomCode
        session.status = room.isActive ? .active : .completed
        session.endedAt = room.endedAt ?? room.lastActivity
        if GroupHistorySync.isShared(groupId) {
            // Same id the host's phone uploads this game under, so the
            // group ends up with one copy (see SharedGame.documentId)
            session.sharedGameId = SharedGame.documentId(localId: session.id.uuidString,
                                                         roomCode: room.roomCode,
                                                         createdAt: room.createdAt)
        }

        for snapshot in room.players {
            let player: Player
            if let known = knownPlayers.first(where: { $0.id.uuidString == snapshot.id })
                ?? knownPlayers.first(where: { $0.name.caseInsensitiveCompare(snapshot.name) == .orderedSame }) {
                player = known
            } else {
                player = Player(name: snapshot.name, avatar: snapshot.avatar, groupId: groupId)
                context.insert(player)
            }

            let ps = PlayerSession(player: player)
            for event in room.buyInTimeline where event.playerId == snapshot.id && event.isCashOut != true {
                let buyIn = ps.addBuyIn(amount: event.amount)
                buyIn.id = UUID(uuidString: event.id) ?? UUID()
                buyIn.timestamp = event.timestamp
            }
            ps.cashOut = snapshot.cashOut
            // Final counts from End Game have no cash-out time, as on the host's phone
            if let cashOutEvent = room.buyInTimeline.first(where: { $0.id == RoomReducer.cashOutEventId(for: snapshot.id) }),
               !RoomReducer.isFinalCount(cashOutEvent, in: room) {
                ps.cashOutTime = cashOutEvent.timestamp
            }
            if let first = ps.buyIns.map(\.timestamp).min() {
                ps.joinedAt = first
            }
            session.playerSessions.append(ps)
        }

        context.insert(session)
        try context.save()
        return session
    }
}
