import SwiftUI

/// A player still at the table who can cash out.
struct CashOutChoice: Identifiable {
    let id: String
    let name: String
    let avatar: String
    let totalBuyIn: Double
}

/// Cash-out sheet used by the host (local game) and co-admins (live room).
/// It only collects the input; the caller records the cash-out.
struct CashOutSheet: View {
    let players: [CashOutChoice]
    let currencySymbol: String
    let onConfirm: (CashOutChoice, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedId: String?
    @State private var amount = ""

    private let columns = [
        GridItem(.flexible()),
        GridItem(.flexible())
    ]

    private var selectedPlayer: CashOutChoice? {
        guard let selectedId else { return nil }
        return players.first { $0.id == selectedId }
    }

    /// Cash-outs can be zero (lost everything) but not negative.
    private var amountValue: Double? {
        guard let value = Double(amount), value.isFinite, value >= 0 else { return nil }
        return value
    }

    private var canConfirm: Bool {
        selectedPlayer != nil && amountValue != nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text("Select a player leaving the table\nand enter their chip count")
                    .font(.subheadline)
                    .foregroundStyle(.gray)
                    .multilineTextAlignment(.center)
                    .padding(.top)

                if players.isEmpty {
                    Text("Everyone has cashed out.")
                        .foregroundStyle(AppTheme.textSecondary)
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(players) { player in
                            playerTile(player)
                        }
                    }
                    .padding(.horizontal)
                }

                // Chip count
                VStack(spacing: 8) {
                    Text("Chip Count")
                        .foregroundStyle(AppTheme.textSecondary)

                    // Symbol and amount sit together in the middle
                    HStack(spacing: 6) {
                        Spacer(minLength: 0)
                        Text(currencySymbol)
                            .foregroundStyle(AppTheme.accent)
                            .font(.title)
                        TextField("0", text: $amount)
                            .keyboardType(.numberPad)
                            .foregroundStyle(.white)
                            .font(.system(size: 40, weight: .bold))
                            .multilineTextAlignment(.leading)
                            .fixedSize()
                        Spacer(minLength: 0)
                    }

                    if let player = selectedPlayer, let value = amountValue {
                        let profit = value - player.totalBuyIn
                        HStack(spacing: 4) {
                            Image(systemName: profit >= 0 ? "arrow.up.right" : "arrow.down.right")
                            Text(Money.signed(profit, symbol: currencySymbol))
                        }
                        .font(.subheadline.bold())
                        .foregroundStyle(profit >= 0 ? AppTheme.profit : AppTheme.loss)
                    }
                }
                .padding()
            }
            .padding(.vertical)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            SheetPrimaryButton(title: "Confirm Cash Out", icon: "banknote", isEnabled: canConfirm) {
                confirm()
            }
        }
        .appSheet(title: "Cash Out")
    }

    private func playerTile(_ player: CashOutChoice) -> some View {
        let isSelected = selectedId == player.id
        return Button {
            selectedId = player.id
        } label: {
            VStack(spacing: 6) {
                Image(systemName: player.avatar)
                    .font(.largeTitle)
                    .foregroundStyle(isSelected ? AppTheme.accent : .gray)
                Text(player.name)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("In: \(Money.format(player.totalBuyIn, symbol: currencySymbol))")
                    .font(.caption2)
                    .foregroundStyle(.gray)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? AppTheme.accent.opacity(0.1) : AppTheme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? AppTheme.accent : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }

    private func confirm() {
        guard let player = selectedPlayer, let value = amountValue else { return }
        onConfirm(player, value)
        dismiss()
    }
}
