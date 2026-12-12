import SwiftUI

/// The group's "Invite" button, shown under a group's header.
/// Kept as a thin wrapper so existing `GroupCodeHeader(groupId:)` call sites
/// keep working; the code, QR code, Copy and Share live in `InviteSheet`.
struct GroupCodeHeader: View {
    let groupId: String
    var name: String = ""

    var body: some View {
        InviteButton(code: groupId, kind: .group(name: groupName))
            .padding(.bottom, 12)
    }

    /// Falls back to the active group's name when the caller didn't pass one.
    private var groupName: String {
        if !name.isEmpty { return name }
        if let group = FirebaseService.shared.activeGroup, group.groupId == groupId {
            return group.name
        }
        return ""
    }
}

#Preview {
    ZStack {
        AppTheme.background.ignoresSafeArea()
        GroupCodeHeader(groupId: "A3F29X", name: "Friday Night Poker")
    }
}
