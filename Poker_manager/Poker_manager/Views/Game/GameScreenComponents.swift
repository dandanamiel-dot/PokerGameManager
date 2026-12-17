import SwiftUI
import SwiftData
import Charts

// Pieces shared by the host's game screen (GameSessionView) and the live
// room screen (ViewerGameView), so both look and behave the same.

// MARK: - Header status

enum GameScreenStatus {
    /// "Live Game" for a game shared live, "Game" for a local-only one.
    static func title(isShared: Bool) -> String {
        isShared ? "Live Game" : "Game"
    }

    /// One-line status shown under the title.
    static func subtitle(isShared: Bool, isConnected: Bool, isActive: Bool, watching: Int) -> String {
        guard isActive else { return "Completed" }
        guard isShared else { return "In progress" }
        guard isConnected else { return "Offline, reconnecting" }
        return watching > 0 ? "● Live · \(watching) watching" : "● Live"
    }

    /// People watching the room right now, not counting yourself.
    static func watchingCount(_ viewers: [ViewerPresence], excluding uid: String?) -> Int {
        let now = Date()
        return viewers.filter { $0.uid != uid && $0.isActive(at: now) }.count
    }
}

// MARK: - Pot

struct PotHeaderView: View {
    let isActive: Bool
    /// Chips still on the table (buy-ins minus cash-outs)
    let currentPot: Double
    /// Everything bought in during the game
    let totalBuyIns: Double
    let currencySymbol: String

    private var shownAmount: Double {
        isActive ? currentPot : totalBuyIns
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(isActive ? "Current Pot" : "Final Pot")
                .foregroundStyle(AppTheme.textSecondary)
                .font(.subheadline)

            Text(Money.format(shownAmount, symbol: currencySymbol))
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.accent)
                .shadow(color: AppTheme.accent.opacity(0.3), radius: 20)

            if isActive && abs(currentPot - totalBuyIns) > 0.001 {
                Text("Total buy-ins: \(Money.format(totalBuyIns, symbol: currencySymbol))")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .padding(.vertical, 20)
    }
}

// MARK: - Actions

/// Buy In / Cash Out / End, for anyone who can run the game.
/// The three buttons share the width evenly and keep the same side margins
/// as the pot, chart and player sections.
struct GameActionBar: View {
    let onBuyIn: () -> Void
    let onCashOut: () -> Void
    let onEnd: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onBuyIn) {
                label(title: "Buy In", icon: "plus.circle.fill")
                    .foregroundStyle(Color.black)
                    .background(AppTheme.primaryGradient)
                    .clipShape(Capsule())
                    .shadow(color: AppTheme.accent.opacity(0.4), radius: 10)
            }

            Button(action: onCashOut) {
                label(title: "Cash Out", icon: "banknote")
                    .foregroundStyle(AppTheme.accent)
                    .background(AppTheme.cardBackground)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .stroke(AppTheme.accent.opacity(0.4), lineWidth: 1.5)
                    )
            }

            Button(action: onEnd) {
                label(title: "End", icon: "flag.checkered")
                    .foregroundStyle(.white.opacity(0.7))
                    .background(AppTheme.cardBackground)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(0.15), lineWidth: 1)
                    )
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
    }

    private func label(title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(title)
                .lineLimit(1)
        }
        .font(.subheadline)
        .fontWeight(.bold)
        .minimumScaleFactor(0.8)
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .contentShape(Capsule())
    }
}

/// "Game Completed" badge with a button that opens the settlement, and on
/// the Live tab a "Close Game" button that clears the tab once everyone has
/// seen the results (the game stays in History).
struct GameCompletedBar: View {
    let onSettlement: () -> Void
    var onClose: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            badgeAndSettlement

            if let onClose {
                Button(action: onClose) {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark.circle")
                        Text("Close Game")
                    }
                    .font(.subheadline.bold())
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 16)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var badgeAndSettlement: some View {
        HStack(spacing: 12) {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                Text("Game Completed")
            }
            .font(.headline)
            .foregroundStyle(AppTheme.accent)
            .padding()
            .background(AppTheme.accent.opacity(0.1))
            .clipShape(Capsule())

            Button(action: onSettlement) {
                HStack {
                    Image(systemName: "doc.text.magnifyingglass")
                    Text("Settlement")
                }
                .font(.headline)
                .foregroundStyle(.white)
                .padding()
                .background(AppTheme.cardBackground)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(AppTheme.accent.opacity(0.3), lineWidth: 1)
                )
            }
        }
    }
}

/// The confirm button at the bottom of the buy-in, cash-out and end-game sheets.
struct SheetPrimaryButton: View {
    let title: String
    var icon: String? = nil
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                }
                Text(title)
                    .fontWeight(.bold)
            }
            .foregroundStyle(isEnabled ? Color.black : Color.white.opacity(0.5))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                Capsule()
                    .fill(isEnabled ? AnyShapeStyle(AppTheme.primaryGradient) : AnyShapeStyle(Color.gray.opacity(0.4)))
            )
            .shadow(color: isEnabled ? AppTheme.accent.opacity(0.4) : .clear, radius: 10)
        }
        .disabled(!isEnabled)
        .padding(.horizontal)
        .padding(.vertical, 12)
        .background(AppTheme.background)
    }
}

// MARK: - Pot timeline

struct PotTimelinePoint: Identifiable {
    let id: String
    let time: Date
    /// Chips on the table after this event
    let total: Double
    let playerName: String
    let eventAmount: Double
    let isCashOut: Bool
}

extension PotTimelinePoint {
    static func points(for session: GameSession) -> [PotTimelinePoint] {
        var events: [(id: String, time: Date, amount: Double, playerName: String, isCashOut: Bool)] = []

        for ps in session.playerSessions {
            let name = ps.player?.name ?? "Unknown"
            for buyIn in ps.buyIns {
                events.append((id: buyIn.id.uuidString, time: buyIn.timestamp, amount: buyIn.amount, playerName: name, isCashOut: false))
            }
            if let cashOut = ps.cashOut, let cashOutTime = ps.cashOutTime {
                events.append((id: "cashout-\(ps.id.uuidString)", time: cashOutTime, amount: -cashOut, playerName: name, isCashOut: true))
            }
        }

        events.sort { ($0.time, $0.id) < ($1.time, $1.id) }

        var cumulative: Double = 0
        return events.map { event in
            cumulative += event.amount
            return PotTimelinePoint(
                id: event.id,
                time: event.time,
                total: cumulative,
                playerName: event.playerName,
                eventAmount: abs(event.amount),
                isCashOut: event.isCashOut
            )
        }
    }

    /// Same meaning as the local version above: buy-ins and mid-game
    /// cash-outs only. Final counts entered with End Game are left out, so a
    /// finished game's line stops at the final pot instead of dropping to 0.
    static func points(for room: GameRoom) -> [PotTimelinePoint] {
        var cumulative: Double = 0
        // The timeline is kept in time order (see RoomReducer.recompute)
        return room.buyInTimeline
            .filter { !RoomReducer.isFinalCount($0, in: room) }
            .map { event in
                let isCashOut = event.isCashOut == true
                cumulative += isCashOut ? -event.amount : event.amount
                return PotTimelinePoint(
                    id: event.id,
                    time: event.timestamp,
                    total: cumulative,
                    playerName: event.playerName,
                    eventAmount: event.amount,
                    isCashOut: isCashOut
                )
            }
    }
}

struct PotTimelineChart: View {
    let points: [PotTimelinePoint]
    let currencySymbol: String

    @State private var selectedDate: Date?
    @State private var selectedPointId: String?

    /// At least a minute wide, so buy-ins that share one time (the starting
    /// buy-ins) don't squeeze the chart into a vertical line.
    private var xDomain: ClosedRange<Date> {
        guard let first = points.first?.time, let last = points.last?.time else {
            let now = Date()
            return now...now.addingTimeInterval(60)
        }
        return first...max(last, first.addingTimeInterval(60))
    }

    private func nearestPoint(to date: Date) -> PotTimelinePoint? {
        points.min { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pot Timeline")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal)

            Chart {
                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    LineMark(
                        x: .value("Time", point.time),
                        y: .value("Pot", point.total)
                    )
                    .foregroundStyle(AppTheme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.stepEnd)

                    AreaMark(
                        x: .value("Time", point.time),
                        y: .value("Pot", point.total)
                    )
                    .foregroundStyle(
                        .linearGradient(
                            colors: [AppTheme.accent.opacity(0.3), AppTheme.accent.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.stepEnd)

                    PointMark(
                        x: .value("Time", point.time),
                        y: .value("Pot", point.total)
                    )
                    .foregroundStyle(AppTheme.accent)
                    .symbolSize(30)
                }

                if let selectedDate, let nearest = nearestPoint(to: selectedDate) {
                    RuleMark(x: .value("Selected", nearest.time))
                        .foregroundStyle(Color.gray.opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                        .annotation(
                            position: .top,
                            spacing: 0,
                            overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
                        ) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(nearest.playerName)
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white)

                                HStack(spacing: 4) {
                                    Text(nearest.isCashOut ? "Cashed out:" : "Bought in:")
                                        .foregroundStyle(AppTheme.textSecondary)
                                    Text(Money.signed(nearest.isCashOut ? -nearest.eventAmount : nearest.eventAmount, symbol: currencySymbol))
                                        .bold()
                                        .foregroundStyle(nearest.isCashOut ? .orange : AppTheme.accent)
                                }
                                .font(.caption)

                                Text(nearest.time.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.gray)
                            }
                            .padding(10)
                            .background(AppTheme.cardBackground)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.accent.opacity(0.5), lineWidth: 1))
                            .cornerRadius(8)
                            .shadow(color: .black.opacity(0.5), radius: 6)
                            .padding(.bottom, 8)
                        }
                }
            }
            .chartXSelection(value: $selectedDate)
            .chartXScale(domain: xDomain)
            .onChange(of: selectedDate) { _, newDate in
                if let newDate {
                    selectedPointId = nearestPoint(to: newDate)?.id
                } else {
                    selectedPointId = nil
                }
            }
            .sensoryFeedback(.selection, trigger: selectedPointId)
            .frame(height: 180)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4, 4]))
                        .foregroundStyle(Color.white.opacity(0.15))
                    AxisValueLabel() {
                        if let val = value.as(Double.self) {
                            Text(Money.format(val, symbol: currencySymbol))
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel(format: .dateTime.hour().minute())
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .padding()
            .background(AppTheme.cardBackground.opacity(0.5))
            .cornerRadius(16)
            .padding(.horizontal)
        }
    }
}

// MARK: - Players

struct GamePlayerRowData: Identifiable {
    let id: String
    let name: String
    let buyInCount: Int
    let totalBuyIn: Double
    let cashOut: Double?
    let profitLoss: Double

    var hasCashedOut: Bool { cashOut != nil }
}

extension GamePlayerRowData {
    static func rows(for session: GameSession) -> [GamePlayerRowData] {
        session.playerSessions.map { ps in
            GamePlayerRowData(
                id: ps.id.uuidString,
                name: ps.player?.name ?? "Unknown",
                buyInCount: ps.buyIns.count,
                totalBuyIn: ps.totalBuyIn,
                cashOut: ps.cashOut,
                profitLoss: ps.profitLoss
            )
        }
    }

    static func rows(for room: GameRoom) -> [GamePlayerRowData] {
        room.players.map { player in
            GamePlayerRowData(
                id: player.id,
                name: player.name,
                buyInCount: player.buyInCount,
                totalBuyIn: player.totalBuyIn,
                cashOut: player.cashOut,
                profitLoss: player.profitLoss
            )
        }
    }
}

struct GamePlayersList: View {
    let players: [GamePlayerRowData]
    let isActive: Bool
    let currencySymbol: String
    /// Set to make rows tappable (e.g. to open a player's details)
    var onSelect: ((String) -> Void)? = nil

    private var sortedPlayers: [GamePlayerRowData] {
        players.sorted { lhs, rhs in
            let lhsKey = isActive ? lhs.totalBuyIn : lhs.profitLoss
            let rhsKey = isActive ? rhs.totalBuyIn : rhs.profitLoss
            if lhsKey != rhsKey { return lhsKey > rhsKey }
            // Same on every phone when amounts tie
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            Text("Players (\(players.count))")
                .font(.title3)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .padding(.horizontal)

            ForEach(sortedPlayers) { player in
                if let onSelect {
                    Button {
                        onSelect(player.id)
                    } label: {
                        row(player, showsChevron: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    row(player, showsChevron: false)
                }
            }
        }
    }

    private func money(_ value: Double) -> String {
        Money.format(value, symbol: currencySymbol)
    }

    @ViewBuilder
    private func row(_ player: GamePlayerRowData, showsChevron: Bool) -> some View {
        HStack(spacing: 8) {
            if isActive && !player.hasCashedOut {
                // Still at the table: show what they have put in.
                PlayerRow(
                    name: player.name,
                    detail: pluralize(player.buyInCount, "buy-in"),
                    amount: money(player.totalBuyIn),
                    isPositive: true
                )
            } else {
                // Cashed out, or the game is over: show the result.
                PlayerRow(
                    name: player.name,
                    detail: "\(pluralize(player.buyInCount, "buy-in")) · \(money(player.totalBuyIn))",
                    amount: Money.signed(player.profitLoss, symbol: currencySymbol),
                    isPositive: player.profitLoss >= 0,
                    secondaryAmount: player.cashOut.map { "Cashed out \(money($0))" },
                    badge: isActive ? "OUT" : nil
                )
            }

            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 12)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal)
    }
}

// MARK: - Share summary

enum GameSummary {
    static func text(date: Date, isActive: Bool, totalBuyIns: Double, players: [GamePlayerRowData], currencySymbol: String) -> String {
        let dateStr = date.formatted(date: .abbreviated, time: .shortened)
        let statusStr = isActive ? "🟢 In Progress" : "✅ Completed"
        let potStr = Money.format(totalBuyIns, symbol: currencySymbol)

        var lines: [String] = [
            "🃏 All-In Poker Manager",
            "📅 \(dateStr)  \(statusStr)",
            "💰 Total Pot: \(potStr)",
            "👥 Players: \(players.count)",
            "─────────────────"
        ]

        for player in players.sorted(by: { $0.profitLoss > $1.profitLoss }) {
            let buyIn = Money.format(player.totalBuyIn, symbol: currencySymbol)
            if player.hasCashedOut {
                let netStr = Money.signed(player.profitLoss, symbol: currencySymbol)
                lines.append("• \(player.name): bought in \(buyIn) → \(netStr)")
            } else {
                lines.append("• \(player.name): bought in \(buyIn) (still playing)")
            }
        }

        lines.append("─────────────────")
        lines.append("Shared from All-In Poker Manager 🃏")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Activity feed

enum ActivityEventType {
    case joined
    case buyIn(amount: Double)
    case cashOut(amount: Double)
    case ended

    /// Order of events at the same moment: joining comes before that
    /// player's first buy-in, and the game ends last.
    var sortRank: Int {
        switch self {
        case .joined: return 0
        case .buyIn: return 1
        case .cashOut: return 2
        case .ended: return 3
        }
    }
}

struct ActivityEvent: Identifiable {
    let id = UUID()
    let time: Date
    let playerName: String
    let type: ActivityEventType
}

// The host's phone builds the feed from its local game and everyone else
// from the room. Both list the same kinds of events: each player joining
// (with their first buy-in), buy-ins, mid-game cash-outs and the end of the
// game. Final chip counts entered with End Game aren't listed as cash-outs.
extension ActivityEvent {
    private static func chronological(_ events: [ActivityEvent]) -> [ActivityEvent] {
        events.sorted { ($0.time, $0.type.sortRank) < ($1.time, $1.type.sortRank) }
    }

    static func events(for session: GameSession) -> [ActivityEvent] {
        var allEvents: [ActivityEvent] = []
        for ps in session.playerSessions {
            let name = ps.player?.name ?? "Unknown"
            allEvents.append(ActivityEvent(time: ps.joinedAt, playerName: name, type: .joined))
            for buyIn in ps.buyIns {
                allEvents.append(ActivityEvent(time: buyIn.timestamp, playerName: name, type: .buyIn(amount: buyIn.amount)))
            }
            if let cashOut = ps.cashOut, let cashOutTime = ps.cashOutTime {
                allEvents.append(ActivityEvent(time: cashOutTime, playerName: name, type: .cashOut(amount: cashOut)))
            }
        }
        if session.status == .completed, let endedAt = session.endedAt {
            allEvents.append(ActivityEvent(time: endedAt, playerName: "Game", type: .ended))
        }
        return chronological(allEvents)
    }

    static func events(for room: GameRoom) -> [ActivityEvent] {
        var allEvents: [ActivityEvent] = []
        var joined = Set<String>()
        for event in room.buyInTimeline where !RoomReducer.isFinalCount(event, in: room) {
            if event.isCashOut == true {
                allEvents.append(ActivityEvent(time: event.timestamp, playerName: event.playerName, type: .cashOut(amount: event.amount)))
                continue
            }
            // A player joins with their first buy-in, as on the host's phone
            let playerKey = event.playerId ?? event.playerName.lowercased()
            if joined.insert(playerKey).inserted {
                allEvents.append(ActivityEvent(time: event.timestamp, playerName: event.playerName, type: .joined))
            }
            allEvents.append(ActivityEvent(time: event.timestamp, playerName: event.playerName, type: .buyIn(amount: event.amount)))
        }
        if !room.isActive, let endedAt = room.endedAt {
            allEvents.append(ActivityEvent(time: endedAt, playerName: "Game", type: .ended))
        }
        return chronological(allEvents)
    }

    func attributedDescription(currencySymbol: String) -> AttributedString {
        var name = AttributedString("\(playerName) ")
        name.font = .subheadline.bold()

        let action: String
        switch type {
        case .joined:
            action = "joined the game"
        case .buyIn(let amount):
            action = "bought in for \(Money.format(amount, symbol: currencySymbol))"
        case .cashOut(let amount):
            action = "cashed out \(Money.format(amount, symbol: currencySymbol))"
        case .ended:
            return AttributedString("Game ended")
        }

        return name + AttributedString(action)
    }
}

struct PulseDot: View {
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(AppTheme.accent)
                .frame(width: 10, height: 10)

            Circle()
                .stroke(AppTheme.accent, lineWidth: 2)
                .frame(width: 10, height: 10)
                .scaleEffect(isPulsing ? 2.5 : 1)
                .opacity(isPulsing ? 0 : 0.8)
                .onAppear {
                    withAnimation(
                        .easeInOut(duration: 1.5)
                        .repeatForever(autoreverses: false)
                    ) {
                        isPulsing = true
                    }
                }
        }
        .frame(width: 10, height: 10)
    }
}

struct RecentActivitiesFeed: View {
    let events: [ActivityEvent]
    let currencySymbol: String
    @State private var showPastEvents = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Recent Activities")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Spacer()
                if events.count > 3 {
                    Button("See All") {
                        showPastEvents = true
                    }
                    .font(.subheadline.bold())
                    .foregroundStyle(AppTheme.accent)
                }
            }
            .padding()

            let recentEvents = Array(events.suffix(3))

            if recentEvents.isEmpty {
                Text("No activities yet.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(recentEvents.enumerated()), id: \.offset) { index, event in
                        HStack(alignment: .top, spacing: 16) {
                            Text(event.time.formatted(date: .omitted, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textSecondary)
                                .frame(width: 55, alignment: .trailing)
                                .padding(.top, 2)

                            VStack(spacing: 0) {
                                if index == recentEvents.count - 1 {
                                    PulseDot()
                                } else {
                                    Circle()
                                        .fill(AppTheme.accent)
                                        .frame(width: 10, height: 10)
                                        .shadow(color: AppTheme.accent.opacity(0.8), radius: 4)
                                }

                                if index < recentEvents.count - 1 {
                                    Rectangle()
                                        .fill(AppTheme.accent.opacity(0.6))
                                        .frame(width: 2)
                                        .padding(.vertical, 2)
                                }
                            }

                            Text(event.attributedDescription(currencySymbol: currencySymbol))
                                .font(.subheadline)
                                .foregroundStyle(.white)
                                .padding(.bottom, index == recentEvents.count - 1 ? 0 : 24)

                            Spacer()
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 20)
            }
        }
        .background(AppTheme.cardBackground)
        .cornerRadius(16)
        .padding(.horizontal)
        .sheet(isPresented: $showPastEvents) {
            PastActivitiesSheet(events: events, currencySymbol: currencySymbol)
        }
    }
}
