import XCTest
import UIKit
@testable import ItemListUI

final class VGRowHelpTapTests: XCTestCase {
    func testCompactRowInstallsOneTapAndOneHoldOnlyForHelp() {
        let row = UIView()
        let accessibility = UIView()
        let binding = VGRowHelpTap()
        binding.update(view: row, area: accessibility, key: "Themes", primary: {}, help: nil, accessibilityName: "Expand")
        XCTAssertTrue((row.gestureRecognizers ?? []).isEmpty)
        XCTAssertFalse(vgRowHasDescriptionGesture(row))
        binding.update(view: row, area: accessibility, key: "Themes", primary: {}, help: {}, accessibilityName: "Expand")
        let original = row.gestureRecognizers ?? []
        XCTAssertEqual(original.compactMap { $0 as? UITapGestureRecognizer }.map(\.numberOfTapsRequired), [1])
        let hold = original.compactMap { $0 as? UILongPressGestureRecognizer }
        XCTAssertEqual(hold.count, 1)
        if let hold = hold.first {
            XCTAssertEqual(hold.minimumPressDuration, 0.42, accuracy: 0.001)
            XCTAssertEqual(hold.allowableMovement, 10.0, accuracy: 0.001)
            XCTAssertTrue(hold.cancelsTouchesInView)
        }
        XCTAssertTrue(vgRowHasDescriptionGesture(row))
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
        XCTAssertFalse(vgRowHasDescriptionGesture(row))
        XCTAssertNil(accessibility.accessibilityCustomActions)
    }

    func testFavoriteButtonIsVisibleOnlyWithExpandedHelpAndDoesNotActivateRow() {
        let row = UIView()
        let accessibility = UIView()
        let binding = VGRowHelpTap()
        var pinned = false
        var activations = 0
        var descriptions = 0
        let favorite = VGRowFavoriteAction(id: "theme", name: { pinned ? "Remove" : "Pin" }, isPinned: { pinned }, toggle: { pinned.toggle() })
        let primary = { activations += 1 }
        let help = { descriptions += 1 }
        binding.update(view: row, area: accessibility, key: "theme", primary: primary, help: help, accessibilityName: "Expand", favorite: favorite)
        XCTAssertTrue(row.subviews.isEmpty)
        XCTAssertEqual(accessibility.accessibilityCustomActions?.map(\.name), ["Expand", "Pin"])
        binding.update(view: row, area: accessibility, key: "theme", primary: primary, help: help, accessibilityName: "Collapse", favorite: favorite, favoriteFrame: CGRect(x: 16, y: 90, width: 200, height: 44))
        let button = row.subviews.compactMap { $0 as? UIButton }.first
        XCTAssertEqual(button?.bounds.height, 44.0)
        button?.sendActions(for: .touchUpInside)
        XCTAssertTrue(pinned)
        XCTAssertEqual(accessibility.accessibilityCustomActions?.map(\.name), ["Collapse", "Remove"])
        XCTAssertEqual(activations, 0)
        XCTAssertEqual(descriptions, 0)
        binding.update(view: row, area: accessibility, key: "theme", primary: primary, help: help, accessibilityName: "Expand", favorite: favorite)
        XCTAssertTrue(row.subviews.isEmpty)
    }

    func testFeedbackForQuickTapReleaseAndRepeatedTap() {
        let feedback = VGRowPressedFeedback()
        var states: [Bool] = []
        var releases: [Bool] = []
        feedback.changed = { active, _, animate in
            states.append(active)
            if !active { releases.append(animate) }
        }
        feedback.begin(at: CGPoint(x: 22, y: 12))
        XCTAssertEqual(states, [true]) // Touch-down, not the hold threshold.
        feedback.finish(animated: true)
        feedback.finish(animated: false) // Recognizer reset cannot release twice.
        feedback.begin(at: CGPoint(x: 23, y: 13))
        feedback.finish(animated: true)
        XCTAssertEqual(states, [true, false, true, false])
        XCTAssertEqual(releases, [true, true])
        XCTAssertNil(feedback.origin)
    }

    func testScrollAndHoldClearFeedbackOnce() {
        let feedback = VGRowPressedFeedback()
        var states: [Bool] = []
        var releases: [Bool] = []
        feedback.changed = { active, _, animate in
            states.append(active)
            if !active { releases.append(animate) }
        }
        feedback.begin(at: .zero)
        feedback.move(to: CGPoint(x: 3, y: 4), allowableMovement: 10)
        XCTAssertEqual(states, [true])
        feedback.move(to: CGPoint(x: 8, y: 8), allowableMovement: 10)
        feedback.finish(animated: true) // Finger-up after scroll.
        XCTAssertEqual(states, [true, false])
        XCTAssertEqual(releases, [false])
        feedback.begin(at: .zero)
        feedback.finish(animated: true) // Hold reaches .began.
        feedback.finish(animated: true) // Subsequent finger-up.
        feedback.begin(at: .zero)
        feedback.finish(animated: false) // Cancellation/reuse.
        XCTAssertEqual(states, [true, false, true, false, true, false])
        XCTAssertEqual(releases, [false, true, false])
        XCTAssertNil(feedback.origin)
    }
}
