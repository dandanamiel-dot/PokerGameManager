import XCTest
@testable import PokerLiveCore

final class SharedGameTests: XCTestCase {

    private let start = Date(timeIntervalSince1970: 1_700_000_000.25)

    private func game(updatedAt: Date? = nil, deleted: Bool = false) -> SharedGame {
        SharedGame(
            id: "game-1",
            groupId: "ABC234",
            createdAt: start,
            endedAt: start.addingTimeInterval(3_600),
            createdBy: "host",
            updatedAt: updatedAt ?? start.addingTimeInterval(3_600),
            updatedBy: "host",
            roomCode: nil,
            notes: "Friday",
            deleted: deleted,
            players: [
                SharedGamePlayer(id: "p1", name: "Dan", avatar: "person"),
                SharedGamePlayer(id: "p2", name: "Avi", avatar: "person"),
            ],
            buyIns: [
                SharedBuyIn(id: "b1", playerId: "p1", amount: 100, timestamp: start),
                SharedBuyIn(id: "b2", playerId: "p2", amount: 100, timestamp: start.addingTimeInterval(60)),
                SharedBuyIn(id: "b3", playerId: "p1", amount: 50, timestamp: start.addingTimeInterval(600)),
            ],
            cashOuts: [
                SharedCashOut(playerId: "p1", amount: 250, timestamp: nil),
            ]
        )
    }

    // MARK: Ids

    func testRoomGamesGetTheSameIdOnEveryPhone() {
        let hostId = SharedGame.documentId(localId: UUID().uuidString, roomCode: "123456", createdAt: start)
        let viewerId = SharedGame.documentId(localId: UUID().uuidString, roomCode: "123456",
                                             createdAt: start.addingTimeInterval(0.5))
        XCTAssertEqual(hostId, "room-123456-1700000000")
        XCTAssertEqual(hostId, viewerId)
    }

    func testReusedRoomCodeGetsANewId() {
        let first = SharedGame.documentId(localId: "a", roomCode: "123456", createdAt: start)
        let later = SharedGame.documentId(localId: "b", roomCode: "123456", createdAt: start.addingTimeInterval(86_400))
        XCTAssertNotEqual(first, later)
    }

    func testLocalGamesUseTheirOwnId() {
        let id = UUID().uuidString
        XCTAssertEqual(SharedGame.documentId(localId: id, roomCode: nil, createdAt: start), id)
        XCTAssertEqual(SharedGame.documentId(localId: id, roomCode: "  ", createdAt: start), id)
        XCTAssertFalse(SharedGame.documentId(localId: "a/b", roomCode: nil, createdAt: start).contains("/"))
    }

    func testStableUUIDKeepsRealUUIDs() {
        let uuid = UUID()
        XCTAssertEqual(SharedGame.stableUUID(for: uuid.uuidString), uuid)
        XCTAssertEqual(SharedGame.stableUUID(for: uuid.uuidString.lowercased()), uuid)
    }

    func testStableUUIDIsDeterministicForOtherIds() {
        XCTAssertEqual(SharedGame.stableUUID(for: "cashout-p1"), SharedGame.stableUUID(for: "cashout-p1"))
        XCTAssertNotEqual(SharedGame.stableUUID(for: "cashout-p1"), SharedGame.stableUUID(for: "cashout-p2"))
    }

    // MARK: Totals

    func testTotals() {
        let g = game()
        XCTAssertEqual(g.totalPot, 250)
        XCTAssertEqual(g.totalBuyIn(for: "p1"), 150)
        XCTAssertEqual(g.cashOut(for: "p1"), 250)
        XCTAssertNil(g.cashOut(for: "p2"))
        XCTAssertEqual(g.profitLoss(for: "p1"), 100)
        XCTAssertEqual(g.profitLoss(for: "p2"), -100)
        XCTAssertEqual(g.buyIns(for: "p1").map(\.id), ["b1", "b3"])
        XCTAssertTrue(g.isWithinLimits)
    }

    // MARK: Coding

    func testRoundTrips() throws {
        let g = game()
        let decoded = try JSONDecoder().decode(SharedGame.self, from: JSONEncoder().encode(g))
        XCTAssertEqual(decoded, g)
        XCTAssertEqual(decoded.schemaVersion, SharedGame.currentSchemaVersion)
    }

    func testDecodesWithMissingOptionalFields() throws {
        let json = """
        {"id": "g", "groupId": "ABC234", "createdAt": 0, "createdBy": "host"}
        """
        let g = try JSONDecoder().decode(SharedGame.self, from: Data(json.utf8))
        XCTAssertFalse(g.deleted)
        XCTAssertEqual(g.players, [])
        XCTAssertEqual(g.updatedBy, "host")
        XCTAssertEqual(g.updatedAt, g.createdAt)
        XCTAssertEqual(g.schemaVersion, 1)
    }

    // MARK: Content comparison

    func testSameContentIgnoresWriterTimeAndOrder() {
        var other = game()
        other.updatedAt = start.addingTimeInterval(9_999)
        other.updatedBy = "viewer"
        other.createdBy = "viewer"
        other.buyIns.reverse()
        other.players.reverse()
        other.createdAt = start.addingTimeInterval(0.000_1) // Firestore rounding
        XCTAssertTrue(game().hasSameContent(as: other))
    }

    func testDifferentContentIsNoticed() {
        var other = game()
        other.buyIns[0].amount = 200
        XCTAssertFalse(game().hasSameContent(as: other))

        var tombstone = game()
        tombstone.deleted = true
        XCTAssertFalse(game().hasSameContent(as: tombstone))
    }

    func testNormalizedTimestampRoundsToMilliseconds() {
        let d = Date(timeIntervalSince1970: 1.234_567)
        XCTAssertEqual(SharedGame.normalizedTimestamp(d).timeIntervalSince1970, 1.235, accuracy: 0.000_001)
        XCTAssertFalse(SharedGame.isNewer(d, than: SharedGame.normalizedTimestamp(d)))
        XCTAssertTrue(SharedGame.isNewer(d, than: nil))
        XCTAssertTrue(SharedGame.isNewer(d.addingTimeInterval(1), than: d))
    }

    // MARK: Download

    func testNewRemoteGameIsAdded() {
        XCTAssertEqual(SharedGame.downloadDecision(local: nil, remote: game()), .applyRemote)
    }

    func testDeletedRemoteGameWeNeverHadIsIgnored() {
        XCTAssertEqual(SharedGame.downloadDecision(local: nil, remote: game(deleted: true)), .skip)
    }

    func testNewerRemoteVersionReplacesOurs() {
        let local = SharedGameLocalState(syncedAt: start)
        XCTAssertEqual(SharedGame.downloadDecision(local: local, remote: game()), .applyRemote)
    }

    func testOwnEchoIsSkipped() {
        let remote = game()
        let local = SharedGameLocalState(syncedAt: remote.updatedAt)
        XCTAssertEqual(SharedGame.downloadDecision(local: local, remote: remote), .skip)
    }

    func testNeverSyncedLocalCopyAdoptsRemote() {
        XCTAssertEqual(SharedGame.downloadDecision(local: SharedGameLocalState(), remote: game()), .applyRemote)
    }

    func testUnsentLocalEditWins() {
        let remote = game()
        let local = SharedGameLocalState(syncedAt: start, dirtyAt: remote.updatedAt.addingTimeInterval(5))
        XCTAssertEqual(SharedGame.downloadDecision(local: local, remote: remote), .skip)
        // Pending write echoed back with the same time
        let echo = SharedGameLocalState(syncedAt: start, dirtyAt: remote.updatedAt)
        XCTAssertEqual(SharedGame.downloadDecision(local: echo, remote: remote), .skip)
    }

    func testRemoteEditNewerThanUnsentLocalEditWins() {
        let remote = game()
        let local = SharedGameLocalState(syncedAt: start, dirtyAt: remote.updatedAt.addingTimeInterval(-5))
        XCTAssertEqual(SharedGame.downloadDecision(local: local, remote: remote), .applyRemote)
    }

    func testGameBeingPlayedHereIsLeftAlone() {
        let local = SharedGameLocalState(isActive: true, syncedAt: start)
        XCTAssertEqual(SharedGame.downloadDecision(local: local, remote: game()), .skip)
        XCTAssertEqual(SharedGame.downloadDecision(local: local, remote: game(deleted: true)), .skip)
    }

    func testTombstoneDeletesLocalCopy() {
        let local = SharedGameLocalState(syncedAt: start)
        XCTAssertEqual(SharedGame.downloadDecision(local: local, remote: game(deleted: true)), .deleteLocal)
    }

    // MARK: Upload

    func testFirstUploadWrites() {
        XCTAssertEqual(SharedGame.uploadDecision(local: game(), isEdit: false, remote: nil), .write)
        XCTAssertEqual(SharedGame.uploadDecision(local: game(), isEdit: true, remote: nil), .write)
    }

    func testSameContentIsNotWrittenAgain() {
        var remote = game()
        remote.updatedBy = "viewer"
        XCTAssertEqual(SharedGame.uploadDecision(local: game(), isEdit: true, remote: remote), .alreadyInSync)
    }

    func testBackfillNeverOverwritesSomeoneElsesCopy() {
        var remote = game(updatedAt: start)
        remote.notes = "Edited by Avi"
        XCTAssertEqual(SharedGame.uploadDecision(local: game(), isEdit: false, remote: remote), .skipRemoteNewer)
    }

    func testNewerLocalEditOverwrites() {
        var remote = game(updatedAt: start)
        remote.notes = "Old"
        XCTAssertEqual(SharedGame.uploadDecision(local: game(), isEdit: true, remote: remote), .write)
    }

    func testOlderLocalEditLosesToNewerRemote() {
        var remote = game(updatedAt: start.addingTimeInterval(99_999))
        remote.notes = "Newer"
        XCTAssertEqual(SharedGame.uploadDecision(local: game(), isEdit: true, remote: remote), .skipRemoteNewer)
    }

    func testLocalEditCanBringBackADeletedGame() {
        let remote = game(updatedAt: start, deleted: true)
        XCTAssertEqual(SharedGame.uploadDecision(local: game(), isEdit: true, remote: remote), .write)
        XCTAssertEqual(SharedGame.uploadDecision(local: game(), isEdit: false, remote: remote), .skipRemoteNewer)
    }

    func testLimits() {
        var g = game()
        g.buyIns = (0...SharedGame.maxBuyIns).map {
            SharedBuyIn(id: "b\($0)", playerId: "p1", amount: 1, timestamp: start)
        }
        XCTAssertFalse(g.isWithinLimits)
    }
}
