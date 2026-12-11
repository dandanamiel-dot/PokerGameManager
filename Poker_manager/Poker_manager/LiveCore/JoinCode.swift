import Foundation

/// A code someone typed or pasted into the Join screen.
///
/// There are two kinds of code:
/// - Group code: 6 characters from `groupAlphabet` (no I/O/0/1), at least one
///   letter. Joining adds you to the group for good (Firestore groups/{code}).
/// - Game code: 6 digits. Joining lets you watch one live game (rooms/{code}).
///
/// The group alphabet contains the digits 2-9, so an all-digit group code is
/// possible in theory; an all-digit code is always treated as a game code.
nonisolated enum JoinCode: Equatable {
    case group(String)
    case game(String)

    static let length = 6
    static let groupAlphabet: Set<Character> = Set("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    /// The normalized code (uppercase, no spaces or dashes).
    var code: String {
        switch self {
        case .group(let code), .game(let code):
            return code
        }
    }

    var isGroup: Bool {
        if case .group = self { return true }
        return false
    }

    /// Reads a code from what the user typed or pasted: the bare code
    /// ("a3f-29x", "123 456"), an invite message ("... Code: A3F29X"), or a
    /// link ("allinpoker://join/A3F29X", "https://.../join/?c=A3F29X").
    /// Returns nil if no code is found.
    static func parse(_ text: String) -> JoinCode? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Just the code, maybe with spaces or dashes
        let compact = String(trimmed.filter { !$0.isWhitespace && $0 != "-" }).uppercased()
        if let code = classify(compact) {
            return code
        }

        // 2a. A link anywhere in the text: the "c" (or "code") query
        // parameter, else the last path component
        for word in trimmed.split(whereSeparator: { $0.isWhitespace }) where word.contains("://") {
            if let code = codeInLink(String(word)) {
                return code
            }
        }

        // 2b. A link: the code is the last path component
        if trimmed.contains("://"), let lastComponent = trimmed.split(separator: "/").last {
            let path = lastComponent.split(whereSeparator: { $0 == "?" || $0 == "#" }).first
            if let path, let code = classify(String(path).uppercased()) {
                return code
            }
        }

        // 3. An invite message: the code follows the last "code" label
        if let range = trimmed.range(of: "code", options: [.caseInsensitive, .backwards]) {
            let tokens = tokenize(trimmed[range.upperBound...])
            if let code = candidates(in: tokens, requireCodeLikeGroup: false).first {
                return code
            }
        }

        // 4. Any code-looking word, preferring the last one
        let tokens = tokenize(Substring(trimmed))
        if let code = candidates(in: tokens, requireCodeLikeGroup: true).last {
            return code
        }

        // 5. Digits scattered through the text ("Room #12-34-56")
        let digits = String(trimmed.filter(isDigit))
        if digits.count == length {
            return .game(digits)
        }

        return nil
    }

    /// Classifies an already-normalized (uppercase, no separators) string.
    static func classify(_ code: String) -> JoinCode? {
        guard code.count == length else { return nil }
        if code.allSatisfy(isDigit) {
            return .game(code)
        }
        // Not all digits and every character in the alphabet, so it has a letter
        if code.allSatisfy({ groupAlphabet.contains($0) }) {
            return .group(code)
        }
        return nil
    }

    // MARK: - Helpers

    /// The code in one link, from its "c"/"code" query parameter or its last
    /// path component. Trailing punctuation (from a message) is ignored.
    private static func codeInLink(_ link: String) -> JoinCode? {
        guard let components = URLComponents(string: link) else { return nil }
        let queryNames: Set<String> = ["c", "code"]
        if let value = components.queryItems?.first(where: { queryNames.contains($0.name.lowercased()) })?.value {
            let compact = String(value.filter(isAlphanumeric)).uppercased()
            if let code = classify(compact) {
                return code
            }
        }
        if let last = components.path.split(separator: "/").last {
            let compact = String(last.filter(isAlphanumeric)).uppercased()
            if let code = classify(compact) {
                return code
            }
        }
        return nil
    }

    private static func isDigit(_ character: Character) -> Bool {
        character.isASCII && character.isNumber
    }

    private static func isAlphanumeric(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber)
    }

    /// Runs of ASCII letters and digits, in order.
    private static func tokenize(_ text: Substring) -> [String] {
        text.split(whereSeparator: { !isAlphanumeric($0) }).map(String.init)
    }

    /// Codes found in the tokens, in order. A group code must be one token.
    /// A game code may be split over several all-digit tokens ("123 456").
    /// With `requireCodeLikeGroup`, a group code must contain a digit or be
    /// written in capitals, so ordinary words ("please") are not taken as codes.
    private static func candidates(in tokens: [String], requireCodeLikeGroup: Bool) -> [JoinCode] {
        var found: [JoinCode] = []
        for index in tokens.indices {
            let token = tokens[index]

            if token.allSatisfy(isDigit) {
                var digits = ""
                var next = index
                while next < tokens.count, tokens[next].allSatisfy(isDigit), digits.count < length {
                    digits += tokens[next]
                    next += 1
                }
                if digits.count == length {
                    found.append(.game(digits))
                }
                continue
            }

            guard let code = classify(token.uppercased()) else { continue }
            if requireCodeLikeGroup {
                let hasDigit = token.contains(where: isDigit)
                let isCapitalized = !token.contains(where: { $0.isLowercase })
                guard hasDigit || isCapitalized else { continue }
            }
            found.append(code)
        }
        return found
    }
}

/// Invite links for a group or game code.
///
/// - Shared link: `https://dandanamiel-dot.github.io/join/?c=CODE`. It is
///   tappable in every messenger; the web page opens the app through the
///   custom scheme (or shows the code if the app isn't installed).
/// - App link: `allinpoker://join/CODE`, which the app handles directly.
nonisolated enum InviteLink {
    static let appScheme = "allinpoker"
    static let webHost = "dandanamiel-dot.github.io"
    static let webPath = "/join/"

    /// The link to share (and put in QR codes).
    static func webURL(for code: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = webHost
        components.path = webPath
        components.queryItems = [URLQueryItem(name: "c", value: code)]
        // Every part is fixed or a plain code, so this always succeeds
        return components.url ?? URL(string: "https://\(webHost)\(webPath)")!
    }

    /// The link that opens the app directly.
    static func appURL(for code: String) -> URL {
        URL(string: "\(appScheme)://join/\(code)") ?? URL(string: "\(appScheme)://join")!
    }

    /// The code in a link the app was opened with, or nil if the link isn't
    /// an invite link.
    static func code(from url: URL) -> JoinCode? {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        switch scheme {
        case appScheme:
            return JoinCode.parse(url.absoluteString)
        case "https", "http":
            guard url.host?.lowercased() == webHost,
                  url.path.lowercased().hasPrefix("/join") else { return nil }
            return JoinCode.parse(url.absoluteString)
        default:
            return nil
        }
    }
}
