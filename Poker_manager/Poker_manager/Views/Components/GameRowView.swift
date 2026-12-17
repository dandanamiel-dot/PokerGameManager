import SwiftUI

/// One game in a list (Home "Recent Games", History "Past Sessions").
/// Tapping the row opens the game; the visible ellipsis menu (and a
/// long-press context menu, for power users) holds Edit / Re-open / Delete.
struct GameRowView: View {
    let game: GameSession
    let currencySymbol: String
    var onOpen: () -> Void
    var onEdit: () -> Void
    var onReopen: () -> Void
    var onDelete: () -> Void

    var body: some View {
        GlowCard {
            HStack(spacing: 8) {
                Button(action: onOpen) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(game.date.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.white)
                                .fontWeight(.medium)
                            Text(pluralize(game.playerCount, "player"))
                                .foregroundStyle(AppTheme.textSecondary)
                                .font(.caption)
                        }

                        Spacer()

                        Text(Money.format(game.totalPot, symbol: currencySymbol))
                            .foregroundStyle(AppTheme.accent)
                            .fontWeight(.bold)

                        statusPill
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Menu {
                    menuItems
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body)
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Game actions")
            }
            .padding()
        }
        .contextMenu {
            menuItems
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        if game.status == .active {
            Text("LIVE")
                .font(.caption2.bold())
                .foregroundStyle(.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.green.opacity(0.2))
                .clipShape(Capsule())
        } else {
            Text("ENDED")
                .font(.caption2.bold())
                .foregroundStyle(.red)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.red.opacity(0.2))
                .clipShape(Capsule())
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        Button {
            onEdit()
        } label: {
            Label("Edit Details", systemImage: "pencil")
        }

        if game.status == .completed {
            Button {
                onReopen()
            } label: {
                Label("Re-open Game", systemImage: "arrow.uturn.backward")
            }
        }

        Button(role: .destructive) {
            onDelete()
        } label: {
            Label("Delete Game", systemImage: "trash")
        }
    }
}
