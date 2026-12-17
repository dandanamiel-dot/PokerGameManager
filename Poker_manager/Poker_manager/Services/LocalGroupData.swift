import Foundation
import SwiftData

/// Local (SwiftData) data that belongs to a group.
enum LocalGroupData {
    /// A deleted group's games and players move to Quick Start so they stay
    /// reachable on this phone. Games still running are ended, since their
    /// live room is gone.
    static func moveToQuickStart(groupId: String, in context: ModelContext) {
        guard groupId != "local" else { return }
        let gId = groupId
        do {
            let games = try context.fetch(FetchDescriptor<GameSession>(predicate: #Predicate { $0.groupId == gId }))
            for game in games {
                game.groupId = "local"
                game.roomCode = nil
                game.sharedGameId = nil
                game.sharedSyncedAt = nil
                game.sharedDirtyAt = nil
                if game.status == .active {
                    // Cut short by the delete: players still at the table
                    // break even rather than counting as losing everything
                    for ps in game.playerSessions where ps.cashOut == nil {
                        ps.cashOut = ps.totalBuyIn
                    }
                    game.status = .completed
                    game.endedAt = Date()
                    let note = "Ended when the group was deleted."
                    game.notes = [game.notes, note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                }
            }
            let localNames = Set(try context.fetch(FetchDescriptor<Player>(predicate: #Predicate { $0.groupId == "local" })).map { $0.name.lowercased() })
            let players = try context.fetch(FetchDescriptor<Player>(predicate: #Predicate { $0.groupId == gId }))
            for player in players {
                player.groupId = "local"
                // Keep Quick Start's player list free of duplicate names
                if localNames.contains(player.name.lowercased()) {
                    player.isArchived = true
                }
            }
            try context.save()
        } catch {
            print("Failed to move group data to Quick Start: \(error)")
        }
    }
}
