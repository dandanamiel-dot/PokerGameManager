
import SwiftUI
import SwiftData

struct EditPlayerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    
    let player: Player
    @State private var playerName: String = ""
    @State private var saveErrorMessage: String?
    
    private var trimmedName: String {
        playerName.trimmingCharacters(in: .whitespaces)
    }
    
    var body: some View {
        VStack(spacing: 24) {
            GlowCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Player Name")
                        .foregroundStyle(AppTheme.textSecondary)
                        .font(.caption)
                    
                    TextField("Enter name", text: $playerName)
                        .foregroundStyle(.white)
                        .font(.title3)
                        .padding()
                        .background(Color.black.opacity(0.3))
                        .cornerRadius(12)
                        .submitLabel(.done)
                        .onSubmit {
                            if !trimmedName.isEmpty { saveChanges() }
                        }
                }
                .padding()
            }
            
            Spacer()
        }
        .padding()
        .appSheet(
            title: "Edit Player",
            actionTitle: "Save",
            actionEnabled: !trimmedName.isEmpty,
            action: saveChanges
        )
        .onAppear {
            playerName = player.name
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
    
    private func saveChanges() {
        player.name = trimmedName
        do {
            try modelContext.save()
        } catch {
            print("⚠️ SwiftData save error: \(error)")
            saveErrorMessage = "Failed to save player: \(error.localizedDescription)"
            return
        }
        dismiss()
    }
}
