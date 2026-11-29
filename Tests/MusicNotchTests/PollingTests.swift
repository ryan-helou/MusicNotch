import XCTest
@testable import MusicNotch

final class PollingTests: XCTestCase {
    @MainActor func testPollsFastOnlyWhilePlaying() {
        XCTAssertEqual(NowPlayingModel.pollInterval(isPlaying: true, appRunning: true), 2)
        XCTAssertEqual(NowPlayingModel.pollInterval(isPlaying: false, appRunning: true), 30)
    }

    @MainActor func testNeverPollsWithNoMusicApp() {
        XCTAssertNil(NowPlayingModel.pollInterval(isPlaying: false, appRunning: false))
    }
}
