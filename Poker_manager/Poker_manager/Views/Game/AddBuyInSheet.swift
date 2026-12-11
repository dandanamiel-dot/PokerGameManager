import SwiftUI

/// Someone who can get a buy-in: a player in the game, or one who could join it.
struct BuyInChoice: Identifiable {
    let id: String
    let name: String
    let avatar: String
    /// What they've bought in for so far in this game
    let currentBuyIn: Double
}

/// Who a confirmed buy-in is for.
enum BuyInTarget {
    case existing(BuyInChoice)
    case newPlayer(name: String)
}

/// Buy-in sheet used by the host (local game) and co-admins (live room).
/// It only collects the input; the caller records the buy-in.
struct AddBuyInSheet: View {
    let choices: [BuyInChoice]
    /// Prefilled amount, usually the group's default buy-in
    let defaultAmount: Double?
    let currencySymbol: String
    let onConfirm: (BuyInTarget, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedId: String?
    @State private var newPlayerName = ""
    @State private var amount = ""

    private let columns = [
        GridItem(.flexible()),
        GridItem(.flexible())
    ]

    private var enteredName: String {
        newPlayerName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Buy-ins must be more than zero.
    private var amountValue: Double? {
        guard let value = Double(amount), value.isFinite, value > 0 else { return nil }
        return value
    }

    private var target: BuyInTarget? {
        if let id = selectedId, let choice = choices.first(where: { $0.id == id }) {
            return .existing(choice)
        }
        guard !enteredName.isEmpty else { return nil }
        if let match = choices.first(where: { $0.name.caseInsensitiveCompare(enteredName) == .orderedSame }) {
            return .existing(match)
        }
        return .newPlayer(name: enteredName)
    }

    private var currentInvestment: Double? {
        guard let target else { return nil }
        switch target {
        case .existing(let choice): return choice.currentBuyIn
        case .newPlayer: return 0
        }
    }

    private var canConfirm: Bool {
        target != nil && amountValue != nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Player selection
                if choices.isEmpty {
                    Text("No players yet. Add one by name below.")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.top)
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(choices) { choice in
                            choiceTile(choice)
                        }
                    }
                    .padding(.horizontal)
                }

                TextField("", text: $newPlayerName, prompt: Text("Or add a new player").foregroundColor(.gray))
                    .foregroundStyle(.white)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .padding()
                    .background(RoundedRectangle(cornerRadius: 12).fill(AppTheme.inputBackground))
                    .padding(.horizontal)
                    .onChange(of: newPlayerName) { _, newValue in
                        if !newValue.isEmpty { selectedId = nil }
                    }

                // Amount
                VStack(spacing: 8) {
                    Text("Amount")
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

                    if let currentInvestment {
                        HStack {
                            Text("Current: \(Money.format(currentInvestment, symbol: currencySymbol))")
                            Spacer()
                            if let value = amountValue {
                                Text("New Total: \(Money.format(currentInvestment + value, symbol: currencySymbol))")
                                    .foregroundStyle(AppTheme.accent)
                                    .bold()
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.gray)
                        .padding(.top, 4)
                    }
                }
                .padding()
            }
            .padding(.vertical)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            SheetPrimaryButton(title: "Confirm Buy-In", icon: "plus.circle.fill", isEnabled: canConfirm) {
                confirm()
            }
        }
        .appSheet(title: "Add Buy-In")
        .onAppear {
            if amount.isEmpty, let defaultAmount, defaultAmount > 0 {
                amount = String(format: "%.0f", defaultAmount)
            }
        }
    }

    private func choiceTile(_ choice: BuyInChoice) -> some View {
        let isSelected = selectedId == choice.id
        return Button {
            selectedId = choice.id
            newPlayerName = ""
        } label: {
            VStack(spacing: 6) {
                Image(systemName: choice.avatar)
                    .font(.largeTitle)
                    .foregroundStyle(isSelected ? AppTheme.accent : .gray)
                Text(choice.name)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if choice.currentBuyIn > 0 {
                    Text("In: \(Money.format(choice.currentBuyIn, symbol: currencySymbol))")
                        .font(.caption2)
                        .foregroundStyle(.gray)
                }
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
        guard let target, let value = amountValue else { return }
        onConfirm(target, value)
        dismiss()
    }
}
