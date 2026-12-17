import XCTest
@testable import PokerLiveCore

final class JoinCodeTests: XCTestCase {

    // MARK: - Bare codes

    func testGroupCode() {
        XCTAssertEqual(JoinCode.parse("A3F29X"), .group("A3F29X"))
    }

    func testGroupCodeIsUppercasedAndTrimmed() {
        XCTAssertEqual(JoinCode.parse("  a3f29x \n"), .group("A3F29X"))
    }

    func testGroupCodeWithSpacesOrDashes() {
        XCTAssertEqual(JoinCode.parse("A3F-29X"), .group("A3F29X"))
        XCTAssertEqual(JoinCode.parse("a3f 29x"), .group("A3F29X"))
    }

    func testAllLetterGroupCode() {
        XCTAssertEqual(JoinCode.parse("ABCDEF"), .group("ABCDEF"))
    }

    func testGameCode() {
        XCTAssertEqual(JoinCode.parse("123456"), .game("123456"))
    }

    func testGameCodeWithSpacesOrDashes() {
        XCTAssertEqual(JoinCode.parse("123 456"), .game("123456"))
        XCTAssertEqual(JoinCode.parse("123-456"), .game("123456"))
    }

    func testAllDigitCodeIsAlwaysAGame() {
        // Digits 2-9 are in the group alphabet, but all-digit means game
        XCTAssertEqual(JoinCode.parse("234567"), .game("234567"))
    }

    func testGameCodeMayContainZeroAndOne() {
        XCTAssertEqual(JoinCode.parse("100100"), .game("100100"))
    }

    // MARK: - Invalid input

    func testWrongLength() {
        XCTAssertNil(JoinCode.parse(""))
        XCTAssertNil(JoinCode.parse("   "))
        XCTAssertNil(JoinCode.parse("A3F29"))
        XCTAssertNil(JoinCode.parse("A3F29XY"))
        XCTAssertNil(JoinCode.parse("12345"))
        XCTAssertNil(JoinCode.parse("1234567"))
    }

    func testCharactersOutsideTheGroupAlphabet() {
        XCTAssertNil(JoinCode.parse("A0F29X")) // zero
        XCTAssertNil(JoinCode.parse("A1F29X")) // one
        XCTAssertNil(JoinCode.parse("ABCDEI")) // I
        XCTAssertNil(JoinCode.parse("ABCDEO")) // O
        XCTAssertNil(JoinCode.parse("A3F29!"))
    }

    func testOrdinaryTextIsNotACode() {
        XCTAssertNil(JoinCode.parse("hello there"))
        XCTAssertNil(JoinCode.parse("come and play please"))
        XCTAssertNil(JoinCode.parse("Join the game!"))
    }

    // MARK: - Pasted messages and links

    func testOldGroupInviteMessage() {
        let text = "Join my poker group \"Friday Night\" using code: A3F29X"
        XCTAssertEqual(JoinCode.parse(text), .group("A3F29X"))
    }

    func testGroupInviteMessage() {
        let text = "Join my poker group \"Friday Night\" on All-In Poker Manager. Code: A3F29X"
        XCTAssertEqual(JoinCode.parse(text), .group("A3F29X"))
    }

    func testGroupInviteWhenTheGroupNameSaysCode() {
        let text = "Join my poker group \"Code Monkeys 2025\" on All-In Poker Manager. Code: ABCDEF"
        XCTAssertEqual(JoinCode.parse(text), .group("ABCDEF"))
    }

    func testGameInviteMessage() {
        let text = "Watch my poker game live on All-In Poker Manager. Game code: 123456"
        XCTAssertEqual(JoinCode.parse(text), .game("123456"))
    }

    func testGameInviteMessageWithSpacedCode() {
        XCTAssertEqual(JoinCode.parse("Game code: 123 456. See you there!"), .game("123456"))
    }

    func testLinks() {
        XCTAssertEqual(JoinCode.parse("allinpoker://join/A3F29X"), .group("A3F29X"))
        XCTAssertEqual(JoinCode.parse("allinpoker://join/123456"), .game("123456"))
        XCTAssertEqual(JoinCode.parse("https://example.com/join/a3f29x?ref=share"), .group("A3F29X"))
    }

    func testWebInviteLinks() {
        XCTAssertEqual(JoinCode.parse("https://dandanamiel-dot.github.io/join/?c=A3F29X"), .group("A3F29X"))
        XCTAssertEqual(JoinCode.parse("https://dandanamiel-dot.github.io/join/?c=a3f29x"), .group("A3F29X"))
        XCTAssertEqual(JoinCode.parse("https://dandanamiel-dot.github.io/join/?c=123456"), .game("123456"))
        XCTAssertEqual(JoinCode.parse("https://dandanamiel-dot.github.io/join?code=A3F29X&x=1"), .group("A3F29X"))
        XCTAssertEqual(JoinCode.parse("allinpoker://join?c=A3F29X"), .group("A3F29X"))
    }

    func testInviteMessageWithWebLink() {
        let group = "Join my poker group \"Friday Night\" on All-In Poker Manager: https://dandanamiel-dot.github.io/join/?c=A3F29X (code A3F29X)"
        XCTAssertEqual(JoinCode.parse(group), .group("A3F29X"))
        let game = "Watch my poker game live on All-In Poker Manager: https://dandanamiel-dot.github.io/join/?c=123456 (game code 123456)"
        XCTAssertEqual(JoinCode.parse(game), .game("123456"))
    }

    func testLinkFollowedByPunctuation() {
        XCTAssertEqual(JoinCode.parse("Join here: https://dandanamiel-dot.github.io/join/?c=A3F29X."), .group("A3F29X"))
    }

    // MARK: - Invite links

    func testInviteLinkURLs() {
        XCTAssertEqual(InviteLink.webURL(for: "A3F29X").absoluteString, "https://dandanamiel-dot.github.io/join/?c=A3F29X")
        XCTAssertEqual(InviteLink.appURL(for: "123456").absoluteString, "allinpoker://join/123456")
    }

    func testInviteLinkRoundTrip() {
        XCTAssertEqual(InviteLink.code(from: InviteLink.webURL(for: "A3F29X")), .group("A3F29X"))
        XCTAssertEqual(InviteLink.code(from: InviteLink.appURL(for: "A3F29X")), .group("A3F29X"))
        XCTAssertEqual(InviteLink.code(from: InviteLink.webURL(for: "123456")), .game("123456"))
    }

    func testOpenedURLs() {
        XCTAssertEqual(InviteLink.code(from: URL(string: "allinpoker://join/A3F29X")!), .group("A3F29X"))
        XCTAssertEqual(InviteLink.code(from: URL(string: "ALLINPOKER://join/a3f29x")!), .group("A3F29X"))
        XCTAssertNil(InviteLink.code(from: URL(string: "allinpoker://join/")!))
        XCTAssertNil(InviteLink.code(from: URL(string: "https://example.com/join/?c=A3F29X")!))
        XCTAssertNil(InviteLink.code(from: URL(string: "https://dandanamiel-dot.github.io/other/?c=A3F29X")!))
        XCTAssertNil(InviteLink.code(from: URL(string: "otherapp://join/A3F29X")!))
    }

    func testRoomWithSpacedDigits() {
        XCTAssertEqual(JoinCode.parse("Room 123 456"), .game("123456"))
        XCTAssertEqual(JoinCode.parse("Room #12-34-56"), .game("123456"))
    }

    func testCodeInsideAMessageWithoutALabel() {
        XCTAssertEqual(JoinCode.parse("hey, join us with A3F29X tonight"), .group("A3F29X"))
        XCTAssertEqual(JoinCode.parse("hey, join us with ABCDEF tonight"), .group("ABCDEF"))
    }

    // MARK: - Helpers

    func testCodeAndKind() {
        XCTAssertEqual(JoinCode.group("A3F29X").code, "A3F29X")
        XCTAssertEqual(JoinCode.game("123456").code, "123456")
        XCTAssertTrue(JoinCode.group("A3F29X").isGroup)
        XCTAssertFalse(JoinCode.game("123456").isGroup)
    }
}
