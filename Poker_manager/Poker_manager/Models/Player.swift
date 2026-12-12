
import Foundation
import SwiftData

@Model
final class Player {
    var id: UUID
    var name: String
    var avatar: String // SF Symbol name
    var createdAt: Date
    var groupId: String = "local"
    /// Hidden from pickers and the Players list but kept so past games
    /// still show this player's results. Set instead of deleting a player
    /// who has history, because deleting would erase their sessions.
    var isArchived: Bool = false
    
    @Relationship(deleteRule: .cascade, inverse: \PlayerSession.player)
    var sessions: [PlayerSession] = []
    
    init(name: String, avatar: String = "person.crop.circle.fill", groupId: String = "local") {
        self.id = UUID()
        self.name = name
        self.avatar = avatar
        self.createdAt = Date()
        self.groupId = groupId
    }
}

extension Player {
    /// Remove a player from the list without touching past games: players
    /// with history are archived, players who never played are deleted.
    func remove(from context: ModelContext) {
        if sessions.isEmpty {
            context.delete(self)
        } else {
            isArchived = true
        }
    }
}
