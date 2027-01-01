import XCTest
@testable import SettingsUI

/// The bubble-free mode's settings (the Bubble Mode switch, the New York text choice) are offered to everybody;
/// where they were not, one is still shown while it is in use, to turn it back.
final class BubbleFreeModeConfigurationTests: XCTestCase {
    func testEverybodyHasIt() {
        XCTAssertTrue(isBubbleFreeModeAvailable)
    }

    func testSettingsShowWhereAvailable() {
        XCTAssertTrue(showsBubbleFreeModeSetting(isBubbleFreeModeAvailable: true, isInUse: false))
        XCTAssertTrue(showsBubbleFreeModeSetting(isBubbleFreeModeAvailable: true, isInUse: true))
    }

    /// Bubbles already off, or New York already chosen: the setting stays, so that it can be turned back.
    func testSettingsHiddenElseUnlessInUse() {
        XCTAssertFalse(showsBubbleFreeModeSetting(isBubbleFreeModeAvailable: false, isInUse: false))
        XCTAssertTrue(showsBubbleFreeModeSetting(isBubbleFreeModeAvailable: false, isInUse: true))
    }
}
