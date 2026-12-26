import XCTest
import UIKit
@testable import ItemListUI

final class VGRowHelpTapTests: XCTestCase {
    func testCompactRowInstallsOneExclusivePairOnlyForHelp() {
        let row = UIView()
        let accessibility = UIView()
        let binding = VGRowHelpTap()
        binding.update(view: row, area: accessibility, key: "Themes", primary: {}, help: nil, accessibilityName: "Expand")
        XCTAssertTrue((row.gestureRecognizers ?? []).isEmpty)
        binding.update(view: row, area: accessibility, key: "Themes", primary: {}, help: {}, accessibilityName: "Expand")
        let original = row.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer } ?? []
        XCTAssertEqual(original.map { $0.numberOfTapsRequired }.sorted(), [1, 2])
        XCTAssertEqual(accessibility.accessibilityCustomActions?.map { $0.name }, ["Expand"])
        binding.update(view: row, area: accessibility, key: "Themes", primary: {}, help: {}, accessibilityName: "Collapse")
        XCTAssertEqual(row.gestureRecognizers?.count, 2)
        XCTAssertTrue(original.allSatisfy { $0.view === row })
        XCTAssertEqual(accessibility.accessibilityCustomActions?.map { $0.name }, ["Collapse"])
        binding.update(view: row, area: accessibility, key: "Font", primary: {}, help: {}, accessibilityName: "Expand")
        XCTAssertTrue(original.allSatisfy { $0.view == nil })
        XCTAssertEqual(row.gestureRecognizers?.count, 2)
        binding.update(view: row, area: accessibility, key: "Font", primary: {}, help: nil, accessibilityName: "")
        XCTAssertTrue((row.gestureRecognizers ?? []).isEmpty)
        XCTAssertNil(accessibility.accessibilityCustomActions)
    }
}
