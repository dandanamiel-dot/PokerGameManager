import Foundation

// MARK: - Shared group history
//
// A finished group game, stored at groups/{groupId}/games/{id} so every
// member of the group sees the same History, Players and Leaderboard. Each
// phone still keeps its own SwiftData copy (GroupHistorySync keeps the two in
// step); this file only holds the document shape and the pure rules for
// merging, so they can be tested with `swift test`.

nonisolated struct SharedGame: Codable, Equatable, Identifiable, Sendable {
    static let currentSchemaVersion = 1
    /// Same limits as firestore.rules.
    static let maxPlayers = 50
    static let maxBuyIns = 1000
    static let maxNotesLength = 2000

    var id: String
    var groupId: String
    /// When the game started (the local GameSession.date).
    var createdAt: Date
    var endedAt: Date?
    /// uid of the phone that first uploaded the game. Never changes.
    var createdBy: String
    /// Last change, used for last-writer-wins between phones.
    var updatedAt: Date
    var updatedBy: String
    var roomCode: String?
    var notes: String?
    /// Tombstone: the game was deleted for the whole group.
    var deleted: Bool
    var players: [SharedGamePlayer]
    var buyIns: [SharedBuyIn]
    var cashOuts: [SharedCashOut]
    var schemaVersion: Int

    init(id: String,
         groupId: String,
         createdAt: Date,
         endedAt: Date? = nil,
         createdBy: String,
         updatedAt: Date,
         updatedBy: String,
         roomCode: String? = nil,
         notes: String? = nil,
         deleted: Bool = false,
         players: [SharedGamePlayer] = [],
         buyIns: [SharedBuyIn] = [],
         cashOuts: [SharedCashOut] = [],
         schemaVersion: Int = SharedGame.currentSchemaVersion) {
        self.id = id
        self.groupId = groupId
        self.createdAt = createdAt
        self.endedAt = endedAt
        self.createdBy = createdBy
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
        self.roomCode = roomCode
        self.notes = notes
        self.deleted = deleted
        self.players = players
        self.buyIns = buyIns
        self.cashOuts = cashOuts
        self.schemaVersion = schemaVersion
    }

    enum CodingKeys: String, CodingKey {
        case id, groupId, createdAt, endedAt, createdBy, updatedAt, updatedBy
        case roomCode, notes, deleted, players, buyIns, cashOuts, schemaVersion
    }

    /// Lenient about fields a tombstone or a future version might leave out.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        groupId = try c.decode(String.self, forKey: .groupId)
        let created = try c.decode(Date.self, forKey: .createdAt)
        let creator = try c.decode(String.self, forKey: .createdBy)
        createdAt = created
        endedAt = try c.decodeIfPresent(Date.self, forKey: .endedAt)
        createdBy = creator
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? created
        updatedBy = try c.decodeIfPresent(String.self, forKey: .updatedBy) ?? creator
        roomCode = try c.decodeIfPresent(String.self, forKey: .roomCode)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        players = try c.decodeIfPresent([SharedGamePlayer].self, forKey: .players) ?? []
        buyIns = try c.decodeIfPresent([SharedBuyIn].self, forKey: .buyIns) ?? []
        cashOuts = try c.decodeIfPresent([SharedCashOut].self, forKey: .cashOuts) ?? []
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
    }
}

nonisolated struct SharedGamePlayer: Codable, Equatable, Identifiable, Sendable {
    /// The uploading phone's Player id. Other phones match by id, then by name.
    var id: String
    var name: String
    var avatar: String
}

nonisolated struct SharedBuyIn: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var playerId: String
    var amount: Double
    var timestamp: Date
}

nonisolated struct SharedCashOut: Codable, Equatable, Sendable {
    var playerId: String
    var amount: Double
    /// Set for a mid-game cash-out; nil for a final chip count at the end.
    var timestamp: Date?
}

// MARK: - Ids

extension SharedGame {

    /// Document id for a local game. Games that were a live room get the same
    /// id on the host's and every co-admin's or viewer's phone (room codes are
    /// reused after a while, so the start time is part of it). Other games
    /// use the uploading phone's GameSession id.
    static func documentId(localId: String, roomCode: String?, createdAt: Date) -> String {
        if let code = roomCode?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty {
            let seconds = Int(createdAt.timeIntervalSince1970.rounded(.down))
            return sanitize("room-\(code)-\(seconds)")
        }
        return sanitize(localId)
    }

    /// Firestore document ids can't contain "/".
    private static func sanitize(_ id: String) -> String {
        id.replacingOccurrences(of: "/", with: "-")
    }

    /// A UUID for an id that came from another phone: the id itself if it is
    /// a UUID, otherwise one derived from it, the same on every phone.
    static func stableUUID(for id: String) -> UUID {
        if let uuid = UUID(uuidString: id) { return uuid }

        // Two FNV-1a style hashes give 128 bits.
        var h1: UInt64 = 0xcbf2_9ce4_8422_2325
        var h2: UInt64 = 0x8422_2325_cbf2_9ce4
        let prime: UInt64 = 0x0000_0100_0000_01b3
        for byte in id.utf8 {
            h1 = (h1 ^ UInt64(byte)) &* prime
            h2 = (h2 &* prime) ^ UInt64(byte)
        }
        var b = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 {
            b[i] = UInt8(truncatingIfNeeded: h1 >> (i * 8))
            b[i + 8] = UInt8(truncatingIfNeeded: h2 >> (i * 8))
        }
        b[6] = (b[6] & 0x0F) | 0x50 // version 5 (name-based)
        b[8] = (b[8] & 0x3F) | 0x80 // RFC 4122 variant
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                           b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}

// MARK: - Totals

extension SharedGame {

    var totalPot: Double {
        buyIns.reduce(0) { $0 + $1.amount }
    }

    func totalBuyIn(for playerId: String) -> Double {
        buyIns.filter { $0.playerId == playerId }.reduce(0) { $0 + $1.amount }
    }

    func cashOut(for playerId: String) -> Double? {
        cashOuts.first { $0.playerId == playerId }?.amount
    }

    /// Same as PlayerSession.profitLoss: no cash-out means everything was lost.
    func profitLoss(for playerId: String) -> Double {
        (cashOut(for: playerId) ?? 0) - totalBuyIn(for: playerId)
    }

    func buyIns(for playerId: String) -> [SharedBuyIn] {
        buyIns.filter { $0.playerId == playerId }
    }
}

// MARK: - Timestamps

extension SharedGame {

    /// Firestore keeps microseconds and Date keeps more, so times are rounded
    /// to the millisecond before they are written or compared.
    static func normalizedTimestamp(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
    }

    /// True when `candidate` is later than `reference` by more than rounding.
    static func isNewer(_ candidate: Date, than reference: Date?) -> Bool {
        guard let reference else { return true }
        return candidate.timeIntervalSince(reference) > 0.0005
    }

    /// Copy with every time rounded to the millisecond.
    func normalized() -> SharedGame {
        var copy = self
        copy.createdAt = Self.normalizedTimestamp(createdAt)
        copy.endedAt = endedAt.map(Self.normalizedTimestamp)
        copy.updatedAt = Self.normalizedTimestamp(updatedAt)
        copy.buyIns = buyIns.map {
            var b = $0
            b.timestamp = Self.normalizedTimestamp($0.timestamp)
            return b
        }
        copy.cashOuts = cashOuts.map {
            var c = $0
            c.timestamp = $0.timestamp.map(Self.normalizedTimestamp)
            return c
        }
        return copy
    }

    /// Same game data, ignoring who wrote it, when, and the order of lists.
    func hasSameContent(as other: SharedGame) -> Bool {
        func canonical(_ game: SharedGame) -> SharedGame {
            var g = game.normalized()
            g.createdBy = ""
            g.updatedBy = ""
            g.updatedAt = Date(timeIntervalSince1970: 0)
            g.schemaVersion = 0
            g.players.sort { $0.id < $1.id }
            g.buyIns.sort { $0.id < $1.id }
            g.cashOuts.sort { $0.playerId < $1.playerId }
            return g
        }
        return canonical(self) == canonical(other)
    }
}

// MARK: - Merge rules

/// What this phone knows about its own copy of a shared game.
nonisolated struct SharedGameLocalState: Equatable, Sendable {
    /// The local game is being played (or was re-opened) on this phone.
    var isActive: Bool
    /// updatedAt of the shared version this copy last matched.
    var syncedAt: Date?
    /// Time of a local change that hasn't reached the server yet.
    var dirtyAt: Date?

    init(isActive: Bool = false, syncedAt: Date? = nil, dirtyAt: Date? = nil) {
        self.isActive = isActive
        self.syncedAt = syncedAt
        self.dirtyAt = dirtyAt
    }
}

nonisolated enum SharedGameDownloadDecision: Equatable, Sendable {
    case skip
    case applyRemote
    case deleteLocal
}

nonisolated enum SharedGameUploadDecision: Equatable, Sendable {
    case write
    /// The server already has this content; just remember it's in sync.
    case alreadyInSync
    /// The server's copy wins; it is applied by the download side.
    case skipRemoteNewer
}

extension SharedGame {

    /// What to do with a game that arrived from the server. Last writer wins
    /// by updatedAt; a game being played here is left alone until it ends.
    static func downloadDecision(local: SharedGameLocalState?, remote: SharedGame) -> SharedGameDownloadDecision {
        guard let local else {
            return remote.deleted ? .skip : .applyRemote
        }
        if local.isActive { return .skip }
        if let dirtyAt = local.dirtyAt, !isNewer(remote.updatedAt, than: dirtyAt) {
            return .skip // our own unsent change is newer; it will be uploaded
        }
        if !isNewer(remote.updatedAt, than: local.syncedAt) {
            return .skip // already have this version (or it's our own echo)
        }
        return remote.deleted ? .deleteLocal : .applyRemote
    }

    /// Whether to write this phone's copy. `isEdit` is a change made here
    /// (game ended, edited); otherwise it's a first upload of an old game,
    /// which never overwrites a copy someone else already shared.
    static func uploadDecision(local: SharedGame, isEdit: Bool, remote: SharedGame?) -> SharedGameUploadDecision {
        guard let remote else { return .write }
        if local.hasSameContent(as: remote) { return .alreadyInSync }
        if isEdit && !isNewer(remote.updatedAt, than: local.updatedAt) { return .write }
        return .skipRemoteNewer
    }

    /// Whether the document fits the size limits in firestore.rules.
    var isWithinLimits: Bool {
        players.count <= Self.maxPlayers
            && buyIns.count <= Self.maxBuyIns
            && cashOuts.count <= Self.maxPlayers
            && (notes?.unicodeScalars.count ?? 0) <= Self.maxNotesLength
    }
}
