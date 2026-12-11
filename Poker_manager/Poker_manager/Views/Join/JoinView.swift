import SwiftUI

/// The one place to enter a code. A group code (letters and digits) adds you
/// to a group; a game code (6 digits) lets you watch one live game.
struct JoinView: View {
    private let firebaseService = FirebaseService.shared
    @Environment(\.dismiss) private var dismiss

    var onGroupJoined: ((PokerGroup) -> Void)?
    var onGameJoined: (() -> Void)?

    @AppStorage(FirebaseService.liveDisplayNameKey) private var savedDisplayName = ""
    @State private var codeText: String
    @State private var displayName = ""
    @State private var isJoining = false
    @State private var errorMessage: String?
    @State private var joinedGroup: PokerGroup?
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case code
        case name
    }

    init(initialCode: String? = nil,
         onGroupJoined: ((PokerGroup) -> Void)? = nil,
         onGameJoined: (() -> Void)? = nil) {
        self.onGroupJoined = onGroupJoined
        self.onGameJoined = onGameJoined
        _codeText = State(initialValue: initialCode ?? "")
    }

    var body: some View {
        Group {
            if let group = joinedGroup {
                joinSuccessView(group: group)
            } else {
                joinFormView
            }
        }
        .appSheet(title: "Join", cancelTitle: joinedGroup == nil ? "Cancel" : "Done")
    }

    // MARK: - Form

    private var joinFormView: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Image(systemName: "person.badge.plus")
                        .font(.system(size: 44))
                        .foregroundStyle(AppTheme.accent)

                    Text("Enter a code")
                        .font(.title2.bold())
                        .foregroundStyle(.white)

                    Text("Type or paste the code you were sent")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 24)

                // Code
                VStack(alignment: .leading, spacing: 8) {
                    Text("Code")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)

                    TextField("", text: $codeText, prompt: Text("A3F29X or 123456").foregroundColor(AppTheme.textSecondary.opacity(0.5)))
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .submitLabel(.next)
                        .focused($focusedField, equals: .code)
                        .onSubmit { focusedField = .name }
                        .padding(.vertical, 14)
                        .padding(.horizontal, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .fill(Color.white.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(
                                    parsedCode != nil ? AppTheme.accent : AppTheme.accent.opacity(0.3),
                                    lineWidth: parsedCode != nil ? 2 : 1
                                )
                        )
                        .onChange(of: codeText) { _, newValue in
                            codeChanged(to: newValue)
                        }

                    codeHint
                }

                // Name
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your name")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)

                    TextField("", text: $displayName, prompt: Text("e.g. Dana").foregroundColor(AppTheme.textSecondary.opacity(0.5)))
                        .foregroundStyle(.white)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.join)
                        .focused($focusedField, equals: .name)
                        .onSubmit { join() }
                        .padding()
                        .background(
                            RoundedRectangle(cornerRadius: 14)
                                .fill(Color.white.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(AppTheme.accent.opacity(0.3), lineWidth: 1)
                        )
                        .onChange(of: displayName) { _, newValue in
                            if newValue.count > 30 { displayName = String(newValue.prefix(30)) }
                        }
                }

                // Error
                if let errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(errorMessage)
                    }
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.red.opacity(0.1))
                    .clipShape(Capsule())
                }

                // Join
                Button {
                    join()
                } label: {
                    HStack {
                        if isJoining {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: "arrow.right.circle.fill")
                            Text("Join")
                        }
                    }
                    .font(.headline)
                    .foregroundStyle(canJoin ? Color.black : Color.white.opacity(0.6))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(canJoin ? AppTheme.accent : Color.gray.opacity(0.3))
                    )
                }
                .disabled(!canJoin || isJoining)

                Text("Group codes have letters and add you to a group. Game codes are 6 digits and let you watch one game.")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            prefillName()
            if codeText.isEmpty {
                focusedField = .code
            } else {
                codeChanged(to: codeText)
            }
        }
    }

    /// One line under the code field saying what kind of code it is.
    private var codeHint: some View {
        HStack(spacing: 6) {
            switch parsedCode {
            case .some(.group):
                Image(systemName: "person.3.fill")
                    .foregroundStyle(AppTheme.accent)
                Text("Group code")
                    .foregroundStyle(AppTheme.accent)
                    .fontWeight(.semibold)
                Text("· adds you to the group")
                    .foregroundStyle(AppTheme.textSecondary)
            case .some(.game):
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .foregroundStyle(AppTheme.accent)
                Text("Game code")
                    .foregroundStyle(AppTheme.accent)
                    .fontWeight(.semibold)
                Text("· watch one live game")
                    .foregroundStyle(AppTheme.textSecondary)
            case .none:
                if looksInvalid {
                    Image(systemName: "questionmark.circle")
                    Text("That doesn't look like a group or game code")
                } else {
                    // Keeps the layout from jumping while typing
                    Text(" ")
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(AppTheme.textSecondary)
        .frame(maxWidth: .infinity, alignment: .center)
        .animation(.easeInOut(duration: 0.15), value: parsedCode)
    }

    // MARK: - Success

    private func joinSuccessView(group: PokerGroup) -> some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 60))
                .foregroundStyle(.green)

            Text("You're In!")
                .font(.title.bold())
                .foregroundStyle(.white)

            Text("Joined \"\(group.name)\"")
                .foregroundStyle(AppTheme.textSecondary)

            HStack(spacing: 12) {
                Text("\(group.memberCount) member\(group.memberCount == 1 ? "" : "s")")
                    .foregroundStyle(AppTheme.accent)
                    .font(.headline)

                Text("•")
                    .foregroundStyle(AppTheme.textSecondary)

                Text("\(group.currencySymbol) \(group.currency)")
                    .foregroundStyle(AppTheme.accent.opacity(0.7))
                    .font(.headline)
            }

            Spacer()

            AccentButton(title: "Go to Group", icon: "arrow.right") {
                if let callback = onGroupJoined {
                    callback(group)
                } else {
                    dismiss()
                }
            }
            .padding(.bottom, 40)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Helpers

    private var parsedCode: JoinCode? {
        JoinCode.parse(codeText)
    }

    private var trimmedName: String {
        displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Enough has been typed to be a code, but it isn't one.
    private var looksInvalid: Bool {
        let compact = codeText.filter { !$0.isWhitespace && $0 != "-" }
        return compact.count >= JoinCode.length && parsedCode == nil
    }

    private var canJoin: Bool {
        guard let parsedCode else { return false }
        // A group needs a member name; a game viewer can stay "Guest"
        return !parsedCode.isGroup || !trimmedName.isEmpty
    }

    /// A pasted invite message or link is replaced by just its code.
    private func codeChanged(to newValue: String) {
        errorMessage = nil
        // Show a typed code in capitals (the parser accepts either case).
        // Longer text may be a pasted message or link; it is handled below.
        if newValue.count <= 8 {
            let upper = newValue.uppercased()
            if upper != newValue {
                codeText = upper
            }
            return
        }
        guard let code = JoinCode.parse(newValue) else { return }
        codeText = code.code
        if trimmedName.isEmpty {
            focusedField = .name
        }
    }

    private func prefillName() {
        guard displayName.isEmpty else { return }
        if !savedDisplayName.isEmpty {
            displayName = savedDisplayName
        } else if let uid = firebaseService.currentUserId,
                  let groupName = firebaseService.activeGroup?.memberNames[uid] {
            displayName = groupName
        }
    }

    private func join() {
        guard canJoin, !isJoining, let code = parsedCode else { return }
        let name = trimmedName
        if !name.isEmpty {
            // Shown to the host of a game you watch, and prefilled next time
            savedDisplayName = name
        }
        focusedField = nil
        errorMessage = nil
        isJoining = true

        switch code {
        case .group(let groupCode):
            firebaseService.joinGroup(code: groupCode, displayName: name) { result in
                isJoining = false
                switch result {
                case .success(let group):
                    withAnimation {
                        joinedGroup = group
                    }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
        case .game(let gameCode):
            firebaseService.joinRoom(code: gameCode) { result in
                isJoining = false
                switch result {
                case .success:
                    onGameJoined?()
                    dismiss()
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

#Preview {
    JoinView(initialCode: "A3F29X")
}
