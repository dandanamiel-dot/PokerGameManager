
import SwiftUI
import SwiftData

struct NewGameSheet: View {
    let groupId: String
    
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    @Query private var players: [Player]
    @State private var selectedPlayerIds: Set<UUID> = []
    @State private var buyInAmount: String = "500" // Default buy-in
    @State private var showAddPlayer = false
    @State private var saveErrorMessage: String?
    
    init(groupId: String = "local") {
        self.groupId = groupId
        let gId = groupId
        _players = Query(
            filter: #Predicate<Player> { $0.groupId == gId && $0.isArchived == false },
            sort: \Player.name
        )
    }
    
    var body: some View {
        NavigationView {
            ZStack {
                AppTheme.background.ignoresSafeArea()
                
                VStack(spacing: 24) {
                    Text("New Game Session")
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .padding(.top)
                    
                    // Default Buy-In
                    VStack(alignment: .leading) {
                        Text("Initial Buy-In")
                            .foregroundStyle(AppTheme.textSecondary)
                        
                        TextField("Amount", text: $buyInAmount)
                            .keyboardType(.numberPad)
                            .padding()
                            .background(AppTheme.cardBackground)
                            .cornerRadius(12)
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal)
                    
                    // Player Selection
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Select Players")
                                .foregroundStyle(AppTheme.textSecondary)
                            Spacer()
                            Button {
                                showAddPlayer = true
                            } label: {
                                Image(systemName: "person.badge.plus")
                                    .foregroundStyle(AppTheme.accent)
                            }
                        }
                        .padding(.horizontal)
                        
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                                ForEach(players) { player in
                                    Button {
                                        if selectedPlayerIds.contains(player.id) {
                                            selectedPlayerIds.remove(player.id)
                                        } else {
                                            selectedPlayerIds.insert(player.id)
                                        }
                                    } label: {
                                        VStack {
                                            Image(systemName: player.avatar)
                                                .font(.largeTitle)
                                                .foregroundStyle(selectedPlayerIds.contains(player.id) ? AppTheme.accent : .gray)
                                            Text(player.name)
                                                .font(.caption)
                                                .foregroundStyle(.white)
                                        }
                                        .padding()
                                        .frame(maxWidth: .infinity)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(selectedPlayerIds.contains(player.id) ? AppTheme.accent.opacity(0.1) : AppTheme.cardBackground)
                                                .stroke(selectedPlayerIds.contains(player.id) ? AppTheme.accent : Color.clear, lineWidth: 2)
                                        )
                                    }
                                }
                            }
                            .padding()
                        }
                    }
                    
                    Spacer()
                    
                    // #12 Min 2 player hint
                    if selectedPlayerIds.count < 2 && !players.isEmpty {
                        Text(selectedPlayerIds.isEmpty ? "Select at least 2 players to start" : "Need one more player — select at least 2")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .transition(.opacity)
                    }
                    
                    AccentButton(title: "Start Game") {
                        startGame()
                    }
                    .disabled(selectedPlayerIds.count < 2)
                    .opacity(selectedPlayerIds.count < 2 ? 0.5 : 1)
                    .padding(.bottom)
                }
            }
            .navigationTitle("")
            .navigationBarHidden(true)
        }
        .sheet(isPresented: $showAddPlayer) {
            AddPlayerView(groupId: groupId)
        }
        .alert("Save Error", isPresented: .init(
            get: { saveErrorMessage != nil },
            set: { if !$0 { saveErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(saveErrorMessage ?? "")
        }
    } // end var body
    
    private func startGame() {
        let game = GameSession(groupId: groupId)
        let initialAmount = Double(buyInAmount) ?? 0
        
        let selected = players.filter { selectedPlayerIds.contains($0.id) }
        for player in selected {
            let session = PlayerSession(player: player)
            if initialAmount > 0 {
                session.addBuyIn(amount: initialAmount)
            }
            game.playerSessions.append(session)
        }
        
        modelContext.insert(game)
        do {
            try modelContext.save()
        } catch {
            print("⚠️ SwiftData save error: \(error)")
            saveErrorMessage = "Failed to save game: \(error.localizedDescription)"
            return
        }
        dismiss()
    }
}

// View for adding a player on the fly
struct AddPlayerView: View {
    let groupId: String
    
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var nameFieldFocused: Bool
    @State private var saveErrorMessage: String?
    
    init(groupId: String = "local") {
        self.groupId = groupId
    }
    
    var body: some View {
        NavigationView {
            ZStack {
                AppTheme.background.ignoresSafeArea()
                
                VStack(spacing: 24) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 50))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.top, 20)
                    
                    Text("Add New Player")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                    
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Player Name")
                            .font(.caption)
                            .foregroundStyle(.gray)
                        
                        TextField("e.g. Alex", text: $name)
                            .foregroundStyle(.white)
                            .padding()
                            .background(Color.white.opacity(0.08))
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(AppTheme.accent.opacity(0.3), lineWidth: 1)
                            )
                            .focused($nameFieldFocused)
                    }
                    .padding(.horizontal, 24)
                    
                    AccentButton(title: "Save Player", icon: "checkmark") {
                        let player = Player(name: name.trimmingCharacters(in: .whitespaces), groupId: groupId)
                        modelContext.insert(player)
                        do {
                            try modelContext.save()
                            dismiss()
                        } catch {
                            print("⚠️ SwiftData save error: \(error)")
                            saveErrorMessage = "Failed to save player: \(error.localizedDescription)"
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .opacity(name.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
                    
                    Spacer()
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
        }
        .onAppear {
            nameFieldFocused = true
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
}
