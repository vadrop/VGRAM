import XCTest
@testable import Postbox

final class VGRAMChangeCounterStorageTests: XCTestCase {
    func test4113RawMessageIdsAndIndicesRoundTrip() throws {
        let a = MessageId(peerId: PeerId(Int64(123)), namespace: 0, id: 41)
        let b = MessageId(peerId: a.peerId, namespace: 0, id: 42)
        let ids = [a, b]
        let indices = [MessageIndex(id: a, timestamp: 100), MessageIndex(id: b, timestamp: 101)]
        let oldEdits = try XCTUnwrap(PreferencesEntry(ids))
        let oldDeletes = try XCTUnwrap(PreferencesEntry(indices))
        XCTAssertEqual(oldEdits.getObjectArray([MessageId].self), ids)
        XCTAssertEqual(oldDeletes.getObjectArray([MessageIndex].self), indices)
        let remaining = try XCTUnwrap(PreferencesEntry(Array(indices.dropFirst())))
        XCTAssertEqual(remaining.getObjectArray([MessageIndex].self), [indices[1]])
    }
}
