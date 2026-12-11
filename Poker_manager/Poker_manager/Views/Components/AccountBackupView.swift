import SwiftUI
import AuthenticationServices
import FirebaseAuth

/// "Back up your account" card with a Sign in with Apple button, or a small
/// "Backed up with Apple" line once the account is backed up.
/// Used on the start screen and in Group Settings.
struct AccountBackupCard: View {
    /// Matches the cards around it.
    var cornerRadius: CGFloat = 16
    /// Called after switching to a restored account (its groups differ).
    var onRestored: (() -> Void)? = nil

    @ObservedObject private var firebaseService = FirebaseService.shared
    @State private var currentNonce: String?
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var restoreCredential: AuthCredential?
    @State private var showRestoreAlert = false

    init(cornerRadius: CGFloat = 16, onRestored: (() -> Void)? = nil) {
        self.cornerRadius = cornerRadius
        self.onRestored = onRestored
    }

    var body: some View {
        Group {
            if firebaseService.isAppleLinked {
                backedUpLine
            } else {
                backupCard
            }
        }
        .alert("Restore your backed-up account?", isPresented: $showRestoreAlert) {
            Button("Cancel", role: .cancel) {
                restoreCredential = nil
            }
            Button("Restore that account") {
                restore()
            }
        } message: {
            Text("This Apple ID already backs up another All-In Poker account (from before a reinstall or on another phone). Restoring switches this phone to that account and its groups.\n\nGroups you created or joined on the current account won't carry over, and you'll leave any live game you're in.")
        }
    }

    // MARK: - Backed up

    private var backedUpLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "apple.logo")
            Text("Backed up with Apple")
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(AppTheme.accent)
        }
        .font(.footnote)
        .foregroundStyle(AppTheme.textSecondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Not backed up

    private var backupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 44, height: 44)
                    Image(systemName: "icloud.and.arrow.up")
                        .font(.system(size: 18))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Back up your account")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Sign in with Apple so your groups survive a new phone or reinstall.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            SignInWithAppleButton(.signIn) { request in
                let nonce = FirebaseService.makeNonce()
                currentNonce = nonce
                // No name or email needed: the Apple ID only identifies the account
                request.requestedScopes = []
                request.nonce = FirebaseService.sha256(nonce)
            } onCompletion: { result in
                handle(result)
            }
            .signInWithAppleButtonStyle(.white)
            .frame(height: 50)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .disabled(isWorking)
            .opacity(isWorking ? 0.5 : 1)
            .overlay {
                if isWorking {
                    ProgressView()
                        .tint(.black)
                }
            }

            if let errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(errorMessage)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.footnote)
                .foregroundStyle(.red)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(AppTheme.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                )
        )
    }

    // MARK: - Actions

    private func handle(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            show(error)
        case .success(let authorization):
            let credential: AuthCredential
            do {
                credential = try FirebaseService.appleCredential(from: authorization, rawNonce: currentNonce)
            } catch {
                show(error)
                return
            }
            errorMessage = nil
            isWorking = true
            firebaseService.backUpWithApple(credential: credential) { result in
                isWorking = false
                switch result {
                case .success(.linked):
                    break
                case .success(.alreadyInUse(let existing)):
                    restoreCredential = existing
                    showRestoreAlert = true
                case .failure(let error):
                    show(error)
                }
            }
        }
    }

    private func restore() {
        guard let credential = restoreCredential else { return }
        restoreCredential = nil
        errorMessage = nil
        isWorking = true
        firebaseService.restoreAppleAccount(with: credential) { result in
            isWorking = false
            switch result {
            case .success:
                onRestored?()
            case .failure(let error):
                show(error)
            }
        }
    }

    private func show(_ error: Error) {
        let message = FirebaseService.appleBackupErrorMessage(for: error)
        // Empty when the user cancelled: nothing to show
        errorMessage = message.isEmpty ? nil : message
    }
}

#Preview {
    ZStack {
        AppTheme.background.ignoresSafeArea()
        AccountBackupCard(cornerRadius: 18)
            .padding()
    }
}
