import XCTest
@testable import MusicNotch

final class MenuBarFitTests: XCTestCase {
    func testStaysCentredAndFullWidthWhenThereIsRoom() {
        let f = NotchWindowController.fit(center: 720, notchWidth: 170, extra: 84, limit: 1000)
        XCTAssertEqual(f.center, 720); XCTAssertEqual(f.notchWidth, 170)
    }

    func testNarrowsTheMiddleBeforeMoving() {
        // Full width needs 720 + (170 + 84) / 2 = 847; the icons start at 836.
        let f = NotchWindowController.fit(center: 720, notchWidth: 170, extra: 84, limit: 830)
        XCTAssertEqual(f.center, 720); XCTAssertEqual(f.notchWidth, 136)
        XCTAssertLessThanOrEqual(f.center + (f.notchWidth + 84) / 2, 830)
    }

    func testStepsLeftOnlyWhenIconsReachPastTheMiddle() {
        // This MacBook Air: icons start at 682, left of the screen's middle (720).
        let f = NotchWindowController.fit(center: 720, notchWidth: 170, extra: 84, limit: 676)
        XCTAssertEqual(f.notchWidth, 0)
        XCTAssertEqual(f.center + 84 / 2, 676)  // right edge just left of the icons, no further
    }
}
