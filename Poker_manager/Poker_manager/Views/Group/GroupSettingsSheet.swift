
import SwiftUI
import SwiftData

struct GroupSettingsSheet: View {
    let group: PokerGroup
    /// Called after the group was deleted or left, once the sheet is dismissed,
    /// so the presenter can leave the group's screens.
    var onGroupGone: (() -> Void)? = nil
    
    @Environment(\.modelContext) private var modelContext
    @ObservedObject private var firebaseService = FirebaseService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showLeaveConfirmation = false
    @State private var showDeleteConfirmation = false
    @State private var memberToRemove: (uid: String, name: String)?
    @State private var showRemoveConfirmation = false
    @State private var errorMessage: String?
    
    private var isHost: Bool {
        firebaseService.currentUserId == currentGroup.createdBy
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Invite: code, QR code, Copy and Share
                InviteCard(code: currentGroup.groupId, kind: .group(name: currentGroup.name))
                    .padding(.horizontal)
                
                // Members List
                VStack(alignment: .leading, spacing: 12) {
                    Text("Members (\(currentGroup.memberCount))")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal)
                    
                    ForEach(Array(currentGroup.memberNames), id: \.key) { uid, name in
                        HStack {
                            Image(systemName: "person.crop.circle.fill")
                                .foregroundStyle(AppTheme.accent.opacity(0.7))
                                .font(.title3)
                            
                            Text(name)
                                .foregroundStyle(.white)
                                .fontWeight(.medium)
                            
                            Spacer()
                            
                            if uid == currentGroup.createdBy {
                                Text("Host")
                                    .font(.caption.bold())
                                    .foregroundStyle(AppTheme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(AppTheme.accent.opacity(0.15))
                                    .clipShape(Capsule())
                            } else if isHost {
                                // Host can remove other members
                                Button {
                                    memberToRemove = (uid: uid, name: name)
                                    showRemoveConfirmation = true
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.red.opacity(0.7))
                                        .font(.title3)
                                }
                                .accessibilityLabel("Remove \(name)")
                            }
                        }
                        .padding()
                        .background(AppTheme.cardBackground)
                        .cornerRadius(12)
                        .padding(.horizontal)
                    }
                }
                
                // Error message
                if let error = errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                }
                
                // Action Buttons
                VStack(spacing: 12) {
                    // Delete Group — host only
                    if isHost {
                        Button {
                            showDeleteConfirmation = true
                        } label: {
                            HStack {
                                Image(systemName: "trash.fill")
                                Text("Delete Group")
                            }
                            .font(.headline)
                            .foregroundStyle(.red)
                            .padding(.vertical, 14)
                            .frame(maxWidth: .infinity)
                            .background(Color.red.opacity(0.1))
                            .cornerRadius(14)
                        }
                    }
                    
                    // Leave Group
                    Button {
                        showLeaveConfirmation = true
                    } label: {
                        HStack {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                            Text("Leave Group")
                        }
                        .font(.headline)
                        .foregroundStyle(.red.opacity(0.7))
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity)
                        .background(Color.red.opacity(0.05))
                        .cornerRadius(14)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Color.red.opacity(0.2), lineWidth: 1)
                        )
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                
                // Account backup (Sign in with Apple)
                AccountBackupCard(cornerRadius: 14) {
                    // Restored a different account: this group was the old account's
                    dismiss()
                    notifyGroupGone()
                }
                .padding(.horizontal, 24)
            }
            .padding(.vertical, 20)
        }
        .alert("Leave Group?", isPresented: $showLeaveConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Leave", role: .destructive) {
                firebaseService.leaveGroup(groupId: group.groupId)
                dismiss()
                notifyGroupGone()
            }
        } message: {
            Text("You'll need the group code to rejoin.")
        }
        .alert("Delete Group?", isPresented: $showDeleteConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                firebaseService.deleteGroup(groupId: group.groupId) { result in
                    switch result {
                    case .success:
                        LocalGroupData.moveToQuickStart(groupId: group.groupId, in: modelContext)
                        dismiss()
                        notifyGroupGone()
                    case .failure(let error):
                        errorMessage = error.localizedDescription
                    }
                }
            }
        } message: {
            Text("This will permanently delete the group for all members. This cannot be undone.")
        }
        .alert("Remove Member?", isPresented: $showRemoveConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Remove", role: .destructive) {
                if let member = memberToRemove {
                    firebaseService.removeMember(groupId: group.groupId, memberUid: member.uid) { result in
                        switch result {
                        case .success:
                            // Also remove the local player if it exists
                            removeLocalPlayer(name: member.name)
                        case .failure(let error):
                            errorMessage = error.localizedDescription
                        }
                    }
                }
            }
        } message: {
            if let member = memberToRemove {
                Text("Remove \(member.name) from the group? They'll need the code to rejoin.")
            }
        }
        .appSheet(title: "Group Settings", cancelTitle: "Done")
    }
    
    private var currentGroup: PokerGroup {
        firebaseService.activeGroup ?? group
    }
    
    private func notifyGroupGone() {
        guard let onGroupGone else { return }
        // Let the sheet finish closing before the presenter leaves the group.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            onGroupGone()
        }
    }
    
    private func removeLocalPlayer(name: String) {
        let gId = group.groupId
        do {
            let descriptor = FetchDescriptor<Player>(
                predicate: #Predicate { $0.groupId == gId && $0.name == name }
            )
            let players = try modelContext.fetch(descriptor)
            for player in players {
                player.remove(from: modelContext)
            }
            try modelContext.save()
        } catch {
            print("Failed to remove local player: \(error)")
        }
    }
}
