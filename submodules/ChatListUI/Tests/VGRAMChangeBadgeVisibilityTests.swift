import XCTest
import UIKit
@testable import ChatListUI

final class VGRAMChangeBadgeVisibilityTests: XCTestCase {
    @MainActor func testStalePlanCannotLeaveRestoredBadgeHidden() {
        let badge = ChatListBadgeNode()
        let content = ChatListBadgeContent.text(NSAttributedString(string: "1"))
        func plan(_ value: ChatListBadgeContent) -> () -> Void {
            let (_, apply) = badge.asyncLayout(reconcileLiveContent: true)(CGSize(width: 80, height: 30), 20, UIFont.systemFont(ofSize: 14), nil, value)
            return { apply(false, false) }
        }
        plan(content)()
        let pending = plan(content)
        plan(.none)()
        XCTAssertTrue(badge.isHidden)
        pending()
        XCTAssertFalse(badge.isHidden)
    }
}
