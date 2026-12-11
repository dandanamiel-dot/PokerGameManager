//
//  Poker_managerApp.swift
//  Poker_manager
//
//  Created by Dan Amiel on 10/02/2026.
//

import SwiftUI
import SwiftData
import FirebaseCore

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
        }
        .modelContainer(for: [
            Player.self,
            GameSession.self,
            PlayerSession.self,
            BuyIn.self
        ])
    }
}
