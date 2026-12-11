import SwiftUI
import SwiftData

struct NewGameSheet: View {
    let groupId: String
    let currencySymbol: String
    /// Called after the game was saved and the sheet dismissed (e.g. to open the table).
    var onStarted: (() -> Void)? = nil
    
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    
    @Query private var players: [Player]
    @State private var selectedPlayerIds: Set<UUID> = []
    @State private var buyInAmount: String
    @State private var showAddPlayer = false
    @State private var saveErrorMessage: String?
    
    init(groupId: String = "local", currencySymbol: String = "₪", defaultBuyIn: Double? = nil, onStarted: (() -> Void)? = nil) {
        self.groupId = groupId
        self.currencySymbol = currencySymbol
        self.onStarted = onStarted
        if let defaultBuyIn, defaultBuyIn > 0 {
            _buyInAmount = State(initialValue: String(format: "%.0f", defaultBuyIn))
        } else {
            _buyInAmount = State(initialValue: "500")
        }
        let gId = groupId
        _players = Query(
            filter: #Predicate<Player> { $0.groupId == gId && $0.isArchived == false },
            sort: \Player.name
        )
    }
    
    /// Initial buy-in as a number; 0 when the field is empty or not a number.
    private var initialAmount: Double {
        let normalized = buyInAmount
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized) ?? 0
    }
    
    private var canStart: Bool {
        selectedPlayerIds.count >= 2 && initialAmount > 0
    }
    
    private var startHint: String? {
        if players.isEmpty {
            return "Add players with the + button to start"
        }
        if selectedPlayerIds.isEmpty {
            return "Select at least 2 players to start"
        }
        if selectedPlayerIds.count < 2 {
            return "Need one more player — select at least 2"
        }
        if initialAmount <= 0 {
            return "Enter an initial buy-in above 0"
        }
        return nil
    }
    
    var body: some View {
        VStack(spacing: 24) {
            // Initial Buy-In
            VStack(alignment: .leading) {
                Text("Initial Buy-In")
                    .foregroundStyle(AppTheme.textSecondary)
                
                HStack(spacing: 8) {
                    Text(currencySymbol)
                        .font(.title3.bold())
                        .foregroundStyle(AppTheme.accent)
                    TextField("Amount", text: $buyInAmount)
                        .keyboardType(.decimalPad)
                        .foregroundStyle(.white)
                }
                .padding()
                .background(AppTheme.cardBackground)
                .cornerRadius(12)
            }
            .padding(.horizontal)
            .padding(.top)
            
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
                    .accessibilityLabel("Add Player")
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
            
            // #12 What is still missing before the game can start
            if let hint = startHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }
            
            AccentButton(title: "Start Game", icon: "suit.spade.fill") {
                startGame()
            }
            .disabled(!canStart)
            .opacity(canStart ? 1 : 0.5)
            .padding(.bottom)
        }
        .appSheet(title: "New Game")
        .sheet(isPresented: $showAddPlayer) {
            AddPlayerView(groupId: groupId) { player in
                // Select the player that was just added
                selectedPlayerIds.insert(player.id)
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
    } // end var body
    
    private func startGame() {
        let amount = initialAmount
        guard selectedPlayerIds.count >= 2, amount > 0 else { return }
        
        let game = GameSession(groupId: groupId)
        let selected = players.filter { selectedPlayerIds.contains($0.id) }
        for player in selected {
            let session = PlayerSession(player: player)
            session.addBuyIn(amount: amount)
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
        if let onStarted {
            // Let the sheet finish closing before switching screens
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                onStarted()
            }
        }
    }
}

// View for adding a player on the fly
struct AddPlayerView: View {
    let groupId: String
    /// Called with the new player after it was saved.
    var onAdded: ((Player) -> Void)? = nil
    
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var nameFieldFocused: Bool
    @State private var saveErrorMessage: String?
    
    init(groupId: String = "local", onAdded: ((Player) -> Void)? = nil) {
        self.groupId = groupId
        self.onAdded = onAdded
    }
    
    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespaces)
    }
    
    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 50))
                .foregroundStyle(AppTheme.accent)
                .padding(.top, 20)
            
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
                    .submitLabel(.done)
                    .onSubmit {
                        if !trimmedName.isEmpty { savePlayer() }
                    }
            }
            .padding(.horizontal, 24)
            
            Spacer()
        }
        .appSheet(
            title: "Add Player",
            actionTitle: "Save",
            actionEnabled: !trimmedName.isEmpty,
            action: savePlayer
        )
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
    
    private func savePlayer() {
        guard !trimmedName.isEmpty else { return }
        let player = Player(name: trimmedName, groupId: groupId)
        modelContext.insert(player)
        do {
            try modelContext.save()
            onAdded?(player)
            dismiss()
        } catch {
            print("⚠️ SwiftData save error: \(error)")
            saveErrorMessage = "Failed to save player: \(error.localizedDescription)"
        }
    }
}
