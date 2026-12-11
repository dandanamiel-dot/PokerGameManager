//
//  Poker_managerApp.swift
//  Poker_manager
//
//  Created by Dan Amiel on 10/02/2026.
//

import SwiftUI
import SwiftData
import FirebaseCore
import Combine

@main
struct Poker_managerApp: App {
    init() {
        FirebaseApp.configure()
    }
    
    var body: some Scene {
        WindowGroup {
            // WelcomeView shows the splash, then onboarding on first launch,
            // then the landing screen.
            WelcomeView()
                // Invite links: allinpoker://join/CODE (and the web link
                // https://dandanamiel-dot.github.io/join/?c=CODE if it ever
                // opens the app directly). The start screen shows Join.
                .onOpenURL { url in
                    PendingJoin.shared.open(url)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL {
                        PendingJoin.shared.open(url)
                    }
                }
        }
        .modelContainer(for: [
            Player.self,
            GameSession.self,
            PlayerSession.self,
            BuyIn.self
        ])
    }
}

/// A code from an invite link the app was opened with. LandingView shows the
/// Join sheet prefilled with it as soon as it is on screen (after the splash
/// and onboarding), over whatever screen is open.
final class PendingJoin: ObservableObject {
    static let shared = PendingJoin()

    @Published var code: String?

    private init() {}

    /// Remembers the code if the URL is an invite link; ignores anything else.
    func open(_ url: URL) {
        guard let joinCode = InviteLink.code(from: url) else { return }
        code = joinCode.code
    }
}
