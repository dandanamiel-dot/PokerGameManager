
import SwiftUI
import SwiftData

struct MainTabView: View {
    let group: PokerGroup?
    var onExit: (() -> Void)?
    
    @Environment(\.modelContext) private var modelContext
    private let firebaseService = FirebaseService.shared
    @State private var selectedTab = 0
    @State private var lastSyncedGroupId: String?
    /// Members last synced into local players, to notice joins and rejoins
    @State private var lastSyncedMembers: [String] = []
    
    /// Currency symbol: from group if available, otherwise default ₪
    var currencySymbol: String {
        group?.currencySymbol ?? "₪"
    }
    
    /// Group ID for data scoping: group code or "local" for quick start
    var groupId: String {
        group?.groupId ?? "local"
    }
    
    var body: some View {
        ZStack(alignment: .bottom) {
            AppTheme.background
                .ignoresSafeArea()
            
            // Main Content
            TabView(selection: $selectedTab) {
                HomeView(group: group, currencySymbol: currencySymbol, groupId: groupId, onExit: onExit, onSeeAllGames: { selectedTab = 2 }, onOpenTable: { withAnimation { selectedTab = 1 } })
                    .tag(0)
                
                LiveGameTabView(groupId: groupId, currencySymbol: currencySymbol)
                    .tag(1)
                
                HistoryView(currencySymbol: currencySymbol, groupId: groupId)
                    .tag(2)
                
                PlayersView(groupId: groupId, currencySymbol: currencySymbol)
                    .tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea(edges: .bottom)
            
            // Custom Tab Bar
            FloatingTabBar(selectedTab: $selectedTab)
                .padding(.bottom, 20)
        }
        .onAppear {
            // Keep the open group (members, settings) live, and notice if it
            // is deleted or you are removed on another phone
            if let gId = group?.groupId, gId != "local" {
                firebaseService.listenToGroup(groupId: gId)
            }
            syncGroupMembersToPlayers()
            startHistorySync()
        }
        .onDisappear {
            GroupHistorySync.shared.stop(groupId: groupId)
        }
        .onChange(of: groupId) { oldGroupId, _ in
            GroupHistorySync.shared.stop(groupId: oldGroupId)
            startHistorySync()
        }
        .onReceive(firebaseService.$activeGroup) { newGroup in
            // Sync players when the group or its member list changes, not on
            // every group update, to avoid spurious SwiftData mutations
            let newGroupId = newGroup?.groupId
            let members = (newGroup?.memberNames.values.map { $0.lowercased() } ?? []).sorted()
            let groupChanged = newGroupId != lastSyncedGroupId
            guard groupChanged || members != lastSyncedMembers else { return }
            lastSyncedGroupId = newGroupId
            lastSyncedMembers = members
            syncGroupMembersToPlayers(using: newGroup)
            if groupChanged {
                startHistorySync()
            }
        }
    }
    
    /// Share finished games with the rest of the group (real groups only).
    private func startHistorySync() {
        guard GroupHistorySync.isShared(groupId) else { return }
        GroupHistorySync.shared.start(groupId: groupId, modelContext: modelContext)
    }
    
    /// Creates local SwiftData Player records for each group member
    /// that doesn't already have a corresponding Player entry.
    /// `using` is the new value from the activeGroup publisher, which fires
    /// before `firebaseService.activeGroup` itself is updated.
    private func syncGroupMembersToPlayers(using latest: PokerGroup? = nil) {
        // Use the live activeGroup (which updates via Firebase listener) or fall back to initial group
        guard let activeGroup = latest ?? firebaseService.activeGroup ?? group else { return }
        let gId = activeGroup.groupId
        guard gId != "local" else { return }
        
        do {
            let descriptor = FetchDescriptor<Player>(
                predicate: #Predicate { $0.groupId == gId }
            )
            let existingPlayers = try modelContext.fetch(descriptor)
            let existingNames = Set(existingPlayers.map { $0.name.lowercased() })
            
            var addedAny = false
            for (_, memberName) in activeGroup.memberNames {
                // A member who left and came back gets their old player back
                if let archived = existingPlayers.first(where: { $0.isArchived && $0.name.lowercased() == memberName.lowercased() }) {
                    archived.isArchived = false
                    addedAny = true
                } else if !existingNames.contains(memberName.lowercased()) {
                    let player = Player(name: memberName, groupId: gId)
                    modelContext.insert(player)
                    addedAny = true
                }
            }
            
            if addedAny {
                try modelContext.save()
            }
        } catch {
            print("Failed to sync group members to players: \(error)")
        }
    }
}

#Preview {
    MainTabView(group: nil)
}
