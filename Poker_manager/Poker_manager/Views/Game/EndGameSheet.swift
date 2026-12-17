import SwiftUI

/// One player on the end-game sheet.
struct EndGamePlayer: Identifiable {
    let id: String
    let name: String
    let totalBuyIn: Double
    /// Set for players who already cashed out mid-game; shown read-only.
    let cashedOut: Double?
    /// Chip count to start with for a player still at the table.
    let draft: Double?
}

/// End-game sheet used by the host (local game) and co-admins (live room).
/// Final chip counts must add up to the buy-ins (within 1) before the game
/// can end. Blank counts are 0.
struct EndGameSheet: View {
    let players: [EndGamePlayer]
    let currencySymbol: String
    /// Final chip counts of players still at the table, keyed by player id.
    /// Players left blank are not included.
    let onConfirm: ([String: Double]) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: String?
    @State private var drafts: [String: String] = [:]
    @State private var didLoadDrafts = false

    /// Room for the keyboard toolbar (arrows + Done) above the keyboard
    private static let keyboardBarHeight: CGFloat = 52

    private var sortedPlayers: [EndGamePlayer] {
        players.sorted { $0.totalBuyIn > $1.totalBuyIn }
    }

    /// Players whose count can still be edited, in screen order
    private var editableIds: [String] {
        sortedPlayers.filter { $0.cashedOut == nil }.map(\.id)
    }

    private var totalBuyIns: Double {
        players.reduce(0) { $0 + $1.totalBuyIn }
    }

    private func draftValue(_ id: String) -> Double? {
        let text = (drafts[id] ?? "").trimmingCharacters(in: .whitespaces)
        guard let value = Double(text), value.isFinite else { return nil }
        return value
    }

    private var totalCashOut: Double {
        players.reduce(0) { result, player in
            result + (player.cashedOut ?? draftValue(player.id) ?? 0)
        }
    }

    private var diff: Double { totalCashOut - totalBuyIns }
    private var isBalanced: Bool { abs(diff) <= 1 }
    /// How far the counts are from the pot, e.g. "₪50", shown the same way in the warning and the button.
    private var mismatchAmount: String { Money.format(abs(diff), symbol: currencySymbol) }

    private var hasInvalidEntry: Bool {
        editableIds.contains { id in
            let text = (drafts[id] ?? "").trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return false }
            guard let value = Double(text), value.isFinite else { return true }
            return value < 0
        }
    }

    private var canConfirm: Bool { isBalanced && !hasInvalidEntry }

    var body: some View {
        ScrollView {
            VStack(spacing: AppTheme.spacingL) {
                VStack(spacing: 4) {
                    Text("Verify or update final chip counts for each player")
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)

                    Text("Total must equal the pot of \(Money.format(totalBuyIns, symbol: currencySymbol))")
                        .font(.caption)
                        .foregroundStyle(AppTheme.accent.opacity(0.7))
                }
                .padding(.top)

                LazyVStack(spacing: AppTheme.spacingM) {
                    ForEach(sortedPlayers) { player in
                        playerCard(player)
                    }
                }

                // Balance summary
                if isBalanced {
                    Text("✅ Balanced")
                        .foregroundStyle(AppTheme.profit)
                        .fontWeight(.bold)
                } else {
                    VStack(spacing: 4) {
                        Text("⚠️ Mismatch: \(mismatchAmount) \(diff > 0 ? "over" : "short")")
                            .foregroundStyle(AppTheme.loss)
                            .fontWeight(.bold)
                        Text("Adjust values so the total equals the pot")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Group {
                if isBalanced {
                    SheetPrimaryButton(title: "Calculate Settlement", icon: "flag.checkered", isEnabled: canConfirm) {
                        confirm()
                    }
                } else {
                    SheetPrimaryButton(title: "Balance Required (\(mismatchAmount) off)", isEnabled: false) {}
                }
            }
            // The keyboard's arrows/Done bar floats over the bottom of the
            // sheet without being part of its safe area; keep the button
            // clear of it while a count is being typed
            .padding(.bottom, focusedField != nil ? Self.keyboardBarHeight : 0)
            .background(AppTheme.background)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Button {
                    moveFocus(by: -1)
                } label: {
                    Image(systemName: "chevron.up")
                }

                Button {
                    moveFocus(by: 1)
                } label: {
                    Image(systemName: "chevron.down")
                }

                Spacer()

                Button("Done") {
                    focusedField = nil
                }
            }
        }
        .appSheet(title: "End Game")
        .onAppear(perform: loadDrafts)
    }

    @ViewBuilder
    private func playerCard(_ player: EndGamePlayer) -> some View {
        let isFocused = focusedField == player.id
        let alreadyCashedOut = player.cashedOut != nil

        GlowCard {
            HStack(spacing: AppTheme.spacingS) {
                Image(systemName: "person.circle.fill")
                    .font(.title2)
                    .foregroundStyle(alreadyCashedOut ? AppTheme.accent.opacity(0.3) : AppTheme.accent.opacity(0.6))

                VStack(alignment: .leading, spacing: 2) {
                    Text(player.name)
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if alreadyCashedOut {
                        Text("Cashed Out Mid-Game")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppTheme.accent.opacity(0.12))
                            .clipShape(Capsule())
                    } else {
                        Text("Buy-in: \(Money.format(player.totalBuyIn, symbol: currencySymbol))")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }

                Spacer()

                if let cashedOut = player.cashedOut {
                    Text(Money.format(cashedOut, symbol: currencySymbol))
                        .font(.title2.bold())
                        .foregroundStyle(AppTheme.accent.opacity(0.5))
                        .frame(width: 110, alignment: .trailing)
                } else {
                    TextField(currencySymbol, text: Binding(
                        get: { drafts[player.id] ?? "" },
                        set: { drafts[player.id] = $0 }
                    ))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(AppTheme.accent)
                    .font(.title2)
                    .fontWeight(.bold)
                    .frame(width: 110)
                    .padding(10)
                    .background(AppTheme.inputBackground)
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(
                                isFocused ? AppTheme.inputBorderFocused : AppTheme.inputBorderDefault,
                                lineWidth: isFocused ? 2 : 1
                            )
                    )
                    .focused($focusedField, equals: player.id)
                    .animation(.easeInOut(duration: 0.2), value: isFocused)
                }
            }
            .padding()
        }
        .frame(minHeight: 64)

        if !alreadyCashedOut, let value = draftValue(player.id), player.totalBuyIn > 0, value > player.totalBuyIn * 5 {
            Text("⚠️ Unusually high — double-check this value")
                .font(.caption2)
                .foregroundStyle(AppTheme.loss.opacity(0.8))
                .padding(.horizontal, 4)
                .transition(.opacity)
        }
    }

    // MARK: - Helpers

    private func loadDrafts() {
        guard !didLoadDrafts else { return }
        didLoadDrafts = true
        for player in players where player.cashedOut == nil {
            if let draft = player.draft {
                drafts[player.id] = draft == draft.rounded() ? String(format: "%.0f", draft) : String(draft)
            }
        }
    }

    private func confirm() {
        guard canConfirm else { return }
        var counts: [String: Double] = [:]
        for id in editableIds {
            if let value = draftValue(id) {
                counts[id] = value
            }
        }
        onConfirm(counts)
        dismiss()
    }

    private func moveFocus(by offset: Int) {
        guard let current = focusedField,
              let index = editableIds.firstIndex(of: current) else { return }
        let next = index + offset
        guard editableIds.indices.contains(next) else { return }
        focusedField = editableIds[next]
    }
}
