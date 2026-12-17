import SwiftUI
import SwiftData

struct LiveGameTabView: View {
    let groupId: String
    var currencySymbol: String = "₪"
    
    @Environment(\.modelContext) private var modelContext
    @Query private var allGames: [GameSession]
    @State private var showNewGameSheet = false
    @State private var showJoin = false
    private let firebaseService = FirebaseService.shared
    @State private var hasActiveRoom: Bool = FirebaseService.shared.activeRoom != nil
    @State private var isHost: Bool = FirebaseService.shared.isHost
    @State private var groupLiveRooms: [GameRoom] = []
    @State private var joiningCode: String?
    @State private var joinError: String?
    /// The local game on this tab. Kept after it ends, so the host sees the
    /// finished game and its settlement (as co-admins do) until they close it.
    @State private var shownGameId: UUID?
    
    init(groupId: String, currencySymbol: String = "₪") {
        self.groupId = groupId
        self.currencySymbol = currencySymbol
        let gId = groupId
        _allGames = Query(
            filter: #Predicate<GameSession> { $0.groupId == gId }
        )
    }
    
    var activeGame: GameSession? {
        allGames.first { $0.status == .active }
    }
    
    /// The running game, or the one that just finished here until it's closed.
    private var displayedGame: GameSession? {
        if let activeGame { return activeGame }
        guard let shownGameId else { return nil }
        return allGames.first { $0.id == shownGameId }
    }
    
    var body: some View {
        Group {
            if let game = displayedGame {
                GameSessionView(session: game, modelContext: modelContext, isEmbedded: true, currencySymbol: currencySymbol) {
                    // Close Game: the finished game stays in History. A
                    // co-admin is also watching the room; leave it too, or
                    // the finished room's screen shows up behind this one.
                    if !isHost, let room = firebaseService.activeRoom,
                       room.roomCode == game.roomCode, !room.isActive {
                        firebaseService.leaveRoom()
                    }
                    withAnimation { shownGameId = nil }
                }
                // A new game needs a new view model, not the last game's.
                // The same game keeps its screen when it ends or re-opens.
                .id(game.persistentModelID)
            } else if hasActiveRoom && !isHost {
                // Watching (or co-running) a game hosted on another phone
                ViewerGameView()
            } else {
            ZStack {
                AppTheme.background.ignoresSafeArea()
                
                VStack(spacing: 24) {
                    Spacer()
                    
                    Image(systemName: "suit.spade.fill")
                        .font(.system(size: 80))
                        .foregroundStyle(AppTheme.textSecondary.opacity(0.3))
                    
                    Text("No Active Game")
                        .font(.title)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                    
                    Text("Start a new session to track chips,\nbuy-ins, and cash-outs.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.horizontal)
                    
                    // Games already running in this group, one tap to watch
                    ForEach(groupLiveRooms, id: \.roomCode) { room in
                        liveRoomCard(room)
                    }
                    .padding(.horizontal)
                    
                    if let joinError {
                        Text(joinError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    
                    AccentButton(title: "Start New Game", icon: "plus") {
                        showNewGameSheet = true
                    }
                    .padding(.top)
                    
                    // Join with a game (or group) code
                    Button {
                        showJoin = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                            Text(isRealGroup ? "Join with a code" : "Join a Game")
                        }
                        .font(.headline)
                        .foregroundStyle(AppTheme.accent)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 24)
                        .background(
                            Capsule()
                                .stroke(AppTheme.accent.opacity(0.4), lineWidth: 1.5)
                        )
                    }
                    
                    Spacer()
                    Spacer()
                }
            }
            .sheet(isPresented: $showNewGameSheet) {
                NewGameSheet(
                    groupId: groupId,
                    currencySymbol: currencySymbol,
                    defaultBuyIn: firebaseService.activeGroup?.groupId == groupId ? firebaseService.activeGroup?.defaultBuyIn : nil
                )
            }
            .sheet(isPresented: $showJoin) {
                JoinView()
            }
        }
        }
        .onAppear {
            hasActiveRoom = firebaseService.activeRoom != nil
            isHost = firebaseService.isHost
            firebaseService.listenToGroupRooms(groupId: groupId)
            if activeGame == nil {
                firebaseService.rejoinLastRoomIfNeeded()
            }
        }
        .onDisappear {
            firebaseService.stopGroupRoomsListener()
        }
        .onReceive(firebaseService.$groupLiveRooms) { rooms in
            // Our own hosted game already shows as the game screen
            groupLiveRooms = rooms.filter { $0.hostId != firebaseService.currentUserId }
            reconnectToReopenedHostedGame(in: rooms)
        }
        .onChange(of: activeGame?.id, initial: true) { _, id in
            if let id { shownGameId = id }
        }
        .onReceive(firebaseService.$activeRoom) { room in
            hasActiveRoom = room != nil
            followHostedRoom(room)
        }
        .onReceive(firebaseService.$isHost) { hostValue in
            isHost = hostValue
        }
        .onReceive(firebaseService.$currentUserId) { uid in
            guard uid != nil else { return }
            resendPendingRoomStatus()
        }
    }
    
    /// The host's game screen merges co-admin changes while it's on this tab.
    /// Once it's gone (the game ended and was closed), the local game keeps
    /// following its room from here, so a co-admin re-opening the game brings
    /// it back on the host's phone instead of leaving it ended there.
    private func followHostedRoom(_ room: GameRoom?) {
        guard let room, room.hostId == firebaseService.currentUserId,
              let game = allGames.first(where: { $0.roomCode == room.roomCode }),
              game.id != displayedGame?.id else { return }
        GameViewModel(modelContext: modelContext, session: game)
            .mergeRemote(room, currentUserId: firebaseService.currentUserId)
    }
    
    /// A co-admin re-opened a game this phone hosts, after this app restarted
    /// (so it isn't connected to that room). Reconnect; followHostedRoom
    /// then brings the game back on this phone.
    private func reconnectToReopenedHostedGame(in rooms: [GameRoom]) {
        guard firebaseService.roomCode == nil, activeGame == nil,
              let uid = firebaseService.currentUserId,
              let room = rooms.first(where: { room in
                  // Not one whose End Game this phone is still sending,
                  // and not an old room left running by an older version
                  room.hostId == uid && room.isActive &&
                  !GameViewModel.roomCodesWithPendingStatus.contains(room.roomCode) &&
                  Date().timeIntervalSince(room.lastActivity) < FirebaseService.staleRoomAge &&
                  allGames.contains { $0.roomCode == room.roomCode && $0.status == .completed }
              }) else { return }
        firebaseService.joinRoom(code: room.roomCode) { _ in }
    }
    
    /// An End Game or Re-open that was still being sent when the app closed.
    private func resendPendingRoomStatus() {
        let pending = GameViewModel.roomCodesWithPendingStatus
        guard !pending.isEmpty else { return }
        for game in allGames {
            guard let code = game.roomCode, pending.contains(code) else { continue }
            GameViewModel(modelContext: modelContext, session: game).resendPendingRoomStatus()
        }
    }
    
    /// A real group (not Quick Start), whose live games are listed above.
    private var isRealGroup: Bool {
        groupId != "local"
    }
    
    private func liveRoomCard(_ room: GameRoom) -> some View {
        Button {
            joinError = nil
            joiningCode = room.roomCode
            firebaseService.joinRoom(code: room.roomCode) { result in
                joiningCode = nil
                if case .failure(let error) = result {
                    joinError = error.localizedDescription
                }
            }
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(hostName(room))'s game is live")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("\(pluralize(room.players.count, "player")) · \(Money.format(room.totalPot, symbol: room.currencySymbol ?? "")) pot")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                if joiningCode == room.roomCode {
                    ProgressView().tint(AppTheme.accent)
                } else {
                    Text("Watch")
                        .font(.subheadline.bold())
                        .foregroundStyle(AppTheme.accent)
                }
            }
            .padding()
            .background(AppTheme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.green.opacity(0.4), lineWidth: 1))
        }
        .disabled(joiningCode != nil)
    }
    
    private func hostName(_ room: GameRoom) -> String {
        room.adminNames?[room.hostId] ?? firebaseService.activeGroup?.memberNames[room.hostId] ?? "Someone"
    }
}
