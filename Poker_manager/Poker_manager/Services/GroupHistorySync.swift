import Foundation
import SwiftData
import Combine
import FirebaseFirestore

/// Keeps a group's finished games the same on every member's phone.
///
/// Finished games are stored at groups/{groupId}/games/{id} (see SharedGame).
/// The screens keep reading SwiftData; this class copies the group's games
/// into SwiftData while the group is open, and uploads games that end or
/// change on this phone. Quick Start ("local") games never leave the phone,
/// and games still being played stay in their live room until they end.
///
/// Conflicts are last-writer-wins by updatedAt. A game downloaded from the
/// group is marked as synced, so it is never uploaded again unless it is
/// changed here (ended, edited).
final class GroupHistorySync {

    static let shared = GroupHistorySync()

    private lazy var db = Firestore.firestore()

    /// Group being synced, if any.
    private(set) var groupId: String?
    private var modelContext: ModelContext?
    private var listener: ListenerRegistration?
    private var authWait: AnyCancellable?
    /// Latest copy of each of the group's games, from the listener.
    private var remoteGames: [String: SharedGame] = [:]
    /// Set once the listener has heard from the server, so we know which
    /// games already exist there (and who created them).
    private var hasServerSnapshot = false

    private init() {}

    /// Only real groups are shared.
    static func isShared(_ groupId: String) -> Bool {
        groupId != "local" && !groupId.isEmpty && !groupId.contains("/")
    }

    /// The game's id in the group's history.
    static func sharedId(for session: GameSession) -> String {
        session.sharedGameId ?? SharedGame.documentId(localId: session.id.uuidString,
                                                      roomCode: session.roomCode,
                                                      createdAt: session.date)
    }

    // MARK: - Start / Stop

    /// Start syncing a group's history. Safe to call repeatedly.
    func start(groupId: String, modelContext: ModelContext) {
        guard Self.isShared(groupId) else {
            stop()
            return
        }
        if self.groupId == groupId && (listener != nil || authWait != nil) {
            self.modelContext = modelContext
            return
        }

        stop()
        self.groupId = groupId
        self.modelContext = modelContext

        // Anonymous sign-in may still be running at launch.
        guard FirebaseService.shared.currentUserId != nil else {
            authWait = FirebaseService.shared.$currentUserId
                .compactMap { $0 }
                .first()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    guard let self, self.groupId == groupId else { return }
                    self.authWait = nil
                    self.listen(groupId: groupId)
                }
            return
        }
        listen(groupId: groupId)
    }

    /// Stop syncing. With a group id, only stops if that group is the one
    /// being synced (so a screen going away can't stop the next one's sync).
    func stop(groupId: String? = nil) {
        if let groupId, groupId != self.groupId { return }
        listener?.remove()
        listener = nil
        authWait = nil
        self.groupId = nil
        modelContext = nil
        remoteGames = [:]
        hasServerSnapshot = false
    }

    private func gamesCollection(_ groupId: String) -> CollectionReference {
        db.collection("groups").document(groupId).collection("games")
    }

    private func listen(groupId: String) {
        listener?.remove()
        // Metadata changes too: when the local cache is already current the
        // server sends no new documents, only a metadata update that says the
        // data is confirmed. Without it hasServerSnapshot never turns true
        // after a restart and finished games never upload.
        listener = gamesCollection(groupId).addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
            if let error {
                print("Group history listener failed: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    guard let self, self.groupId == groupId else { return }
                    // The listener is dead; the next start() makes a new one.
                    self.listener = nil
                }
                return
            }
            guard let snapshot else { return }
            let games = snapshot.documents.compactMap { try? $0.data(as: SharedGame.self) }
            let fromCache = snapshot.metadata.isFromCache
            let metadataOnly = snapshot.documentChanges.isEmpty
            DispatchQueue.main.async {
                guard let self, self.groupId == groupId else { return }
                self.handle(games, fromCache: fromCache, metadataOnly: metadataOnly)
            }
        }
    }

    private func handle(_ games: [SharedGame], fromCache: Bool, metadataOnly: Bool) {
        // A metadata-only update has the same documents; skip re-applying them.
        if !metadataOnly || remoteGames.isEmpty {
            remoteGames = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            applyRemote(games)
        }
        if !fromCache && !hasServerSnapshot {
            hasServerSnapshot = true
            uploadPending()
        }
    }

    // MARK: - Upload

    /// Share a game that ended or changed on this phone. `isEdit` false is
    /// for a copy saved from someone else's live game: it never overwrites
    /// what the group already has.
    func upload(_ session: GameSession, context: ModelContext, isEdit: Bool = true) {
        guard Self.isShared(session.groupId), session.status == .completed else { return }
        if session.sharedGameId == nil {
            session.sharedGameId = Self.sharedId(for: session)
        }
        if isEdit {
            // Remembered until the upload lands, so it's retried if offline
            session.sharedDirtyAt = SharedGame.normalizedTimestamp(Date())
        }
        save(context)
        push(session)
    }

    /// Upload every finished game of this group that the group doesn't have
    /// yet, or that changed here while offline.
    private func uploadPending() {
        guard let context = modelContext, let gid = groupId else { return }
        let pending = fetchSessions(groupId: gid, in: context).filter {
            $0.status == .completed && ($0.sharedSyncedAt == nil || $0.sharedDirtyAt != nil)
        }
        guard !pending.isEmpty else { return }

        var assigned = false
        for session in pending where session.sharedGameId == nil {
            session.sharedGameId = Self.sharedId(for: session)
            assigned = true
        }
        if assigned { save(context) }

        for session in pending {
            push(session)
        }
    }

    private func push(_ session: GameSession) {
        // Until the server has answered we don't know whether the game is
        // already shared; uploadPending() runs once it has.
        guard let gid = groupId, gid == session.groupId, hasServerSnapshot,
              session.status == .completed,
              let id = session.sharedGameId,
              let uid = FirebaseService.shared.currentUserId else { return }

        let remote = remoteGames[id]
        let isEdit = session.sharedDirtyAt != nil
        let updatedAt = session.sharedDirtyAt ?? SharedGame.normalizedTimestamp(Date())
        let game = SharedGame(session: session, id: id, createdBy: remote?.createdBy ?? uid,
                              updatedAt: updatedAt, updatedBy: uid)

        switch SharedGame.uploadDecision(local: game, isEdit: isEdit, remote: remote) {
        case .write:
            break
        case .alreadyInSync:
            if let remote {
                session.sharedSyncedAt = remote.updatedAt
                session.sharedDirtyAt = nil
                if let context = modelContext { save(context) }
            }
            return
        case .skipRemoteNewer:
            // The group's copy wins; applyRemote() brings it in.
            return
        }

        guard game.isWithinLimits else {
            print("Game \(id) is too big to share")
            return
        }

        do {
            try gamesCollection(gid).document(id).setData(from: game) { [weak self] error in
                let message = error?.localizedDescription
                DispatchQueue.main.async {
                    self?.didUpload(id: id, updatedAt: updatedAt, errorMessage: message)
                }
            }
            remoteGames[id] = game
        } catch {
            print("Couldn't encode shared game \(id): \(error)")
        }
    }

    private func didUpload(id: String, updatedAt: Date, errorMessage: String?) {
        if let errorMessage {
            // Left marked as pending; retried next time the group opens.
            print("Couldn't share game \(id): \(errorMessage)")
            return
        }
        guard let context = modelContext, let session = fetchSession(sharedGameId: id, in: context) else { return }
        if let dirtyAt = session.sharedDirtyAt, SharedGame.isNewer(dirtyAt, than: updatedAt) {
            // Changed again while this upload was in flight; that one is pending.
        } else {
            session.sharedDirtyAt = nil
        }
        if SharedGame.isNewer(updatedAt, than: session.sharedSyncedAt) {
            session.sharedSyncedAt = updatedAt
        }
        save(context)
    }

    // MARK: - Delete

    /// Delete a game for the whole group. Call before deleting it locally.
    /// Writes a tombstone (any member may) rather than deleting the document,
    /// so phones that were offline still learn about it.
    func markDeleted(_ session: GameSession) {
        let gid = session.groupId
        guard Self.isShared(gid), let uid = FirebaseService.shared.currentUserId else { return }

        let id: String
        if let shared = session.sharedGameId {
            id = shared
        } else if session.status == .completed {
            id = Self.sharedId(for: session)
        } else {
            return // never shared
        }

        var updatedAt = SharedGame.normalizedTimestamp(Date())
        if groupId == gid && hasServerSnapshot {
            guard let remote = remoteGames[id], !remote.deleted else { return } // nothing to delete
            // Must be newer than the current version even if clocks disagree
            if !SharedGame.isNewer(updatedAt, than: remote.updatedAt) {
                updatedAt = SharedGame.normalizedTimestamp(remote.updatedAt.addingTimeInterval(0.001))
            }
        }

        // Fails harmlessly (not found) if the group never had this game.
        gamesCollection(gid).document(id).updateData([
            "deleted": true,
            "updatedAt": Timestamp(date: updatedAt),
            "updatedBy": uid,
            "players": [String](),
            "buyIns": [String](),
            "cashOuts": [String](),
        ]) { error in
            if let error {
                print("Couldn't delete shared game \(id): \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Download

    private func applyRemote(_ games: [SharedGame]) {
        guard let context = modelContext, let gid = groupId, !games.isEmpty else { return }

        // Local copies by shared id. Games saved before sharing existed have
        // no id yet; room games then match by room code and start time.
        let sessions = fetchSessions(groupId: gid, in: context)
        var byId: [String: GameSession] = [:]
        for session in sessions {
            if let shared = session.sharedGameId, byId[shared] == nil {
                byId[shared] = session
            }
        }
        for session in sessions where session.sharedGameId == nil {
            let key = Self.sharedId(for: session)
            if byId[key] == nil {
                byId[key] = session
            }
        }

        var players = fetchPlayers(groupId: gid, in: context)
        var changed = false

        for remote in games where remote.groupId == gid {
            let local = byId[remote.id]
            let state = local.map {
                SharedGameLocalState(isActive: $0.status == .active,
                                     syncedAt: $0.sharedSyncedAt,
                                     dirtyAt: $0.sharedDirtyAt)
            }

            switch SharedGame.downloadDecision(local: state, remote: remote) {
            case .skip:
                continue
            case .deleteLocal:
                if let local {
                    context.delete(local)
                    byId[remote.id] = nil
                    changed = true
                }
            case .applyRemote:
                let session: GameSession
                if let local {
                    session = local
                } else {
                    session = GameSession(groupId: gid)
                    context.insert(session)
                    byId[remote.id] = session
                }
                apply(remote, to: session, groupId: gid, players: &players, context: context)
                changed = true
            }
        }

        if changed { save(context) }
    }

    /// Make a local game match the group's copy.
    private func apply(_ remote: SharedGame, to session: GameSession, groupId gid: String,
                       players: inout [Player], context: ModelContext) {
        session.date = remote.createdAt
        session.endedAt = remote.endedAt ?? remote.updatedAt
        session.notes = remote.notes
        if let code = remote.roomCode {
            session.roomCode = code
        }
        session.status = .completed
        session.sharedGameId = remote.id
        session.sharedSyncedAt = remote.updatedAt
        session.sharedDirtyAt = nil

        var unmatched = session.playerSessions
        for remotePlayer in remote.players {
            let playerUUID = SharedGame.stableUUID(for: remotePlayer.id)
            let ps: PlayerSession
            if let index = unmatched.firstIndex(where: { $0.player?.id == playerUUID })
                ?? unmatched.firstIndex(where: { $0.player?.name.caseInsensitiveCompare(remotePlayer.name) == .orderedSame }) {
                ps = unmatched.remove(at: index)
            } else {
                let player = findOrCreatePlayer(remotePlayer, uuid: playerUUID, groupId: gid,
                                                players: &players, context: context)
                ps = PlayerSession(player: player)
                session.playerSessions.append(ps)
                context.insert(ps)
            }

            syncBuyIns(of: ps, to: remote.buyIns(for: remotePlayer.id), context: context)

            let cashOut = remote.cashOuts.first { $0.playerId == remotePlayer.id }
            ps.cashOut = cashOut?.amount
            ps.cashOutTime = cashOut?.timestamp
            if let first = ps.buyIns.map(\.timestamp).min() {
                ps.joinedAt = first
            }
        }

        // Players taken out of the game on another phone
        for leftover in unmatched {
            session.playerSessions.removeAll { $0 === leftover }
            context.delete(leftover)
        }
    }

    private func syncBuyIns(of ps: PlayerSession, to remoteBuyIns: [SharedBuyIn], context: ModelContext) {
        let wanted = Set(remoteBuyIns.map { SharedGame.stableUUID(for: $0.id) })

        let stale = ps.buyIns.filter { !wanted.contains($0.id) }
        if !stale.isEmpty {
            ps.buyIns.removeAll { !wanted.contains($0.id) }
            for buyIn in stale {
                context.delete(buyIn)
            }
        }

        var seen = Set<UUID>()
        for remoteBuyIn in remoteBuyIns {
            let uuid = SharedGame.stableUUID(for: remoteBuyIn.id)
            guard seen.insert(uuid).inserted else { continue }
            if let existing = ps.buyIns.first(where: { $0.id == uuid }) {
                if existing.amount != remoteBuyIn.amount {
                    existing.amount = remoteBuyIn.amount
                }
                if existing.timestamp != remoteBuyIn.timestamp {
                    existing.timestamp = remoteBuyIn.timestamp
                }
            } else {
                let buyIn = ps.addBuyIn(amount: remoteBuyIn.amount)
                buyIn.id = uuid
                buyIn.timestamp = remoteBuyIn.timestamp
            }
        }
    }

    /// The group's player for someone in a shared game: same id, else same
    /// name, else a new player in the group.
    private func findOrCreatePlayer(_ remote: SharedGamePlayer, uuid: UUID, groupId gid: String,
                                    players: inout [Player], context: ModelContext) -> Player {
        if let known = players.first(where: { $0.id == uuid })
            ?? players.first(where: { $0.name.caseInsensitiveCompare(remote.name) == .orderedSame }) {
            return known
        }
        let player = Player(name: remote.name, avatar: remote.avatar, groupId: gid)
        player.id = uuid
        context.insert(player)
        players.append(player)
        return player
    }

    // MARK: - SwiftData helpers

    private func fetchSessions(groupId: String, in context: ModelContext) -> [GameSession] {
        let gid = groupId
        let descriptor = FetchDescriptor<GameSession>(predicate: #Predicate { $0.groupId == gid })
        return (try? context.fetch(descriptor)) ?? []
    }

    private func fetchSession(sharedGameId: String, in context: ModelContext) -> GameSession? {
        let sid: String? = sharedGameId
        let descriptor = FetchDescriptor<GameSession>(predicate: #Predicate { $0.sharedGameId == sid })
        return (try? context.fetch(descriptor))?.first
    }

    private func fetchPlayers(groupId: String, in context: ModelContext) -> [Player] {
        let gid = groupId
        let descriptor = FetchDescriptor<Player>(predicate: #Predicate { $0.groupId == gid })
        return (try? context.fetch(descriptor)) ?? []
    }

    private func save(_ context: ModelContext) {
        do {
            try context.save()
        } catch {
            print("⚠️ Group history save failed: \(error)")
        }
    }
}

// MARK: - Local game → shared game

extension SharedGame {

    /// The group's copy of a local game.
    init(session: GameSession, id: String, createdBy: String, updatedAt: Date, updatedBy: String) {
        var players: [SharedGamePlayer] = []
        var buyIns: [SharedBuyIn] = []
        var cashOuts: [SharedCashOut] = []
        var seenPlayers = Set<String>()

        for ps in session.playerSessions.sorted(by: { $0.joinedAt < $1.joinedAt }) {
            let playerId = ps.player?.id.uuidString ?? ps.id.uuidString
            let isFirst = seenPlayers.insert(playerId).inserted
            if isFirst {
                players.append(SharedGamePlayer(id: playerId,
                                                name: ps.player?.name ?? "Unknown",
                                                avatar: ps.player?.avatar ?? "person.crop.circle.fill"))
            }
            for buyIn in ps.buyIns.sorted(by: { $0.timestamp < $1.timestamp }) {
                buyIns.append(SharedBuyIn(id: buyIn.id.uuidString,
                                          playerId: playerId,
                                          amount: buyIn.amount,
                                          timestamp: SharedGame.normalizedTimestamp(buyIn.timestamp)))
            }
            if let amount = ps.cashOut, !cashOuts.contains(where: { $0.playerId == playerId }) {
                cashOuts.append(SharedCashOut(playerId: playerId,
                                              amount: amount,
                                              timestamp: ps.cashOutTime.map { SharedGame.normalizedTimestamp($0) }))
            }
        }

        self.init(id: id,
                  groupId: session.groupId,
                  createdAt: SharedGame.normalizedTimestamp(session.date),
                  endedAt: session.endedAt.map { SharedGame.normalizedTimestamp($0) },
                  createdBy: createdBy,
                  updatedAt: SharedGame.normalizedTimestamp(updatedAt),
                  updatedBy: updatedBy,
                  roomCode: session.roomCode,
                  notes: session.notes,
                  deleted: false,
                  players: players,
                  buyIns: buyIns,
                  cashOuts: cashOuts)
    }
}
