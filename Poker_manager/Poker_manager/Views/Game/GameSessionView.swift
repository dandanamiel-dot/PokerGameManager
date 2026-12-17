import SwiftUI
import SwiftData

/// The host's game screen, backed by the local GameSession. Changes reach the
/// live room (when the game is shared) through GameViewModel. Co-admins and
/// viewers see the same layout in ViewerGameView.
struct GameSessionView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @StateObject private var viewModel: GameViewModel
    @State private var showAddBuyIn = false
    @State private var showCashOut = false
    @State private var showEndGame = false
    @State private var showInvite = false
    @State private var isCreatingRoom = false
    @State private var selectedPlayerSession: PlayerSession?
    @State private var chartData: [PotTimelinePoint] = [] // Cached for performance
    private let firebaseService = FirebaseService.shared
    @State private var roomCode: String?
    @State private var isHost: Bool = false
    @State private var isAdmin: Bool = false
    @State private var isLive: Bool = false
    @State private var viewers: [ViewerPresence] = []
    @State private var showRoomMembers = false
    @State private var actionError: String?
    private var isEmbedded: Bool
    private let currencySymbol: String
    /// Live tab only: takes a finished game off the tab (it stays in History)
    private let onClose: (() -> Void)?

    init(session: GameSession, modelContext: ModelContext, isEmbedded: Bool = false, currencySymbol: String = "₪", onClose: (() -> Void)? = nil) {
        _viewModel = StateObject(wrappedValue: GameViewModel(modelContext: modelContext, session: session))
        self.isEmbedded = isEmbedded
        self.currencySymbol = currencySymbol
        self.onClose = onClose
    }

    private var session: GameSession { viewModel.activeSession }
    private var isActive: Bool { session.status == .active }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                ScreenHeader(
                    title: GameScreenStatus.title(isShared: isShared),
                    subtitle: statusLine,
                    leading: { headerLeading },
                    trailing: { headerMenu }
                )

                ScrollView {
                    VStack(spacing: 24) {
                        PotHeaderView(
                            isActive: isActive,
                            currentPot: session.remainingPot,
                            totalBuyIns: session.totalPot,
                            currencySymbol: currencySymbol
                        )

                        if isActive {
                            GameActionBar(
                                onBuyIn: { showAddBuyIn = true },
                                onCashOut: { showCashOut = true },
                                onEnd: { showEndGame = true }
                            )
                        } else {
                            GameCompletedBar(
                                onSettlement: { viewModel.showSettlementView = true },
                                onClose: onClose
                            )
                        }

                        if chartData.count > 1 {
                            PotTimelineChart(points: chartData, currencySymbol: currencySymbol)
                        }

                        GamePlayersList(
                            players: GamePlayerRowData.rows(for: session),
                            isActive: isActive,
                            currencySymbol: currencySymbol,
                            onSelect: { id in
                                selectedPlayerSession = session.playerSessions.first(where: { $0.id.uuidString == id })
                            }
                        )

                        if !session.playerSessions.isEmpty {
                            RecentActivitiesFeed(events: ActivityEvent.events(for: session), currencySymbol: currencySymbol)
                        }
                    }
                    .padding(.bottom, 100)
                }
            }
        }
        .sheet(isPresented: $showAddBuyIn, onDismiss: refreshChart) {
            AddBuyInSheet(
                choices: buyInChoices,
                defaultAmount: groupDefaultBuyIn,
                currencySymbol: currencySymbol
            ) { target, amount in
                recordBuyIn(target, amount: amount)
            }
        }
        .sheet(isPresented: $showCashOut, onDismiss: refreshChart) {
            CashOutSheet(players: cashOutChoices, currencySymbol: currencySymbol) { choice, amount in
                if let playerSession = session.playerSessions.first(where: { $0.id.uuidString == choice.id }) {
                    viewModel.cashOutPlayer(session: playerSession, amount: amount)
                }
            }
        }
        .sheet(isPresented: $showEndGame, onDismiss: refreshChart) {
            EndGameSheet(players: endGamePlayers, currencySymbol: currencySymbol) { counts in
                // The live room is updated by the view model. The settlement
                // opens when the status changes (see onChange below).
                viewModel.endGame(finalChipCounts: counts)
            }
        }
        .sheet(isPresented: $viewModel.showSettlementView) {
            SettlementView(viewModel: viewModel, currencySymbol: currencySymbol)
        }
        .sheet(isPresented: $showInvite) {
            if let invite = groupInvite {
                InviteSheet(code: invite.code, kind: .group(name: invite.name))
            } else if let code = session.roomCode {
                ShareRoomSheet(roomCode: code)
            }
        }
        .sheet(isPresented: $showRoomMembers) {
            RoomMembersSheet()
        }
        .sheet(item: $selectedPlayerSession) { playerSession in
            PlayerGameDetailSheet(playerSession: playerSession, currencySymbol: currencySymbol)
        }
        .onAppear {
            roomCode = firebaseService.roomCode
            isHost = firebaseService.isHost
            isAdmin = firebaseService.isAdmin
            isLive = firebaseService.isLive
            viewers = firebaseService.viewers
            viewModel.fetchPlayers()
            refreshChart()
            connectLiveRoom()
        }
        .onReceive(firebaseService.$roomCode) { code in
            roomCode = code
        }
        .onReceive(firebaseService.$isHost) { host in
            isHost = host
        }
        .onReceive(firebaseService.$isAdmin) { admin in
            isAdmin = admin
        }
        .onReceive(firebaseService.$isLive) { live in
            isLive = live
        }
        .onReceive(firebaseService.$viewers) { list in
            viewers = list
        }
        .onReceive(firebaseService.$activeRoom) { room in
            guard let room else { return }
            viewModel.mergeRemote(room, currentUserId: firebaseService.currentUserId)
            refreshChart()
        }
        .onReceive(firebaseService.$isAuthenticated) { authenticated in
            if authenticated { connectLiveRoom() }
        }
        .onReceive(firebaseService.$actionError) { message in
            actionError = message
        }
        .alert("Live Game", isPresented: .init(
            get: { actionError != nil },
            set: { if !$0 { firebaseService.actionError = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(actionError ?? "")
        }
        .onChange(of: viewModel.activeSession.totalPot) { _, _ in
            refreshChart()
        }
        .onChange(of: viewModel.activeSession.status) { oldStatus, newStatus in
            // Ended here or by a co-admin on another phone: show who pays
            // whom, the same on every admin's phone
            refreshChart()
            if newStatus == .active {
                // Re-opened, maybe by a co-admin: the old settlement is wrong now
                viewModel.showSettlementView = false
            }
            guard oldStatus == .active, newStatus == .completed else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if viewModel.activeSession.status == .completed {
                    viewModel.showSettlementView = true
                }
            }
        }
        .alert("Save Error", isPresented: .init(
            get: { viewModel.saveError != nil },
            set: { if !$0 { viewModel.saveError = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(viewModel.saveError ?? "")
        }
    }

    // MARK: - Header

    @ViewBuilder
    private var headerLeading: some View {
        if !isEmbedded {
            HeaderControls.backButton { dismiss() }
        }
    }

    private var headerMenu: some View {
        Menu {
            if groupInvite != nil || (isActive && isSharedLive) {
                Button {
                    showInvite = true
                } label: {
                    Label("Invite", systemImage: "person.badge.plus")
                }
            }

            if isActive && !isSharedLive && (groupInvite == nil || session.roomCode == nil) {
                Button {
                    shareLive(showCode: groupInvite == nil)
                } label: {
                    Label(isCreatingRoom ? "Creating..." : "Share Game Live", systemImage: "antenna.radiowaves.left.and.right")
                }
                .disabled(isCreatingRoom)
            }

            if isSharedLive {
                Button {
                    showRoomMembers = true
                } label: {
                    Label("Players & Admins", systemImage: "person.2.badge.gearshape")
                }
            }

            ShareLink(
                item: gameSummaryText,
                subject: Text("Poker Game Summary"),
                message: Text("Check out our game results!")
            ) {
                Label("Share Summary", systemImage: "square.and.arrow.up")
            }

            if !isActive {
                Button {
                    withAnimation {
                        viewModel.reopenGame()
                    }
                } label: {
                    Label("Re-open Game", systemImage: "arrow.uturn.backward")
                }
            }

            if !isActive, let onClose {
                Divider()

                Button(action: onClose) {
                    Label("Close Game", systemImage: "xmark.circle")
                }
            }
        } label: {
            HeaderControls.menuLabel
        }
    }

    /// The game was shared live at some point (it has a room).
    private var isShared: Bool {
        session.roomCode != nil
    }

    private var statusLine: String {
        GameScreenStatus.subtitle(
            isShared: isShared,
            isConnected: isSharedLive && isLive,
            isActive: isActive,
            watching: GameScreenStatus.watchingCount(viewers, excluding: firebaseService.currentUserId)
        )
    }

    // MARK: - Invite

    private struct GroupInvite {
        let code: String
        let name: String
    }

    /// For group games, invites go to the group, never to the room code.
    private var groupInvite: GroupInvite? {
        let groupId = session.groupId
        guard groupId != "local" else { return nil }
        let name = firebaseService.activeGroup.flatMap { $0.groupId == groupId ? $0.name : nil }
            ?? firebaseService.userGroups.first(where: { $0.groupId == groupId })?.name
            ?? ""
        return GroupInvite(code: groupId, name: name)
    }

    // MARK: - Sheet data

    private var groupDefaultBuyIn: Double? {
        let groupId = session.groupId
        return firebaseService.activeGroup.flatMap { $0.groupId == groupId ? $0.defaultBuyIn : nil }
    }

    private var buyInChoices: [BuyInChoice] {
        viewModel.pickablePlayers.map { player in
            BuyInChoice(
                id: player.id.uuidString,
                name: player.name,
                avatar: player.avatar,
                currentBuyIn: session.playerSessions.first(where: { $0.player?.id == player.id })?.totalBuyIn ?? 0
            )
        }
    }

    private var cashOutChoices: [CashOutChoice] {
        session.playerSessions.filter { !$0.hasCashedOut }.map { playerSession in
            CashOutChoice(
                id: playerSession.id.uuidString,
                name: playerSession.player?.name ?? "Unknown",
                avatar: playerSession.player?.avatar ?? "person.circle",
                totalBuyIn: playerSession.totalBuyIn
            )
        }
    }

    private var endGamePlayers: [EndGamePlayer] {
        session.playerSessions.map { playerSession in
            let cashedOutMidGame = playerSession.cashOutTime != nil
            return EndGamePlayer(
                id: playerSession.id.uuidString,
                name: playerSession.player?.name ?? "Unknown",
                totalBuyIn: playerSession.totalBuyIn,
                cashedOut: cashedOutMidGame ? (playerSession.cashOut ?? 0) : nil,
                draft: cashedOutMidGame ? nil : playerSession.cashOut
            )
        }
    }

    private func recordBuyIn(_ target: BuyInTarget, amount: Double) {
        switch target {
        case .existing(let choice):
            let known = viewModel.availablePlayers.first(where: { $0.id.uuidString == choice.id })
            let player = known ?? session.playerSessions.compactMap({ $0.player }).first(where: { $0.id.uuidString == choice.id })
            if let player {
                viewModel.addBuyIn(player: player, amount: amount)
            }
        case .newPlayer(let name):
            viewModel.addBuyIn(newPlayerName: name, amount: amount)
        }
    }

    private func refreshChart() {
        chartData = PotTimelinePoint.points(for: viewModel.activeSession)
    }

    // MARK: - Live room

    /// This game is shared and this phone is attached to its room.
    private var isSharedLive: Bool {
        guard let code = session.roomCode else { return false }
        return roomCode == code && isAdmin
    }

    /// Reconnect to this game's room after a restart, or share group games
    /// automatically so members see them live without a code.
    private func connectLiveRoom() {
        let session = viewModel.activeSession
        guard session.status == .active, firebaseService.isAuthenticated else { return }
        if let code = session.roomCode {
            if firebaseService.roomCode != code {
                firebaseService.joinRoom(code: code) { _ in }
            }
        } else if session.groupId != "local" {
            shareLive(showCode: false)
        }
    }

    private func shareLive(showCode: Bool) {
        guard !isCreatingRoom else { return }
        isCreatingRoom = true
        let symbol = firebaseService.activeGroup?.groupId == viewModel.activeSession.groupId
            ? (firebaseService.activeGroup?.currencySymbol ?? currencySymbol)
            : currencySymbol
        firebaseService.createRoom(from: viewModel.activeSession, currencySymbol: symbol) { result in
            isCreatingRoom = false
            switch result {
            case .success(let code):
                viewModel.attachRoom(code: code)
                if showCode { showInvite = true }
            case .failure(let error):
                print("Failed to create room: \(error)")
            }
        }
    }

    // MARK: - Share Summary (#17)

    private var gameSummaryText: String {
        GameSummary.text(
            date: session.date,
            isActive: isActive,
            totalBuyIns: session.totalPot,
            players: GamePlayerRowData.rows(for: session),
            currencySymbol: currencySymbol
        )
    }
}
