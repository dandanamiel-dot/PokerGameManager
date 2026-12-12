
import SwiftUI
import SwiftData
import UIKit

struct LandingView: View {
    let firebaseService = FirebaseService.shared
    @Environment(\.modelContext) private var modelContext
    /// Shown when the open group was deleted or you were removed from it
    @State private var lostGroup: LostGroupNotice?
    @State private var userGroups: [PokerGroup] = []
    
    @State private var showCreateGroup = false
    @State private var showJoin = false
    @State private var navigateToQuickStart = false
    @State private var selectedGroup: PokerGroup?
    @State private var appearAnimation = false
    /// Join sheet opened by an invite link (shown over any screen)
    @State private var linkJoin: LinkJoin?
    /// Account the screens were opened with, to notice a restored account
    @State private var knownUserId: String?
    
    var body: some View {
        screen
            .sheet(item: $linkJoin) { link in
                linkJoinSheet(code: link.code)
            }
            .onReceive(PendingJoin.shared.$code) { code in
                openLinkJoin(code)
            }
            .onReceive(firebaseService.$currentUserId) { uid in
                accountChanged(to: uid)
            }
            .onReceive(firebaseService.$lostGroupNotice) { notice in
                guard let notice else { return }
                firebaseService.lostGroupNotice = nil
                if notice.wasDeleted {
                    LocalGroupData.moveToQuickStart(groupId: notice.groupId, in: modelContext)
                }
                if selectedGroup?.groupId == notice.groupId {
                    withAnimation(.spring(response: 0.4)) {
                        selectedGroup = nil
                    }
                }
                lostGroup = notice
            }
            .alert(
                lostGroup?.wasDeleted == true ? "Group Deleted" : "Removed from Group",
                isPresented: .init(get: { lostGroup != nil }, set: { if !$0 { lostGroup = nil } })
            ) {
                Button("OK", role: .cancel) { lostGroup = nil }
            } message: {
                Text(lostGroup?.message ?? "")
            }
    }
    
    @ViewBuilder
    private var screen: some View {
        if navigateToQuickStart {
            MainTabView(group: nil) {
                withAnimation(.spring(response: 0.4)) {
                    navigateToQuickStart = false
                }
            }
        } else if let group = selectedGroup {
            MainTabView(group: group) {
                withAnimation(.spring(response: 0.4)) {
                    selectedGroup = nil
                    firebaseService.activeGroup = nil
                }
            }
            // A different group (e.g. joined from a link) gets fresh screens
            .id(group.groupId)
        } else {
            landingContent
        }
    }
    
    // MARK: - Landing Content
    
    private var landingContent: some View {
        ZStack {
            AppTheme.backgroundGradient
                .ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 28) {
                    // Header
                    VStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 20)
                                .fill(AppTheme.cardBackground)
                                .frame(width: 80, height: 80)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 20)
                                        .stroke(AppTheme.accent.opacity(0.25), lineWidth: 1.5)
                                )
                            Text("♠")
                                .font(.system(size: 44, weight: .bold))
                                .foregroundStyle(AppTheme.accent)
                        }
                        
                        Text("All-In Poker Manager")
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                        
                        Text("Choose how you want to play")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .padding(.top, 60)
                    .opacity(appearAnimation ? 1 : 0)
                    .offset(y: appearAnimation ? 0 : 20)
                    
                    // MARK: - Existing Groups
                    
                    if !userGroups.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("My Groups")
                                .font(.title3.bold())
                                .foregroundStyle(.white)
                                .padding(.top, 10)
                            
                            ForEach(userGroups) { group in
                                GlowCard {
                                    HStack(spacing: 16) {
                                        ZStack {
                                            Circle()
                                                .fill(AppTheme.accent.opacity(0.15))
                                                .frame(width: 44, height: 44)
                                            Image(systemName: "person.3.fill")
                                                .foregroundStyle(AppTheme.accent)
                                                .font(.system(size: 16))
                                        }
                                        
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(group.name)
                                                .foregroundStyle(.white)
                                                .font(.headline)
                                                .fontWeight(.semibold)
                                            
                                            HStack(spacing: 8) {
                                                HStack(spacing: 4) {
                                                    Image(systemName: "person.2.fill")
                                                        .font(.caption2)
                                                    Text("\(group.memberCount)")
                                                        .font(.caption)
                                                }
                                                .foregroundStyle(AppTheme.textSecondary)
                                                
                                                Text(group.currencySymbol)
                                                    .font(.caption.bold())
                                                    .foregroundStyle(AppTheme.accent.opacity(0.8))
                                            }
                                        }
                                        
                                        Spacer()
                                        
                                        Image(systemName: "chevron.right")
                                            .foregroundStyle(AppTheme.textSecondary.opacity(0.5))
                                            .font(.caption.weight(.bold))
                                    }
                                    .padding(.vertical, 16)
                                    .padding(.horizontal, 16)
                                }
                                .onTapGesture {
                                    firebaseService.activeGroup = group
                                    withAnimation(.spring(response: 0.4)) {
                                        selectedGroup = group
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .opacity(appearAnimation ? 1 : 0)
                        .offset(y: appearAnimation ? 0 : 20)
                    }
                    
                    // MARK: - Main Options
                    
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Actions")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .padding(.top, userGroups.isEmpty ? 10 : 20)
                            .opacity(appearAnimation ? 1 : 0)
                        
                        // Create Group
                        optionCard(
                            icon: "person.3.fill",
                            title: "Create Group",
                            subtitle: "Start a new poker group with friends.\nSet currency, invite players & track stats.",
                            accentColor: AppTheme.accent,
                            delay: 0.1
                        ) {
                            showCreateGroup = true
                        }
                        
                        // Join a group or a live game
                        optionCard(
                            icon: "person.badge.plus",
                            title: "Join",
                            subtitle: "Enter a group code or a game code.",
                            accentColor: Color(hex: "60A5FA"),
                            delay: 0.2
                        ) {
                            showJoin = true
                        }
                        
                        // Quick Start
                        optionCard(
                            icon: "bolt.fill",
                            title: "Quick Start",
                            subtitle: "Jump right in! Play locally without\na group. Full features, no setup.",
                            accentColor: Color(hex: "FBBF24"),
                            delay: 0.3
                        ) {
                            withAnimation(.spring(response: 0.4)) {
                                navigateToQuickStart = true
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    
                    // MARK: - Account
                    
                    AccountBackupCard(cornerRadius: 18)
                        .padding(.horizontal, 20)
                        .opacity(appearAnimation ? 1 : 0)
                        .offset(y: appearAnimation ? 0 : 30)
                        .animation(.easeOut(duration: 0.5).delay(0.4), value: appearAnimation)
                    
                }
                .padding(.bottom, 40)
            }
        }
        .onAppear {
            firebaseService.loadUserGroups()
            withAnimation(.easeOut(duration: 0.6)) {
                appearAnimation = true
            }
        }
        .onReceive(firebaseService.$userGroups) { groups in
            userGroups = groups
        }
        .sheet(isPresented: $showCreateGroup) {
            CreateGroupView { group in
                firebaseService.activeGroup = group
                showCreateGroup = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation(.spring(response: 0.4)) {
                        selectedGroup = group
                    }
                }
            }
        }
        .sheet(isPresented: $showJoin) {
            JoinView(
                onGroupJoined: { group in
                    firebaseService.activeGroup = group
                    showJoin = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        withAnimation(.spring(response: 0.4)) {
                            selectedGroup = group
                        }
                    }
                },
                onGameJoined: {
                    // No group: open Quick Start, whose Game tab shows the watched game
                    showJoin = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        withAnimation(.spring(response: 0.4)) {
                            navigateToQuickStart = true
                        }
                    }
                }
            )
        }
    }
    
    // MARK: - Invite Links
    
    /// Join sheet for a code from an invite link, prefilled.
    private func linkJoinSheet(code: String) -> some View {
        JoinView(
            initialCode: code,
            onGroupJoined: { group in
                firebaseService.activeGroup = group
                linkJoin = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation(.spring(response: 0.4)) {
                        navigateToQuickStart = false
                        selectedGroup = group
                    }
                }
            },
            onGameJoined: {
                linkJoin = nil
                // Inside a group or Quick Start, the Live tab already shows the
                // watched game. From the start screen, open Quick Start (as Join does).
                guard selectedGroup == nil, !navigateToQuickStart else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation(.spring(response: 0.4)) {
                        navigateToQuickStart = true
                    }
                }
            }
        )
    }
    
    /// Opens the Join sheet for an invite link, closing whatever sheet is
    /// open first (only one sheet can be shown at a time).
    private func openLinkJoin(_ code: String?) {
        guard let code else { return }
        // Consumed; cleared after this update so the publisher isn't re-entered
        DispatchQueue.main.async {
            if PendingJoin.shared.code == code {
                PendingJoin.shared.code = nil
            }
        }
        
        let ownSheetOpen = showJoin || showCreateGroup || linkJoin != nil
        showJoin = false
        showCreateGroup = false
        linkJoin = nil
        
        DispatchQueue.main.asyncAfter(deadline: .now() + (ownSheetOpen ? 0.6 : 0.05)) {
            // A sheet or alert opened from inside a group's screens
            let closedOther = Self.dismissPresentedScreens()
            DispatchQueue.main.asyncAfter(deadline: .now() + (closedOther ? 0.6 : 0)) {
                linkJoin = LinkJoin(code: code)
            }
        }
    }
    
    /// Dismisses anything presented over the app's root screen.
    /// Returns whether something was presented.
    private static func dismissPresentedScreens() -> Bool {
        let root = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })?
            .rootViewController
        guard let root, root.presentedViewController != nil else { return false }
        root.dismiss(animated: true)
        return true
    }
    
    // MARK: - Account
    
    /// After restoring a backed-up account, the open group belongs to the
    /// previous account: go back to the start screen and its group list.
    private func accountChanged(to uid: String?) {
        guard let uid else { return }
        defer { knownUserId = uid }
        guard let previous = knownUserId, previous != uid else { return }
        withAnimation(.spring(response: 0.4)) {
            selectedGroup = nil
        }
    }
    
    // MARK: - Option Card
    
    private func optionCard(
        icon: String,
        title: String,
        subtitle: String,
        accentColor: Color,
        delay: Double,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(accentColor.opacity(0.15))
                        .frame(width: 56, height: 56)
                    Image(systemName: icon)
                        .font(.system(size: 22))
                        .foregroundStyle(accentColor)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.white)
                    
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .foregroundStyle(accentColor.opacity(0.6))
            }
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .fill(AppTheme.cardBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(accentColor.opacity(0.15), lineWidth: 1)
                    )
            )
            .shadow(color: accentColor.opacity(0.08), radius: 12, y: 6)
        }
        .opacity(appearAnimation ? 1 : 0)
        .offset(y: appearAnimation ? 0 : 30)
        .animation(.easeOut(duration: 0.5).delay(delay), value: appearAnimation)
    }
}

/// A Join sheet opened from an invite link.
private struct LinkJoin: Identifiable {
    let id = UUID()
    let code: String
}

#Preview {
    LandingView()
}
