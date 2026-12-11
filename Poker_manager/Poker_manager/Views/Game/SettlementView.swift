import SwiftUI

/// Who pays whom at the end of a game. Used by the host's game screen and
/// the live room screen.
struct SettlementView: View {
    let transfers: [SettlementCalculator.Transfer]
    let currencySymbol: String

    init(transfers: [SettlementCalculator.Transfer], currencySymbol: String) {
        self.transfers = transfers
        self.currencySymbol = currencySymbol
    }

    init(viewModel: GameViewModel, currencySymbol: String) {
        self.init(
            transfers: viewModel.generateTransactions().map {
                SettlementCalculator.Transfer(from: $0.from, to: $0.to, amount: $0.amount)
            },
            currencySymbol: currencySymbol
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text("The game has ended. Here is how to settle debts.")
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top)

                if transfers.isEmpty {
                    Text("Everyone is even. No transfers needed.")
                        .font(.headline)
                        .foregroundStyle(AppTheme.accent)
                        .padding(.vertical)
                } else {
                    VStack(spacing: 16) {
                        ForEach(Array(transfers.enumerated()), id: \.offset) { _, transfer in
                            transferCard(transfer)
                        }
                    }
                }

                ShareLink(
                    item: settlementText,
                    subject: Text("Poker Settlement")
                ) {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("Share Settlement")
                    }
                    .font(.headline)
                    .foregroundStyle(AppTheme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(AppTheme.accent, lineWidth: 1.5)
                    )
                }
            }
            .padding()
        }
        .appSheet(title: "Settlement", cancelTitle: "Done")
    }

    private func transferCard(_ transfer: SettlementCalculator.Transfer) -> some View {
        GlowCard {
            HStack {
                VStack(alignment: .leading) {
                    Text(transfer.from)
                        .fontWeight(.bold)
                        .foregroundStyle(AppTheme.loss)
                    Text("Pays")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                Spacer()

                VStack {
                    Text("\(currencySymbol)\(transfer.amount, specifier: "%.0f")")
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                    Image(systemName: "arrow.right")
                        .foregroundStyle(AppTheme.accent)
                }

                Spacer()

                VStack(alignment: .trailing) {
                    Text(transfer.to)
                        .fontWeight(.bold)
                        .foregroundStyle(AppTheme.profit)
                    Text("Receives")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .padding()
        }
    }

    // MARK: - Settlement Text for Sharing
    private var settlementText: String {
        var lines: [String] = [
            "🃏 Poker Game Settlement 🃏",
            "--------------------------"
        ]

        if transfers.isEmpty {
            lines.append("No settlements needed. Everyone is balanced!")
        } else {
            for t in transfers {
                lines.append("💸 \(t.from) pays \(t.to): \(currencySymbol)\(String(format: "%.0f", t.amount))")
            }
        }

        return lines.joined(separator: "\n")
    }
}
