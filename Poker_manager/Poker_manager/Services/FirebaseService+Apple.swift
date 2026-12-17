import Foundation
import AuthenticationServices
import CryptoKit
import FirebaseAuth

// Optional account backup with Sign in with Apple.
//
// Everyone starts with an anonymous Firebase account. Reinstalling the app or
// moving to a new phone would create a new anonymous account (a new uid), and
// with it the user would lose host rights and group membership. Backing up
// links an Apple ID to the current anonymous account, so the uid stays the
// same and signing in with that Apple ID later brings the same account back.

/// What happened when the user tried to back up with Apple.
enum AppleBackupResult {
    /// The Apple ID now backs up this account (the uid didn't change).
    case linked
    /// The Apple ID already backs up a different account (e.g. from before a
    /// reinstall or on another phone). Pass the credential to
    /// `restoreAppleAccount(with:completion:)` to switch to that account.
    case alreadyInUse(AuthCredential)
}

enum AppleSignInError: LocalizedError {
    case missingToken
    case missingNonce
    case noAccount

    var errorDescription: String? {
        switch self {
        case .missingToken, .missingNonce:
            return "Sign in with Apple didn't complete. Please try again."
        case .noAccount:
            return "Couldn't restore that account. Please try again."
        }
    }
}

extension FirebaseService {

    static let appleProviderId = "apple.com"

    // MARK: - Nonce

    /// A random string sent (hashed) with the Apple request and (raw) to
    /// Firebase, so a stolen Apple ID token can't be replayed.
    static func makeNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        // SystemRandomNumberGenerator is cryptographically secure on Apple platforms
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in charset.randomElement(using: &generator)! })
    }

    /// Hex SHA256 of the nonce, as Apple expects in the request.
    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    /// The Firebase credential for a completed Sign in with Apple request.
    static func appleCredential(from authorization: ASAuthorization, rawNonce: String?) throws -> AuthCredential {
        guard let rawNonce else { throw AppleSignInError.missingNonce }
        guard let appleCredential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = appleCredential.identityToken,
              let idToken = String(data: tokenData, encoding: .utf8) else {
            throw AppleSignInError.missingToken
        }
        return OAuthProvider.appleCredential(withIDToken: idToken,
                                             rawNonce: rawNonce,
                                             fullName: appleCredential.fullName)
    }

    // MARK: - State

    /// Updates `isAppleLinked` from the signed-in user's providers.
    func refreshAppleLinkState() {
        let linked = Auth.auth().currentUser?.providerData
            .contains { $0.providerID == Self.appleProviderId } ?? false
        if isAppleLinked != linked {
            isAppleLinked = linked
        }
    }

    // MARK: - Back up (link)

    /// Links the Apple credential to the current (anonymous) account, keeping
    /// the same uid. If this Apple ID already backs up another account, the
    /// result is `.alreadyInUse` with a credential for restoring it.
    func backUpWithApple(credential: AuthCredential,
                         completion: @escaping (Result<AppleBackupResult, Error>) -> Void) {
        guard let user = Auth.auth().currentUser else {
            // Never got an anonymous account (e.g. offline at launch): signing
            // in with Apple restores the backed-up account, or starts a new
            // one that is backed up from the start.
            restoreAppleAccount(with: credential) { result in
                completion(result.map { _ in AppleBackupResult.linked })
            }
            return
        }

        user.link(with: credential) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let error else {
                    self.refreshAppleLinkState()
                    completion(.success(.linked))
                    return
                }

                let nsError = error as NSError
                guard nsError.domain == AuthErrors.domain else {
                    completion(.failure(error))
                    return
                }
                switch nsError.code {
                case AuthErrorCode.credentialAlreadyInUse.rawValue:
                    // This Apple ID already backs up another account
                    if let existing = nsError.userInfo[AuthErrors.userInfoUpdatedCredentialKey] as? AuthCredential {
                        completion(.success(.alreadyInUse(existing)))
                    } else {
                        completion(.failure(error))
                    }
                case AuthErrorCode.providerAlreadyLinked.rawValue:
                    // Already backed up with Apple
                    self.refreshAppleLinkState()
                    completion(.success(.linked))
                default:
                    completion(.failure(error))
                }
            }
        }
    }

    // MARK: - Restore (sign in)

    /// Signs in to the account this Apple credential backs up, replacing the
    /// current account on this phone (the uid changes). Leaves any live game
    /// and reloads the groups of the restored account. Groups joined only by
    /// the current anonymous account don't carry over.
    func restoreAppleAccount(with credential: AuthCredential,
                             completion: @escaping (Result<Void, Error>) -> Void) {
        // Leave the room while still signed in as the current account, so its
        // presence entry can be removed.
        if activeRoom != nil || roomCode != nil {
            leaveRoom()
        }

        Auth.auth().signIn(with: credential) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let user = result?.user else {
                    completion(.failure(error ?? AppleSignInError.noAccount))
                    return
                }
                self.switchAccount(to: user)
                completion(.success(()))
            }
        }
    }

    /// Resets everything tied to the previous account and loads the new one.
    private func switchAccount(to user: User) {
        stopGroupListener()
        stopGroupRoomsListener()
        activeGroup = nil
        groupLiveRooms = []
        userGroups = []
        connectionError = nil

        currentUserId = user.uid
        isAuthenticated = true
        refreshAppleLinkState()
        loadUserGroups()
    }

    // MARK: - Messages

    /// A short, user-facing message for a failed backup or restore.
    static func appleBackupErrorMessage(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == AuthErrors.domain {
            switch nsError.code {
            case AuthErrorCode.networkError.rawValue:
                return "No connection. Check your internet and try again."
            case AuthErrorCode.operationNotAllowed.rawValue:
                return "Sign in with Apple isn't available for this app yet."
            case AuthErrorCode.emailAlreadyInUse.rawValue,
                 AuthErrorCode.accountExistsWithDifferentCredential.rawValue:
                return "This Apple ID is already used by another account."
            default:
                break
            }
        }
        if let authorizationError = error as? ASAuthorizationError {
            switch authorizationError.code {
            case .canceled:
                return ""
            case .unknown, .notHandled, .failed:
                return "Sign in with Apple isn't available right now. Check that you're signed in to iCloud and try again."
            default:
                break
            }
        }
        return error.localizedDescription
    }
}
