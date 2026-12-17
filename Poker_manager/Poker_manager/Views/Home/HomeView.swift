import SwiftUI
import SwiftData

struct HomeView: View {
    let group: PokerGroup?
    let currencySymbol: String
    let groupId: String
    var onExit: (() -> Void)?
    var onSeeAllGames: (() -> Void)?
    /// Switches to the Live tab, where the active game already lives
    var onOpenTable: (() -> Void)?

    @Environment(\.modelContext) private var modelContext
    @Query private var recentGames: [GameSession]
    private let firebaseService = FirebaseService.shared

    @State private var showNewGameSheet = false
    @State private var selectedGame: GameSession?
    @State private var gameToEdit: GameSession?
    @State private var gameToDelete: GameSession?       // #10 delete confirmation
    @State private var showDeleteGameAlert = false
    @State private var showSettings = false
    /// Watching someone else's live game (joined by game code, not hosting)
    /// Only while that game is still running; a finished game stays in the
    /// Live tab until it is closed, but isn't "live" any more.
    @State private var hasActiveRoom: Bool = FirebaseService.shared.activeRoom?.isActive == true
    @State private var isHost: Bool = FirebaseService.shared.isHost

    init(group: PokerGroup?, currencySymbol: String, groupId: String, onExit: (() -> Void)? = nil, onSeeAllGames: (() -> Void)? = nil, onOpenTable: (() -> Void)? = nil) {
        self.group = group
        self.currencySymbol = currencySymbol
        self.groupId = groupId
        self.onExit = onExit
        self.onSeeAllGames = onSeeAllGames
        self.onOpenTable = onOpenTable
        let gId = groupId
        _recentGames = Query(
            filter: #Predicate<GameSession> { $0.groupId == gId },
            sort: \GameSession.date,
            order: .reverse
        )
    }

    var activeGame: GameSession? {
        recentGames.first(where: { $0.status == .active })
    }

    /// Active game's pot, or the sum of all tracked (non-active) games.
    private var potAmount: Double {
        if let activeGame {
            return activeGame.totalPot
        }
        return recentGames.reduce(0) { $0 + $1.totalPot }
    }

    private var isWatchingLiveGame: Bool {
        hasActiveRoom && !isHost
    }

    /// Greeting based on time of day
    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        if hour < 12 { return "Good Morning" }
        if hour < 18 { return "Good Afternoon" }
        return "Good Evening"
    }

    var body: some View {
        ZStack {
            AppTheme.background
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScreenHeader(
                    title: group?.name ?? "Quick Start",
                    subtitle: greeting,
                    leading: { headerLeading },
                    trailing: { headerTrailing }
                )

                ScrollView {
                    VStack(spacing: 24) {
                        if let group = group {
                            GroupCodeHeader(groupId: group.groupId)
                        } else {
                            quickStartCard
                        }

                        if isWatchingLiveGame {
                            watchingCard
                        }

                        // MARK: - Active Game / Start Game

                        GlowCard {
                            VStack(spacing: 20) {
                                Text(activeGame != nil ? "Active Pot" : "Total Tracked Pot")
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .font(.subheadline)

                                Text(Money.format(potAmount, symbol: currencySymbol))
                                    .font(.system(size: 48, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)

                                if let game = activeGame {
                                    AccentButton(title: "Take Me to the Table", icon: "suit.spade.fill") {
                                        openTable(game)
                                    }
                                } else {
                                    AccentButton(title: "Start New Game", icon: "plus") {
                                        showNewGameSheet = true
                                    }
                                }
                            }
                            .padding(24)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if let game = activeGame {
                                    openTable(game)
                                }
                            }
                        }

                        // MARK: - Recent Games

                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Text("Recent Games")
                                    .font(.title3)
                                    .fontWeight(.bold)
                                    .foregroundStyle(.white)
                                Spacer()
                                Button("See all") {
                                    onSeeAllGames?()
                                }
                                .foregroundStyle(AppTheme.accent)
                            }

                            // #9 Empty state
                            if recentGames.isEmpty {
                                VStack(spacing: 16) {
                                    Image(systemName: "suit.spade.fill")
                                        .font(.system(size: 44))
                                        .foregroundStyle(AppTheme.accent.opacity(0.4))
                                    Text("No Games Yet")
                                        .font(.title3.bold())
                                        .foregroundStyle(.white)
                                    Text("Start your first session to\nsee results here.")
                                        .font(.subheadline)
                                        .foregroundStyle(AppTheme.textSecondary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
                                .background(AppTheme.cardBackground)
                                .cornerRadius(20)
                            }

                            ForEach(recentGames.prefix(3)) { game in
                                GameRowView(
                                    game: game,
                                    currencySymbol: currencySymbol,
                                    onOpen: {
                                        if game.status == .active {
                                            openTable(game)
                                        } else {
                                            selectedGame = game
                                        }
                                    },
                                    onEdit: { gameToEdit = game },
                                    onReopen: { reopenGame(game) },
                                    onDelete: {
                                        gameToDelete = game
                                        showDeleteGameAlert = true
                                    }
                                )
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .padding(.bottom, 100)
                }
            }
        }
        .sheet(isPresented: $showNewGameSheet) {
            NewGameSheet(
                groupId: groupId,
                currencySymbol: currencySymbol,
                defaultBuyIn: group?.defaultBuyIn,
                onStarted: { onOpenTable?() }
            )
        }
        .sheet(item: $gameToEdit) { game in
            EditGameSheet(game: game)
        }
        .fullScreenCover(item: $selectedGame) { game in
            GameSessionView(session: game, modelContext: modelContext, currencySymbol: currencySymbol)
                .id(game.persistentModelID)
        }
        .sheet(isPresented: $showSettings) {
            if let group = group {
                GroupSettingsSheet(group: group, onGroupGone: onExit)
            }
        }
        .alert("Delete Game?", isPresented: $showDeleteGameAlert) {
            Button("Cancel", role: .cancel) { gameToDelete = nil }
            Button("Delete", role: .destructive) {
                if let game = gameToDelete {
                    deleteGame(game)
                    gameToDelete = nil
                }
            }
        } message: {
            Text("This will permanently delete all session data. This cannot be undone.")
        }
        .onReceive(firebaseService.$activeRoom) { room in
            hasActiveRoom = room?.isActive == true
        }
        .onReceive(firebaseService.$isHost) { hostValue in
            isHost = hostValue
        }
    }

    // MARK: - Header

    @ViewBuilder
    private var headerLeading: some View {
        if let onExit = onExit {
            HeaderControls.backButton(action: onExit)
                .accessibilityLabel(group != nil ? "Switch Group" : "Back to Start Screen")
        }
    }

    @ViewBuilder
    private var headerTrailing: some View {
        if group != nil || onExit != nil {
            Menu {
                if group != nil {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Group Settings", systemImage: "gearshape")
                    }
                }
                if let onExit = onExit {
                    Button {
                        onExit()
                    } label: {
                        Label(group != nil ? "Switch Group" : "Back to Start Screen", systemImage: "arrow.left.arrow.right")
                    }
                }
            } label: {
                HeaderControls.menuLabel
            }
        }
    }

    // MARK: - Cards

    private var quickStartCard: some View {
        GlowCard {
            HStack(spacing: 14) {
                Image(systemName: "iphone")
                    .font(.title2)
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 40)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Playing without a group")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                    Text("Go back to the start screen to create or join a group.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let onExit = onExit {
                        Button {
                            onExit()
                        } label: {
                            Text("Go to Start Screen")
                                .font(.caption.bold())
                                .foregroundStyle(AppTheme.accent)
                        }
                        .padding(.top, 4)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding()
        }
    }

    private var watchingCard: some View {
        Button {
            onOpenTable?()
        } label: {
            GlowCard {
                HStack(spacing: 14) {
                    Image(systemName: "eye.fill")
                        .font(.title2)
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 40)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("You're watching a live game")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                        Text("Tap to open the Live tab.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.right")
                        .foregroundStyle(AppTheme.accent.opacity(0.6))
                }
                .padding()
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions
    private func deleteGame(_ game: GameSession) {
        GroupHistorySync.shared.markDeleted(game)
        withAnimation {
            modelContext.delete(game)
        }
    }

    /// Same as Re-open on the game screen: also re-opens its live room (so
    /// co-admins follow and the room doesn't end it again here) and clears
    /// the final counts so they can be entered again.
    private func reopenGame(_ game: GameSession) {
        withAnimation {
            GameViewModel(modelContext: modelContext, session: game).reopenGame()
        }
    }

    /// Opening a second copy of the game screen on top of the Live tab's
    /// copy broke sheet presentation, so jump to the Live tab instead.
    private func openTable(_ game: GameSession) {
        if let onOpenTable {
            onOpenTable()
        } else {
            selectedGame = game
        }
    }
}

#Preview {
    HomeView(group: nil, currencySymbol: "₪", groupId: "local")
}
