import SwiftUI
import SwiftData

struct EditGameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var game: GameSession
    /// Date and notes when the sheet opened, to tell whether to share a change
    @State private var original: (date: Date, notes: String?)?

    var body: some View {
        // Changes apply as you type, so the only button is "Done".
        Form {
            Section(header: Text("Game Details").foregroundStyle(AppTheme.accent)) {
                DatePicker("Date", selection: $game.date)
                    .foregroundStyle(.white)
                    .listRowBackground(AppTheme.cardBackground)

                TextField("Notes", text: Binding(
                    get: { game.notes ?? "" },
                    set: { game.notes = $0.isEmpty ? nil : $0 }
                ))
                .foregroundStyle(.white)
                .listRowBackground(AppTheme.cardBackground)
            }

            if game.status == .completed {
                Section(header: Text("Status").foregroundStyle(AppTheme.accent)) {
                    HStack {
                        Text("Status")
                            .foregroundStyle(.white)
                        Spacer()
                        Text("Completed")
                            .foregroundStyle(AppTheme.profit)
                            .fontWeight(.bold)
                    }
                    .listRowBackground(AppTheme.cardBackground)

                    Button("Re-open Game") {
                        game.status = .active
                        game.endedAt = nil
                        dismiss()
                    }
                    .foregroundStyle(AppTheme.accent)
                    .listRowBackground(AppTheme.cardBackground)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .appSheet(title: "Edit Game", cancelTitle: "Done")
        .onAppear {
            original = (game.date, game.notes)
            // Keep the group's id for this game even if its date changes
            if game.sharedGameId == nil, game.status == .completed, GroupHistorySync.isShared(game.groupId) {
                game.sharedGameId = GroupHistorySync.sharedId(for: game)
            }
        }
        .onDisappear {
            guard let original, original.date != game.date || original.notes != game.notes else { return }
            // Re-opened games are shared again when they end
            GroupHistorySync.shared.upload(game, context: modelContext)
        }
    }
}
