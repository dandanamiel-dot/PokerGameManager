import SwiftUI

// Co-admins run a live game straight from the shared room. These wrappers
// feed the room into the same buy-in, cash-out and end-game sheets the host
// uses (AddBuyInSheet, CashOutSheet, EndGameSheet) and send the result as a
// RoomAction. The host's own phone uses GameViewModel instead.

// MARK: - Buy-in

struct RoomBuyInSheet: View {
    let room: GameRoom
    let currencySymbol: String

    private let firebaseService = FirebaseService.shared
    private static let newPrefix = "new:"

    /// Players already in the game and group members who aren't yet, in
    /// alphabetical order like the host's buy-in sheet.
    private var choices: [BuyInChoice] {
        var list = room.players.map {
            BuyInChoice(id: $0.id, name: $0.name, avatar: $0.avatar, currentBuyIn: $0.totalBuyIn)
        }
        var names = Set(room.players.map { $0.name.lowercased() })
        let members = roomGroup.map { Array($0.memberNames.values) } ?? []
        for name in members where !name.isEmpty && !names.contains(name.lowercased()) {
            names.insert(name.lowercased())
            list.append(BuyInChoice(id: Self.newPrefix + name, name: name, avatar: "person.crop.circle.fill", currentBuyIn: 0))
        }
        return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The room's group, when it's the one open on this phone.
    private var roomGroup: PokerGroup? {
        guard let group = firebaseService.activeGroup, let groupId = room.groupId, group.groupId == groupId else { return nil }
        return group
    }

    var body: some View {
        AddBuyInSheet(
            choices: choices,
            defaultAmount: roomGroup?.defaultBuyIn,
            currencySymbol: currencySymbol
        ) { target, amount in
            record(target, amount: amount)
        }
    }

    private func record(_ target: BuyInTarget, amount: Double) {
        let playerId: String
        let name: String
        let avatar: String
        switch target {
        case .existing(let choice) where !choice.id.hasPrefix(Self.newPrefix):
            playerId = choice.id
            name = choice.name
            avatar = choice.avatar
        case .existing(let choice):
            name = choice.name
            avatar = choice.avatar
            playerId = existingId(named: name) ?? UUID().uuidString
        case .newPlayer(let newName):
            name = newName
            avatar = "person.crop.circle.fill"
            playerId = existingId(named: name) ?? UUID().uuidString
        }
        // Queued and retried if offline, so the sheet closes right away
        firebaseService.perform(.buyIn(eventId: UUID().uuidString, playerId: playerId, playerName: name,
                                       avatar: avatar, amount: amount))
    }

    /// Reuse the id if someone with that name is already in the game.
    private func existingId(named name: String) -> String? {
        room.players.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.id
    }
}

// MARK: - Cash out

struct RoomCashOutSheet: View {
    let room: GameRoom
    let currencySymbol: String

    private let firebaseService = FirebaseService.shared

    private var stillPlaying: [CashOutChoice] {
        room.players.filter { !$0.hasCashedOut }.map {
            CashOutChoice(id: $0.id, name: $0.name, avatar: $0.avatar, totalBuyIn: $0.totalBuyIn)
        }
    }

    var body: some View {
        CashOutSheet(players: stillPlaying, currencySymbol: currencySymbol) { player, amount in
            firebaseService.perform(.cashOut(playerId: player.id, amount: amount))
        }
    }
}

// MARK: - End game

struct RoomEndGameSheet: View {
    let room: GameRoom
    let currencySymbol: String
    /// Called after the end-game action is sent
    var onEnded: () -> Void = {}

    private let firebaseService = FirebaseService.shared

    private var players: [EndGamePlayer] {
        room.players.map {
            EndGamePlayer(id: $0.id, name: $0.name, totalBuyIn: $0.totalBuyIn, cashedOut: $0.cashOut, draft: nil)
        }
    }

    var body: some View {
        EndGameSheet(players: players, currencySymbol: currencySymbol) { counts in
            firebaseService.perform(.endGame(finalCashOuts: counts))
            onEnded()
        }
    }
}

// MARK: - Players & admins

struct RoomMembersSheet: View {
    private let firebaseService = FirebaseService.shared
    @State private var room: GameRoom?
    @State private var viewers: [ViewerPresence] = []
    @State private var busyUid: String?

    private var myUid: String? { firebaseService.currentUserId }

    private func emptyWatchersText(for room: GameRoom) -> String {
        if room.groupId != nil {
            return "No one else is watching yet. Group members can open the Live tab to watch."
        }
        return "No one else is watching yet. Send an invite from the game menu, or group members can open the Live tab."
    }

    var body: some View {
        List {
            if let room {
                Section {
                    ForEach(room.allAdminIds, id: \.self) { uid in
                        memberRow(uid: uid, name: name(for: uid, in: room), room: room)
                            .listRowBackground(AppTheme.cardBackground)
                    }
                } header: {
                    Text("Admins")
                } footer: {
                    Text("Admins can add buy-ins, cash players out and end the game, so the game keeps going if the host leaves.")
                }

                Section {
                    let watchers = viewers.filter { !room.isAdmin($0.uid) && $0.isActive(at: Date()) }
                    if watchers.isEmpty {
                        Text(emptyWatchersText(for: room))
                            .font(.footnote)
                            .foregroundStyle(AppTheme.textSecondary)
                            .listRowBackground(AppTheme.cardBackground)
                    }
                    ForEach(watchers) { viewer in
                        memberRow(uid: viewer.uid, name: viewer.name, room: room)
                            .listRowBackground(AppTheme.cardBackground)
                    }
                } header: {
                    Text("Watching now")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .environment(\.colorScheme, .dark)
        .appSheet(title: "Players & Admins", cancelTitle: "Done")
        .onAppear {
            room = firebaseService.activeRoom
            viewers = firebaseService.viewers
        }
        .onReceive(firebaseService.$activeRoom) { room = $0 }
        .onReceive(firebaseService.$viewers) { viewers = $0 }
    }

    private func name(for uid: String, in room: GameRoom) -> String {
        room.adminNames?[uid]
            ?? viewers.first(where: { $0.uid == uid })?.name
            ?? firebaseService.activeGroup?.memberNames[uid]
            ?? "Player"
    }

    @ViewBuilder
    private func memberRow(uid: String, name: String, room: GameRoom) -> some View {
        HStack(spacing: 12) {
            // Fixed width so every name starts at the same place, whichever icon
            Image(systemName: uid == room.hostId ? "crown.fill" : (room.isAdmin(uid) ? "star.fill" : "person.fill"))
                .foregroundStyle(room.isAdmin(uid) ? AppTheme.accent : .gray)
                .frame(width: 24, alignment: .center)
            Text(uid == myUid ? "\(name) (you)" : name)
                .lineLimit(1)
            Spacer(minLength: 8)

            if busyUid == uid {
                ProgressView()
            } else if uid == room.hostId {
                Text("Host")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            } else if room.isAdmin(uid) {
                if room.hostId == myUid {
                    Button("Remove admin", role: .destructive) {
                        busyUid = uid
                        firebaseService.removeAdmin(uid: uid) { _ in busyUid = nil }
                    }
                    .font(.caption)
                } else {
                    Text("Admin")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            } else if room.isAdmin(myUid) {
                Button("Make admin") {
                    busyUid = uid
                    firebaseService.makeAdmin(ViewerPresence(uid: uid, name: name, lastSeen: nil)) { _ in busyUid = nil }
                }
                .font(.caption.bold())
                .tint(AppTheme.accent)
            }
        }
    }
}
