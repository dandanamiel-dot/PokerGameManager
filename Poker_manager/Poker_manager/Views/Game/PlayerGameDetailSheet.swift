import SwiftUI
import Charts

/// One player's game, for PlayerGameDetailSheet. Built from the host's local
/// PlayerSession or from a live room, so both phones show the same sheet.
struct PlayerGameDetail {
    struct BuyInEntry: Identifiable {
        let id: String
        let amount: Double
        let timestamp: Date
    }

    let name: String
    let joinedAt: Date
    let buyIns: [BuyInEntry]
    /// Set once they cashed out, mid-game or with the final count
    let cashOut: Double?
    /// When they left mid-game; nil for a final count at the end
    let cashOutTime: Date?

    var hasCashedOut: Bool { cashOut != nil }
    var totalBuyIn: Double { buyIns.reduce(0) { $0 + $1.amount } }
    var profitLoss: Double { (cashOut ?? 0) - totalBuyIn }
}

extension PlayerGameDetail {
    init(session: PlayerSession) {
        self.init(
            name: session.player?.name ?? "Unknown",
            joinedAt: session.joinedAt,
            buyIns: session.buyIns.map { BuyInEntry(id: $0.id.uuidString, amount: $0.amount, timestamp: $0.timestamp) },
            cashOut: session.cashOut,
            cashOutTime: session.cashOutTime
        )
    }

    /// Same meaning as the local version: joined with the first buy-in, and a
    /// final count recorded by End Game has no cash-out time.
    init?(room: GameRoom, playerId: String) {
        guard let player = room.players.first(where: { $0.id == playerId }) else { return nil }
        let events = room.buyInTimeline.filter { $0.playerId == playerId }
        let buyIns = events.filter { $0.isCashOut != true }
        let cashOutEvent = events.last { $0.isCashOut == true }
        var cashOutTime: Date? = nil
        if let cashOutEvent, !RoomReducer.isFinalCount(cashOutEvent, in: room) {
            cashOutTime = cashOutEvent.timestamp
        }
        self.init(
            name: player.name,
            joinedAt: buyIns.map(\.timestamp).min() ?? room.createdAt,
            buyIns: buyIns.map { BuyInEntry(id: $0.id, amount: $0.amount, timestamp: $0.timestamp) },
            cashOut: player.cashOut,
            cashOutTime: cashOutTime
        )
    }
}

/// A player's buy-ins and result in one game. Presentation only: the host
/// passes a PlayerSession (read live, so it updates while open), co-admins
/// and viewers a PlayerGameDetail built from the room.
struct PlayerGameDetailSheet: View {
    private let session: PlayerSession?
    private let roomDetail: PlayerGameDetail?
    let currencySymbol: String

    init(playerSession: PlayerSession, currencySymbol: String) {
        self.session = playerSession
        self.roomDetail = nil
        self.currencySymbol = currencySymbol
    }

    init(detail: PlayerGameDetail, currencySymbol: String) {
        self.session = nil
        self.roomDetail = detail
        self.currencySymbol = currencySymbol
    }

    /// Read in body, so changes to the PlayerSession refresh the sheet
    private var detail: PlayerGameDetail {
        if let session {
            return PlayerGameDetail(session: session)
        }
        if let roomDetail {
            return roomDetail
        }
        return PlayerGameDetail(name: "Unknown", joinedAt: Date(), buyIns: [], cashOut: nil, cashOutTime: nil)
    }

    var body: some View {
        PlayerGameDetailContent(detail: detail, currencySymbol: currencySymbol)
    }
}

private struct PlayerGameDetailContent: View {
    let detail: PlayerGameDetail
    let currencySymbol: String
    
    // MARK: - Computed props
    private var playerName: String { detail.name }
    
    private var sortedBuyIns: [PlayerGameDetail.BuyInEntry] {
        detail.buyIns.sorted { $0.timestamp < $1.timestamp }
    }
    
    /// Cumulative buy-in data points for the sparkline
    private var cumulativeData: [(index: Int, total: Double, buyIn: PlayerGameDetail.BuyInEntry)] {
        var running = 0.0
        return sortedBuyIns.enumerated().map { (i, b) in
            running += b.amount
            return (index: i + 1, total: running, buyIn: b)
        }
    }
    
    private var isActive: Bool { !detail.hasCashedOut }
    
    private var netResult: Double { detail.profitLoss }
    
    /// Final counts at the end have no time and no row of their own
    private var showsCashOutRow: Bool { detail.hasCashedOut && detail.cashOutTime != nil }

    // MARK: - Body
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // MARK: - Header card
                headerCard
                
                // MARK: - Stats row
                statsRow
                
                // MARK: - Buy-in timeline chart (only if > 1 buy-in)
                if sortedBuyIns.count > 1 {
                    buyInSparkline
                }
                
                // MARK: - Buy-in activity list
                activityList
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .appSheet(title: playerName, cancelTitle: "Done")
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
        .presentationBackground(AppTheme.background)
    }
    
    // MARK: - Header Card
    @ViewBuilder
    private var headerCard: some View {
        VStack(spacing: 12) {
            // Avatar circle
            ZStack {
                Circle()
                    .fill(AppTheme.accent.opacity(0.15))
                    .frame(width: 72, height: 72)
                Text(String(playerName.prefix(1)).uppercased())
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.accent)
            }
            
            Text(playerName)
                .font(.title2.bold())
                .foregroundStyle(.white)
            
            // Status badge
            HStack(spacing: 6) {
                Circle()
                    .fill(isActive ? AppTheme.accent : AppTheme.textSecondary)
                    .frame(width: 8, height: 8)
                Text(isActive ? "Still Playing" : "Cashed Out")
                    .font(.caption.bold())
                    .foregroundStyle(isActive ? AppTheme.accent : AppTheme.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background((isActive ? AppTheme.accent : AppTheme.textSecondary).opacity(0.12))
            .clipShape(Capsule())
            
            // Joined time
            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .font(.caption2)
                Text("Joined \(detail.joinedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
            }
            .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(AppTheme.cardBackground)
        .cornerRadius(20)
        .padding(.top, 12)
    }
    
    // MARK: - Stats Row
    @ViewBuilder
    private var statsRow: some View {
        HStack(spacing: 12) {
            statCell(
                icon: "plus.circle.fill",
                iconColor: AppTheme.accent,
                label: "Total Buy-In",
                value: Money.format(detail.totalBuyIn, symbol: currencySymbol)
            )
            
            if detail.hasCashedOut {
                statCell(
                    icon: "arrow.right.circle.fill",
                    iconColor: AppTheme.textSecondary,
                    label: "Cashed Out",
                    value: Money.format(detail.cashOut ?? 0, symbol: currencySymbol)
                )
                
                statCell(
                    icon: netResult >= 0 ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill",
                    iconColor: netResult >= 0 ? AppTheme.profit : AppTheme.loss,
                    label: "Net Result",
                    value: Money.signed(netResult, symbol: currencySymbol),
                    valueColor: netResult >= 0 ? AppTheme.profit : AppTheme.loss
                )
            } else {
                statCell(
                    icon: "number.circle.fill",
                    iconColor: AppTheme.textSecondary,
                    label: detail.buyIns.count == 1 ? "Buy-in" : "Buy-ins",
                    value: "\(detail.buyIns.count)"
                )
            }
        }
    }
    
    @ViewBuilder
    private func statCell(icon: String, iconColor: Color, label: String, value: String, valueColor: Color = .white) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(iconColor)
            Text(value)
                .font(.headline.bold())
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(AppTheme.cardBackground)
        .cornerRadius(16)
    }
    
    // MARK: - Buy-in sparkline chart
    @ViewBuilder
    private var buyInSparkline: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Buy-In Progression")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
            
            Chart(cumulativeData, id: \.index) { point in
                AreaMark(
                    x: .value("Buy-in #", point.index),
                    y: .value("Total", point.total)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [AppTheme.accent.opacity(0.4), AppTheme.accent.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                
                LineMark(
                    x: .value("Buy-in #", point.index),
                    y: .value("Total", point.total)
                )
                .foregroundStyle(AppTheme.accent)
                .lineStyle(StrokeStyle(lineWidth: 2))
                
                PointMark(
                    x: .value("Buy-in #", point.index),
                    y: .value("Total", point.total)
                )
                .foregroundStyle(AppTheme.accent)
                .symbolSize(40)
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(Color.white.opacity(0.1))
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(Money.format(v, symbol: currencySymbol))
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks { value in
                    if let i = value.as(Int.self) {
                        AxisValueLabel {
                            Text("#\(i)")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                }
            }
            .frame(height: 130)
        }
        .padding(16)
        .background(AppTheme.cardBackground)
        .cornerRadius(20)
    }
    
    // MARK: - Activity list
    @ViewBuilder
    private var activityList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Activity Timeline")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
            
            VStack(spacing: 0) {
                // Joined event
                activityRow(
                    icon: "person.fill.badge.plus",
                    iconColor: AppTheme.textSecondary,
                    title: "Joined the game",
                    time: detail.joinedAt,
                    amount: nil,
                    isLast: sortedBuyIns.isEmpty && !showsCashOutRow
                )
                
                // Buy-in events
                ForEach(Array(sortedBuyIns.enumerated()), id: \.element.id) { index, buyIn in
                    activityRow(
                        icon: "plus.circle.fill",
                        iconColor: AppTheme.accent,
                        title: "Buy-in #\(index + 1)",
                        time: buyIn.timestamp,
                        amount: buyIn.amount,
                        isLast: index == sortedBuyIns.count - 1 && !showsCashOutRow
                    )
                }
                
                // Cash out event
                if detail.hasCashedOut, let cashOutTime = detail.cashOutTime {
                    activityRow(
                        icon: "arrow.right.circle.fill",
                        iconColor: AppTheme.textSecondary,
                        title: "Cashed out",
                        time: cashOutTime,
                        amount: detail.cashOut,
                        isLast: true
                    )
                }
            }
        }
        .padding(16)
        .background(AppTheme.cardBackground)
        .cornerRadius(20)
    }
    
    @ViewBuilder
    private func activityRow(icon: String, iconColor: Color, title: String, time: Date, amount: Double?, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Timeline line + dot
            VStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundStyle(iconColor)
                    .frame(width: 28, height: 28)
                
                if !isLast {
                    Rectangle()
                        .fill(Color.white.opacity(0.1))
                        .frame(width: 1.5)
                        .frame(maxHeight: .infinity)
                        .padding(.vertical, 2)
                }
            }
            .frame(width: 28)
            
            // Content
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                    Spacer()
                    if let amt = amount {
                        Text(Money.format(amt, symbol: currencySymbol))
                            .font(.subheadline.bold())
                            .foregroundStyle(iconColor)
                    }
                }
                Text(time.formatted(date: .omitted, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .padding(.bottom, isLast ? 4 : 16)
        }
    }
}
