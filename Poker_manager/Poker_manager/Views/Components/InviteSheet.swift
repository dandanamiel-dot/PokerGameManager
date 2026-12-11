import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

// One way to invite people, used everywhere a code is shared:
// - `InviteButton`: compact "Invite" capsule that opens `InviteSheet`
// - `InviteSheet`: the code, a QR code of the invite link, Copy and Share
// - `InviteCard`: the sheet's content, for embedding (e.g. after creating a group)

struct InviteSheet: View {
    enum Kind {
        /// Permanent group membership (6-character group code)
        case group(name: String)
        /// Watch one live game (6-digit game code)
        case game
    }

    let code: String
    let kind: Kind

    init(code: String, kind: Kind) {
        self.code = code
        self.kind = kind
    }

    var body: some View {
        ScrollView {
            InviteCard(code: code, kind: kind)
                .padding(.horizontal, 20)
                .padding(.vertical, 24)
        }
        .appSheet(title: "Invite", cancelTitle: "Done")
    }
}

// MARK: - Invite Card

struct InviteCard: View {
    let code: String
    let kind: InviteSheet.Kind

    @State private var copied = false

    init(code: String, kind: InviteSheet.Kind) {
        self.code = code
        self.kind = kind
    }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text(codeLabel)
                    .font(.caption.bold())
                    .foregroundStyle(AppTheme.textSecondary)
                    .tracking(2)

                Text(code)
                    .font(.system(size: 40, weight: .bold, design: .monospaced))
                    .foregroundStyle(AppTheme.accent)
                    .kerning(4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .textSelection(.enabled)

                if let groupName, !groupName.isEmpty {
                    Text(groupName)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            // Scanning opens the invite page, which opens the app on this code
            QRCodeImage(text: inviteURL.absoluteString)
                .frame(width: 180, height: 180)
                .padding(14)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel("QR code with the invite link for \(code)")

            HStack(spacing: 12) {
                Button {
                    UIPasteboard.general.string = code
                    withAnimation(.spring(response: 0.3)) { copied = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        withAnimation { copied = false }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(copied ? "Copied" : "Copy")
                    }
                    .font(.headline)
                    .foregroundStyle(AppTheme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        Capsule()
                            .stroke(AppTheme.accent.opacity(0.6), lineWidth: 1.5)
                    )
                }

                ShareLink(item: shareText, subject: Text(shareSubject)) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up")
                        Text("Share")
                    }
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(AppTheme.accent))
                }
            }

            Text("Friends tap the link or scan the QR code, or enter this code under Join on the start screen.")
                .font(.footnote)
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(AppTheme.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(AppTheme.accent.opacity(0.25), lineWidth: 1)
                )
        )
    }

    private var codeLabel: String {
        switch kind {
        case .group: return "GROUP CODE"
        case .game: return "GAME CODE"
        }
    }

    private var groupName: String? {
        switch kind {
        case .group(let name): return name
        case .game: return nil
        }
    }

    private var shareSubject: String {
        switch kind {
        case .group: return "Poker Group Invite"
        case .game: return "Live Poker Game"
        }
    }

    private var shareText: String {
        InviteCard.shareText(code: code, kind: kind)
    }

    private var inviteURL: URL {
        InviteLink.webURL(for: code)
    }

    /// The message sent with the Share button. The https link is tappable in
    /// any messenger (custom-scheme links often aren't); the web page opens
    /// the app. The code follows for typing it in by hand.
    static func shareText(code: String, kind: InviteSheet.Kind) -> String {
        let link = InviteLink.webURL(for: code).absoluteString
        switch kind {
        case .group(let name):
            if name.isEmpty {
                return "Join my poker group on All-In Poker Manager: \(link) (code \(code))"
            }
            return "Join my poker group \"\(name)\" on All-In Poker Manager: \(link) (code \(code))"
        case .game:
            return "Watch my poker game live on All-In Poker Manager: \(link) (game code \(code))"
        }
    }
}

// MARK: - Invite Button

/// Compact "Invite" capsule that opens the invite sheet.
struct InviteButton: View {
    let code: String
    let kind: InviteSheet.Kind

    @State private var showInvite = false

    init(code: String, kind: InviteSheet.Kind) {
        self.code = code
        self.kind = kind
    }

    var body: some View {
        Button {
            showInvite = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.badge.plus")
                Text("Invite")
            }
            .font(.subheadline.bold())
            .foregroundStyle(AppTheme.accent)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(AppTheme.accent.opacity(0.15))
            )
            .overlay(
                Capsule()
                    .stroke(AppTheme.accent.opacity(0.35), lineWidth: 1)
            )
        }
        .accessibilityHint("Shows the code to share")
        .sheet(isPresented: $showInvite) {
            InviteSheet(code: code, kind: kind)
        }
    }
}

// MARK: - QR Code

/// Crisp QR code drawn with CoreImage's built-in generator (no third-party frameworks).
struct QRCodeImage: View {
    let text: String

    var body: some View {
        Image(uiImage: QRCodeImage.make(from: text))
            .interpolation(.none)
            .resizable()
            .scaledToFit()
    }

    static func make(from string: String) -> UIImage {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        if let outputImage = filter.outputImage,
           let cgImage = context.createCGImage(outputImage, from: outputImage.extent) {
            return UIImage(cgImage: cgImage)
        }
        return UIImage(systemName: "xmark.circle") ?? UIImage()
    }
}

#Preview {
    InviteSheet(code: "A3F29X", kind: .group(name: "Friday Night Poker"))
}
