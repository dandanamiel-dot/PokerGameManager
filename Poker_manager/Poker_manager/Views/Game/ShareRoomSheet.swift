import SwiftUI

/// Shown from the host's game screen ("Show Room Code").
struct ShareRoomSheet: View {
    let roomCode: String

    var body: some View {
        InviteSheet(code: roomCode, kind: .game)
    }
}
