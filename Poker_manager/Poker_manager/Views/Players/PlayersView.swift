
import SwiftUI
import SwiftData

struct PlayersView: View {
    let groupId: String
    let currencySymbol: String
    
    @Environment(\.modelContext) private var modelContext
    @Query private var players: [Player]
    @State private var showAddPlayer = false
    @State private var playerToEdit: Player?
    @State private var playerToDelete: Player?
    @State private var showDeleteConfirmation = false
    @State private var saveErrorMessage: String?
    
    init(groupId: String, currencySymbol: String) {
        self.groupId = groupId
        self.currencySymbol = currencySymbol
        let gId = groupId
        _players = Query(
            filter: #Predicate<Player> { $0.groupId == gId && $0.isArchived == false },
            sort: \Player.name
        )
    }
    
    var body: some View {
        NavigationStack {
        ZStack {
            AppTheme.background.ignoresSafeArea()
            
            VStack(spacing: 0) {
                ScreenHeader(title: "Players") {
                    Button {
                        showAddPlayer = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(AppTheme.accent)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Add Player")
                }
                    
                    // MARK: - Player List
                    if players.isEmpty {
                        VStack(spacing: 16) {
                            Spacer()
                            Image(systemName: "person.3.fill")
                                .font(.system(size: 50))
                                .foregroundStyle(AppTheme.textSecondary.opacity(0.3))
                            Text("No Players Yet")
                                .font(.title3.bold())
                                .foregroundStyle(.white)
                            Text("Add players to start tracking\ngames and stats.")
                                .font(.subheadline)
                                .foregroundStyle(.gray)
                                .multilineTextAlignment(.center)
                            
                            AccentButton(title: "Add First Player", icon: "plus") {
                                showAddPlayer = true
                            }
                            .padding(.top, 8)
                            Spacer()
                            Spacer()
                        }
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(players) { player in
                                    playerRow(player)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 100)
                        }
                    }
            } // end VStack
        } // end ZStack
        .toolbar(.hidden, for: .navigationBar)
        } // end NavigationStack
        .sheet(isPresented: $showAddPlayer) {
            AddPlayerView(groupId: groupId)
        }
        .sheet(item: $playerToEdit) { player in
            EditPlayerSheet(player: player)
        }
        .alert("Remove Player", isPresented: $showDeleteConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Remove", role: .destructive) {
                if let player = playerToDelete {
                    deletePlayer(player)
                }
            }
        } message: {
            if let player = playerToDelete {
                Text("\(player.name) will be removed from the list. Results from past games are kept.")
            }
        }
        .alert("Save Error", isPresented: .init(
            get: { saveErrorMessage != nil },
            set: { if !$0 { saveErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(saveErrorMessage ?? "")
        }
    }
    
    // MARK: - Player Row
    
    /// Tapping the row opens the player's details; only the trailing
    /// ellipsis opens the actions menu.
    private func playerRow(_ player: Player) -> some View {
        HStack(spacing: 8) {
            NavigationLink(destination: PlayerDetailView(player: player, currencySymbol: currencySymbol)) {
                HStack(spacing: 14) {
                    // Avatar
                    Image(systemName: player.avatar)
                        .font(.title2)
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 44, height: 44)
                        .background(AppTheme.accent.opacity(0.12))
                        .clipShape(Circle())
                    
                    // Name & detail
                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("Joined \(player.createdAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            
            // Per-row 3-dots menu
            Menu {
                Button {
                    playerToEdit = player
                } label: {
                    Label("Edit Name", systemImage: "pencil")
                }
                
                Button(role: .destructive) {
                    playerToDelete = player
                    showDeleteConfirmation = true
                } label: {
                    Label("Remove Player", systemImage: "person.badge.minus")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body)
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(player.name)")
        }
        .padding(.vertical, 14)
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .background(AppTheme.cardBackground)
        .cornerRadius(14)
    }
    
    // MARK: - Actions
    
    private func deletePlayer(_ player: Player) {
        withAnimation {
            player.remove(from: modelContext)
            do {
                try modelContext.save()
            } catch {
                print("⚠️ SwiftData save error: \(error)")
                saveErrorMessage = "Failed to remove player: \(error.localizedDescription)"
            }
            playerToDelete = nil
        }
    }
}
