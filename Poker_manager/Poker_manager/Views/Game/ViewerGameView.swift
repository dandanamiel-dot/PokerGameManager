import SwiftUI
import SwiftData

/// A live game hosted on another phone, read from the shared room. Same
/// layout, sheets and rules as the host's GameSessionView; co-admins get the
/// same Buy In / Cash Out / End controls.
struct ViewerGameView: View {
    @Environment(\.modelContext) private var modelContext
    private let firebaseService = FirebaseService.shared
    @State private var activeRoom: GameRoom?
    @State private var showSettlement = false
    @State private var isAdmin = false
    @State private var isLive = false
    @State private var viewers: [ViewerPresence] = []
    @State private var showBuyIn = false
    @State private var showCashOut = false
    @State private var showEndGame = false
    @State private var showMembers = false
    @State private var showInvite = false
    @State private var actionError: String?
    @State private var savedToHistory = false
    /// Show the settlement once the game we just ended comes back completed
    @State private var awaitingSettlement = false

    private var currencySymbol: String {
        activeRoom?.currencySymbol ?? firebaseService.activeGroup?.currencySymbol ?? "₪"
    }

    /// Co-admins (not the host, who has the full game screen) can run the game from here.
    private func canManage(_ room: GameRoom) -> Bool {
        isAdmin && room.isActive && room.supportsSharedControl
    }

    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            if let room = activeRoom {
                VStack(spacing: 0) {
                    // Same header as the host's game in the Live tab: no back
                    // button; leaving is in the menu
                    ScreenHeader(
                        title: GameScreenStatus.title(isShared: true),
                        subtitle: statusLine(room),
                        trailing: { headerMenu(room) }
                    )

                    ScrollView {
                        VStack(spacing: 24) {
                            PotHeaderView(
                                isActive: room.isActive,
                                currentPot: room.totalPot,
                                totalBuyIns: totalBuyIns(room),
                                currencySymbol: currencySymbol
                            )

                            if canManage(room) {
                                GameActionBar(
                                    onBuyIn: { showBuyIn = true },
                                    onCashOut: { showCashOut = true },
                                    onEnd: { showEndGame = true }
                                )
                            } else if !room.isActive {
                                GameCompletedBar {
                                    showSettlement = true
                                }
                            }

                            if room.buyInTimeline.count > 1 {
                                PotTimelineChart(points: PotTimelinePoint.points(for: room), currencySymbol: currencySymbol)
                            }

                            GamePlayersList(
                                players: GamePlayerRowData.rows(for: room),
                                isActive: room.isActive,
                                currencySymbol: currencySymbol
                            )

                            if !room.buyInTimeline.isEmpty {
                                RecentActivitiesFeed(events: ActivityEvent.events(for: room), currencySymbol: currencySymbol)
                            }
                        }
                        .padding(.bottom, 100) // room for the tab bar, as on the host's screen
                    }
                }
            } else {
                // Loading / error state
                VStack(spacing: 16) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("Connecting...")
                        .foregroundStyle(.gray)
                }
            }
        }
        .sheet(isPresented: $showSettlement) {
            if let room = activeRoom {
                ViewerSettlementSheet(settlement: room.settlement, currencySymbol: currencySymbol)
            }
        }
        .sheet(isPresented: $showBuyIn) {
            if let room = activeRoom {
                RoomBuyInSheet(room: room, currencySymbol: currencySymbol)
            }
        }
        .sheet(isPresented: $showCashOut) {
            if let room = activeRoom {
                RoomCashOutSheet(room: room, currencySymbol: currencySymbol)
            }
        }
        .sheet(isPresented: $showEndGame) {
            if let room = activeRoom {
                RoomEndGameSheet(room: room, currencySymbol: currencySymbol) {
                    awaitingSettlement = true
                }
            }
        }
        .sheet(isPresented: $showMembers) {
            RoomMembersSheet()
        }
        .sheet(isPresented: $showInvite) {
            if let room = activeRoom {
                if let groupId = room.groupId {
                    InviteSheet(code: groupId, kind: .group(name: groupName(for: groupId)))
                } else {
                    ShareRoomSheet(roomCode: room.roomCode)
                }
            }
        }
        .alert("Live Game", isPresented: .init(
            get: { actionError != nil },
            set: { if !$0 { firebaseService.actionError = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(actionError ?? "")
        }
        .onAppear {
            activeRoom = firebaseService.activeRoom
            isAdmin = firebaseService.isAdmin
            isLive = firebaseService.isLive
            viewers = firebaseService.viewers
            refreshSavedState()
        }
        .onReceive(firebaseService.$activeRoom) { room in
            activeRoom = room
            refreshSavedState()
            if awaitingSettlement, let room, !room.isActive {
                awaitingSettlement = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    showSettlement = true
                }
            }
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
        .onReceive(firebaseService.$actionError) { message in
            actionError = message
            // An end-game the room rejected won't come back completed
            if message != nil { awaitingSettlement = false }
        }
    }

    // MARK: - Header

    private func statusLine(_ room: GameRoom) -> String {
        GameScreenStatus.subtitle(
            isShared: true,
            isConnected: isLive,
            isActive: room.isActive,
            watching: GameScreenStatus.watchingCount(viewers, excluding: firebaseService.currentUserId)
        )
    }

    private func headerMenu(_ room: GameRoom) -> some View {
        Menu {
            Button {
                showInvite = true
            } label: {
                Label("Invite", systemImage: "person.badge.plus")
            }

            if isAdmin && room.supportsSharedControl {
                Button {
                    showMembers = true
                } label: {
                    Label("Players & Admins", systemImage: "person.2.badge.gearshape")
                }
            }

            ShareLink(
                item: summaryText(room),
                subject: Text("Poker Game Summary"),
                message: Text("Check out our game results!")
            ) {
                Label("Share Summary", systemImage: "square.and.arrow.up")
            }

            if !room.isActive && room.hostId == firebaseService.currentUserId && room.supportsSharedControl {
                Button {
                    firebaseService.perform(.reopen)
                } label: {
                    Label("Re-open Game", systemImage: "arrow.uturn.backward")
                }
            }

            if !room.isActive && room.hostId != firebaseService.currentUserId {
                Button {
                    saveToHistory(room)
                } label: {
                    Label(savedToHistory ? "Saved to History" : "Save to My History",
                          systemImage: savedToHistory ? "checkmark.circle.fill" : "tray.and.arrow.down")
                }
                .disabled(savedToHistory)
            }

            Divider()

            Button(role: .destructive) {
                firebaseService.leaveRoom()
            } label: {
                Label("Leave Game", systemImage: "rectangle.portrait.and.arrow.right")
            }
        } label: {
            HeaderControls.menuLabel
        }
    }

    // MARK: - Helpers

    /// Everything bought in, without subtracting cash-outs.
    private func totalBuyIns(_ room: GameRoom) -> Double {
        room.players.reduce(0) { $0 + $1.totalBuyIn }
    }

    private func groupName(for groupId: String) -> String {
        if let group = firebaseService.activeGroup, group.groupId == groupId {
            return group.name
        }
        return firebaseService.userGroups.first(where: { $0.groupId == groupId })?.name ?? ""
    }

    private func summaryText(_ room: GameRoom) -> String {
        GameSummary.text(
            date: room.createdAt,
            isActive: room.isActive,
            totalBuyIns: totalBuyIns(room),
            players: GamePlayerRowData.rows(for: room),
            currencySymbol: currencySymbol
        )
    }

    // MARK: - History

    private func refreshSavedState() {
        guard let room = activeRoom else { return }
        savedToHistory = RoomHistoryImporter.hasSaved(roomCode: room.roomCode, in: modelContext)
    }

    private func saveToHistory(_ room: GameRoom) {
        let groupId = room.groupId ?? firebaseService.activeGroup?.groupId ?? "local"
        do {
            if let saved = try RoomHistoryImporter.save(room, groupId: groupId, in: modelContext) {
                // Shares it with the group unless the host already has
                GroupHistorySync.shared.upload(saved, context: modelContext, isEdit: false)
            }
            savedToHistory = true
        } catch {
            firebaseService.actionError = "Couldn't save this game: \(error.localizedDescription)"
        }
    }
}

// MARK: - Viewer Settlement Sheet

/// Settlement of a live room, shown with the same sheet as the host's.
struct ViewerSettlementSheet: View {
    let settlement: [SettlementEntry]
    let currencySymbol: String

    var body: some View {
        SettlementView(
            transfers: settlement.map {
                SettlementCalculator.Transfer(from: $0.from, to: $0.to, amount: $0.amount)
            },
            currencySymbol: currencySymbol
        )
    }
}
