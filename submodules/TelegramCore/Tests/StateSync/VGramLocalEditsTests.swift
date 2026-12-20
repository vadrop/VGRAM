import Postbox
import XCTest
@testable import TelegramCore

final class VGramLocalEditsTests: XCTestCase {
    private let account = StateSyncFixture.accountPeerId
    private let peer = StateSyncFixture.userPeerId(825711)
    private var fixture: StateSyncFixture!
    private var id: MessageId {
        return MessageId(peerId: peer, namespace: Namespaces.Message.Cloud, id: 42)
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        fixture = try StateSyncFixture(name: "vg-local-edits")
        fixture.seedAccount(state: nil)
        fixture.seedPeers([StateSyncFixture.makeUser(id: peer, firstName: "Local")])
        fixture.seedChat(peerId: peer)
        fixture.storeMessage(peerId: peer, id: id.id, timestamp: 1_700_000_000, authorId: peer, text: "caption")
    }

    override func tearDown() {
        if let fixture {
            _ = fixture.wait(vgRestoreLocalEdits(postbox: fixture.postbox, accountId: account, ids: [id]))
            XCTAssertTrue(fixture.close())
        }
        fixture = nil
        super.tearDown()
    }

    private func image(_ value: Int64) -> TelegramMediaImage {
        return TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalImage, id: value), representations: [],
            immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
    }

    func testFirstDateSurvivesMultipleEditsAndRestore() {
        _ = fixture.wait(vgEditMessageLocally(postbox: fixture.postbox, accountId: account, id: id, text: "edited"))
        for timestamp: Int32 in [1_600_000_000, 1_650_000_000] {
            XCTAssertEqual(fixture.wait(vgChangeLocalDate(postbox: fixture.postbox, accountId: account, ids: [id], timestamp: timestamp)), true)
            XCTAssertEqual(fixture.message(id)?.timestamp, timestamp)
            XCTAssertEqual(fixture.message(id)?.text, "edited")
        }
        XCTAssertFalse(vgHasLocalEditOriginal(id: id, accountId: StateSyncFixture.userPeerId(825712)))
        _ = fixture.wait(vgRestoreLocalEdits(postbox: fixture.postbox, accountId: account, ids: [id]))
        XCTAssertEqual(fixture.message(id)?.timestamp, 1_700_000_000)
        XCTAssertEqual(fixture.message(id)?.text, "caption")
        XCTAssertFalse(vgHasLocalEditOriginal(id: id, accountId: account))
    }

    func testSingleMessageToAlbumThenRestore() throws {
        let first = image(21)
        let second = image(22)
        XCTAssertEqual(fixture.wait(vgReplaceLocalAlbum(postbox: fixture.postbox, accountId: account, ids: [id], media: [first, second])), true)
        let original = try XCTUnwrap(fixture.message(id))
        let localIds = fixture.transaction { [peer = self.peer] transaction in
            [transaction.getTopPeerMessageId(peerId: peer, namespace: Namespaces.Message.Local)].compactMap { $0 }
        }
        let extra = try XCTUnwrap(localIds?.first)
        let sibling = try XCTUnwrap(fixture.message(extra))
        XCTAssertNotNil(original.groupingKey)
        XCTAssertEqual(original.groupingKey, sibling.groupingKey)
        XCTAssertEqual(original.media.first?.id, first.id)
        XCTAssertEqual(sibling.media.first?.id, second.id)
        XCTAssertEqual(original.text, "caption")
        XCTAssertTrue(sibling.flags.intersection([.Sending, .Unsent]).isEmpty)
        XCTAssertEqual(fixture.wait(vgChangeLocalDate(postbox: fixture.postbox, accountId: account, ids: [id, extra], timestamp: 1_600_000_000)), true)
        XCTAssertEqual(fixture.message(extra)?.timestamp, 1_600_000_000)
        _ = fixture.wait(vgRestoreLocalEdits(postbox: fixture.postbox, accountId: account, ids: [id, extra]))
        XCTAssertNil(fixture.message(extra))
        XCTAssertNil(fixture.message(id)?.groupingKey)
        XCTAssertEqual(fixture.message(id)?.media.count, 0)
        XCTAssertEqual(fixture.message(id)?.timestamp, 1_700_000_000)
        XCTAssertFalse(vgHasLocalEditOriginal(id: extra, accountId: account))
    }

    func testStaleAndOversizedSelectionsDoNotPartiallyReplace() {
        let missing = MessageId(peerId: peer, namespace: Namespaces.Message.Cloud, id: 43)
        XCTAssertEqual(fixture.wait(vgReplaceLocalAlbum(postbox: fixture.postbox, accountId: account, ids: [id, missing], media: [image(1), image(2)])), false)
        XCTAssertEqual(fixture.wait(vgReplaceLocalAlbum(postbox: fixture.postbox, accountId: account, ids: [id], media: Array(repeating: image(3), count: 11))), false)
        XCTAssertEqual(fixture.message(id)?.media.count, 0)
        XCTAssertFalse(vgHasLocalEditOriginal(id: id, accountId: account))
    }
}
