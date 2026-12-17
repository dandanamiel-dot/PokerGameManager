
import SwiftUI
import SwiftData
import Combine

class GameViewModel: ObservableObject {
    @Published var activeSession: GameSession
    @Published var availablePlayers: [Player] = []
    @Published var showSettlementView = false
    @Published var saveError: String?        // Issue 6: surfaced to views for alert

    private var modelContext: ModelContext
    private let groupId: String
    
    init(modelContext: ModelContext, session: GameSession) {
        self.modelContext = modelContext
        self.activeSession = session
        self.groupId = session.groupId
        fetchPlayers()
    }
    
    /// Players you can pick for a buy-in: everyone not archived, plus anyone
    /// already in this game.
    var pickablePlayers: [Player] {
        let inGame = Set(activeSession.playerSessions.compactMap { $0.player?.id })
        return availablePlayers
            .filter { !$0.isArchived || inGame.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    
    func fetchPlayers() {
        let gId = groupId
        do {
            let descriptor = FetchDescriptor<Player>(
                predicate: #Predicate { $0.groupId == gId }
            )
            availablePlayers = try modelContext.fetch(descriptor)
        } catch {
            print("Failed to fetch players: \(error)")
        }
    }
    
    func addBuyIn(player: Player, amount: Double) {
        let buyIn: BuyIn
        if let existingSession = activeSession.playerSessions.first(where: { $0.player?.id == player.id }) {
            buyIn = existingSession.addBuyIn(amount: amount)
        } else {
            let newSession = PlayerSession(player: player)
            buyIn = newSession.addBuyIn(amount: amount)
            activeSession.playerSessions.append(newSession)
            modelContext.insert(newSession)
        }
        saveContext()
        objectWillChange.send()
        publish(.buyIn(eventId: buyIn.id.uuidString, playerId: roomPlayerId(for: player),
                       playerName: player.name, avatar: player.avatar, amount: amount))
    }
    
    /// Buy-in for a player typed by name: reuses a group player with that
    /// name, or adds a new one to the group.
    func addBuyIn(newPlayerName name: String, amount: Double) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let player: Player
        if let existing = availablePlayers.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            existing.isArchived = false
            player = existing
        } else {
            player = Player(name: trimmed, groupId: groupId)
            modelContext.insert(player)
            availablePlayers.append(player)
        }
        addBuyIn(player: player, amount: amount)
    }

    /// Ends the game with the final chip counts from the end-game sheet,
    /// keyed by PlayerSession id. Players still at the table without a count
    /// end with nothing.
    func endGame(finalChipCounts: [String: Double]) {
        for ps in activeSession.playerSessions where ps.cashOutTime == nil {
            ps.cashOut = finalChipCounts[ps.id.uuidString]
        }
        calculateSettlements()
        objectWillChange.send()
    }

    /// Ends the game. Players with a draft cash-out from the end-game sheet
    /// are sent to the live room as their final chip counts.
    func calculateSettlements() {
        // Record it before saving, so it's re-sent even if the app closes now
        markPending("completed")
        activeSession.status = .completed
        activeSession.endedAt = Date()
        saveContext()
        GroupHistorySync.shared.upload(activeSession, context: modelContext)
        publish(.endGame(finalCashOuts: finalCashOuts()))
    }
    
    /// Final chip counts of players who were still at the table, by room id.
    private func finalCashOuts() -> [String: Double] {
        var result: [String: Double] = [:]
        for ps in activeSession.playerSessions where ps.cashOutTime == nil {
            if let player = ps.player, let cashOut = ps.cashOut {
                result[roomPlayerId(for: player)] = cashOut
            }
        }
        return result
    }
    
    func reopenGame() {
        markPending("active")
        activeSession.status = .active
        activeSession.endedAt = nil
        clearFinalCounts()
        saveContext()
        objectWillChange.send()
        publish(.reopen)
    }
    
    /// Final chip counts entered when the game ended are stored as cash-outs
    /// without a time. Re-opening puts those players back at the table so
    /// their counts can be entered again; mid-game cash-outs stay.
    private func clearFinalCounts() {
        for ps in activeSession.playerSessions where ps.cashOutTime == nil && ps.cashOut != nil {
            ps.cashOut = nil
        }
    }
    
    /// Cash out a player mid-game
    func cashOutPlayer(session: PlayerSession, amount: Double) {
        session.cashOut = amount
        session.cashOutTime = Date()
        saveContext()
        objectWillChange.send()
        if let player = session.player {
            publish(.cashOut(playerId: roomPlayerId(for: player), amount: amount))
        }
    }
    
    // MARK: - Live room
    
    /// Remember which room this game is shared in.
    func attachRoom(code: String) {
        activeSession.roomCode = code
        saveContext()
    }
    
    /// Status ("active"/"completed") this phone set on a room with End Game
    /// or Re-open, until the room reports it back. Shared by every view model
    /// (the game screen and LiveGameTabView's observer) so a room snapshot
    /// that is older than our own change never undoes it.
    private static var expectedRoomStatus: [String: String] = [:]
    
    /// End Game / Re-open changes not yet confirmed by the room, by room
    /// code. Saved on the phone so a change still in flight when the app is
    /// closed is sent again on the next launch.
    private static let pendingStatusKey = "pendingRoomStatus"
    
    private static var pendingRoomStatus: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: pendingStatusKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: pendingStatusKey) }
    }
    
    /// Room codes with an End Game or Re-open still waiting to be sent.
    static var roomCodesWithPendingStatus: Set<String> {
        Set(pendingRoomStatus.keys)
    }
    
    private func markPending(_ status: String) {
        guard let code = activeSession.roomCode else { return }
        Self.pendingRoomStatus[code] = status
    }
    
    /// Send this game's End Game or Re-open again if the app closed before
    /// the room confirmed it. Does nothing if the game changed since.
    func resendPendingRoomStatus() {
        guard let code = activeSession.roomCode,
              let status = Self.pendingRoomStatus[code] else { return }
        let localStatus = activeSession.status == .completed ? "completed" : "active"
        guard status == localStatus else {
            Self.pendingRoomStatus[code] = nil
            return
        }
        publish(status == "completed" ? .endGame(finalCashOuts: finalCashOuts()) : .reopen)
    }
    
    /// Send a local change to the live room, if this game is shared.
    private func publish(_ action: RoomAction) {
        let firebase = FirebaseService.shared
        guard let code = activeSession.roomCode else { return }
        let status: String?
        switch action {
        case .endGame: status = "completed"
        case .reopen: status = "active"
        default: status = nil
        }
        if let status {
            // Set before reconnecting too, so the room's old status arriving
            // with the reconnect doesn't undo this change on the phone.
            GameViewModel.expectedRoomStatus[code] = status
            GameViewModel.pendingRoomStatus[code] = status
        }
        if firebase.roomCode != code {
            // End Game / Re-open from History or Home after a restart: this
            // phone isn't attached to the room any more. Reconnect first, but
            // never pull it away from another game it is in. The view model
            // is often a temporary one, so the callback keeps it alive.
            guard firebase.roomCode == nil, firebase.currentUserId != nil, status != nil else { return }
            firebase.joinRoom(code: code) { result in
                guard case .success = result, firebase.roomCode == code, firebase.isAdmin else {
                    // Unreachable (offline?): keep it saved to re-send on
                    // the next launch. Reached but not an admin: drop it.
                    let unreachable: Bool
                    if case .failure = result { unreachable = true } else { unreachable = false }
                    Self.settle(code: code, status: status, keepPending: unreachable)
                    return
                }
                self.publish(action)
            }
            return
        }
        guard firebase.isAdmin else {
            Self.settle(code: code, status: status)
            return
        }
        guard let status else {
            firebase.perform(action)
            return
        }
        firebase.perform(action) { error in
            // Keep waiting only while it's queued to retry offline. Once it
            // has landed (or was rejected) the room is the source of truth.
            let queued = error != nil && !(error is RoomActionError) && firebase.hasPendingActions
            if !queued {
                Self.settle(code: code, status: status)
            }
        }
    }
    
    /// The room has answered an End Game / Re-open (or never will): stop
    /// protecting and re-sending it.
    private static func settle(code: String, status: String?, keepPending: Bool = false) {
        guard let status else { return }
        if expectedRoomStatus[code] == status { expectedRoomStatus[code] = nil }
        if !keepPending, pendingRoomStatus[code] == status { pendingRoomStatus[code] = nil }
    }
    
    /// The id this player has in the live room. Usually the local player id,
    /// but a player a co-admin added by name has the co-admin's id.
    private func roomPlayerId(for player: Player) -> String {
        let localId = player.id.uuidString
        guard let room = FirebaseService.shared.activeRoom, room.roomCode == activeSession.roomCode else { return localId }
        if room.players.contains(where: { $0.id == localId }) { return localId }
        return room.players.first(where: { $0.name.caseInsensitiveCompare(player.name) == .orderedSame })?.id ?? localId
    }
    
    /// Bring in changes a co-admin made on another phone. Our own writes are
    /// already applied locally, so snapshots we wrote are skipped.
    func mergeRemote(_ room: GameRoom, currentUserId: String?) {
        guard room.supportsSharedControl, room.roomCode == activeSession.roomCode else { return }
        
        // Our own End Game / Re-open has landed once the room shows it.
        let expectedStatus = GameViewModel.expectedRoomStatus[room.roomCode]
        if expectedStatus == room.status {
            GameViewModel.expectedRoomStatus[room.roomCode] = nil
        }
        
        // While our own changes are still queued, the room is behind us;
        // wait for them to land rather than merging an older state.
        guard !FirebaseService.shared.hasPendingActions,
              let author = room.updatedBy, author != currentUserId else { return }
        
        // Our own End Game / Re-open hasn't reached the room yet, so its
        // status and final counts are older than this phone's.
        let statusPending = expectedStatus != nil && expectedStatus != room.status
        
        var changed = false
        let knownBuyInIds = Set(activeSession.playerSessions.flatMap { $0.buyIns.map { $0.id.uuidString } })
        
        for event in room.buyInTimeline where event.isCashOut != true && !knownBuyInIds.contains(event.id) {
            guard let playerId = event.playerId,
                  let snapshot = room.players.first(where: { $0.id == playerId }) else { continue }
            let ps = localPlayerSession(for: snapshot, joinedAt: event.timestamp)
            let buyIn = ps.addBuyIn(amount: event.amount)
            buyIn.id = UUID(uuidString: event.id) ?? UUID()
            buyIn.timestamp = event.timestamp
            changed = true
        }
        
        for snapshot in room.players where !statusPending {
            guard let ps = existingPlayerSession(for: snapshot) else { continue }
            if let cashOut = snapshot.cashOut {
                let event = room.buyInTimeline.first { $0.id == RoomReducer.cashOutEventId(for: snapshot.id) }
                // Final chip counts have no cash-out time, as when ended here
                var midGameTime: Date? = nil
                if let event, !RoomReducer.isFinalCount(event, in: room) {
                    midGameTime = event.timestamp
                }
                guard ps.cashOut != cashOut || (ps.cashOutTime == nil) != (midGameTime == nil) else { continue }
                ps.cashOut = cashOut
                ps.cashOutTime = midGameTime
                changed = true
            } else if room.isActive && ps.cashOut != nil && ps.cashOutTime == nil {
                // The game was re-opened on another phone, which drops the
                // final counts. Mid-game cash-outs can't be undone, so they stay.
                ps.cashOut = nil
                changed = true
            }
        }
        
        // Follow the room's status in both directions: a co-admin may end
        // the game or re-open it.
        if !statusPending {
            if !room.isActive && activeSession.status == .active {
                activeSession.status = .completed
                activeSession.endedAt = room.endedAt ?? Date()
                changed = true
            } else if room.isActive && activeSession.status == .completed {
                activeSession.status = .active
                activeSession.endedAt = nil
                clearFinalCounts()
                changed = true
            }
        }
        
        if changed {
            saveContext()
            objectWillChange.send()
            if activeSession.status == .completed {
                // A co-admin ended (or changed) the game on their phone
                GroupHistorySync.shared.upload(activeSession, context: modelContext)
            }
        }
    }
    
    private func existingPlayerSession(for snapshot: PlayerSnapshot) -> PlayerSession? {
        activeSession.playerSessions.first { $0.player?.id.uuidString == snapshot.id }
            ?? activeSession.playerSessions.first { $0.player?.name.caseInsensitiveCompare(snapshot.name) == .orderedSame }
    }
    
    private func localPlayerSession(for snapshot: PlayerSnapshot, joinedAt: Date) -> PlayerSession {
        if let existing = existingPlayerSession(for: snapshot) { return existing }
        
        let player: Player
        if let known = availablePlayers.first(where: { $0.id.uuidString == snapshot.id })
            ?? availablePlayers.first(where: { $0.name.caseInsensitiveCompare(snapshot.name) == .orderedSame }) {
            player = known
        } else {
            player = Player(name: snapshot.name, avatar: snapshot.avatar, groupId: groupId)
            player.id = UUID(uuidString: snapshot.id) ?? UUID()
            modelContext.insert(player)
            availablePlayers.append(player)
        }
        
        let session = PlayerSession(player: player)
        // Joined with their first buy-in, as on the phone that recorded it
        session.joinedAt = joinedAt
        activeSession.playerSessions.append(session)
        modelContext.insert(session)
        return session
    }

    // MARK: - Issue 6: Safe save helper
    /// Saves the model context, logging errors and surfacing them via `saveError`.
    private func saveContext() {
        do {
            try modelContext.save()
        } catch {
            let msg = "Failed to save game data: \(error.localizedDescription)"
            print("⚠️ SwiftData save error: \(error)")
            DispatchQueue.main.async { [weak self] in
                self?.saveError = msg
            }
        }
    }

    struct SettlementTransaction: Identifiable {
        let id = UUID()
        let from: String
        let to: String
        let amount: Double
    }
    
    func generateTransactions() -> [SettlementTransaction] {
        let balances = activeSession.playerSessions.map { (name: $0.player?.name ?? "Unknown", amount: $0.profitLoss) }
        return SettlementCalculator.transfers(balances: balances).map {
            SettlementTransaction(from: $0.from, to: $0.to, amount: $0.amount)
        }
    }
}
