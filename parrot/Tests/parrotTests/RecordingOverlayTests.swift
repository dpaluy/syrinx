import AppKit
import XCTest
@testable import SyrinxClient

@MainActor
final class RecordingOverlayTests: XCTestCase {
    func testWaveStaysSmallInSilenceAndGrowsWithSpeech() {
        let silence = OverlayModel.waveLevel(rms: 0)
        let quietRoom = OverlayModel.waveLevel(rms: 0.002)
        let speech = OverlayModel.waveLevel(rms: 0.05)
        let loud = OverlayModel.waveLevel(rms: 1)

        XCTAssertEqual(silence, OverlayModel.quietLevel)
        XCTAssertEqual(quietRoom, OverlayModel.quietLevel)
        XCTAssertGreaterThan(speech, 0.5)
        XCTAssertEqual(loud, 0.95, accuracy: 0.001)
    }

    func testPillKeepsItsContentWhileFadingOut() {
        let model = OverlayModel()

        model.show(.transcribing)
        model.show(.hidden)

        XCTAssertEqual(model.state, .hidden)
        XCTAssertEqual(model.content, .transcribing)
    }

    func testShowingAgainCancelsPendingHide() async {
        _ = NSApplication.shared
        let overlay = RecordingOverlay()

        overlay.show(.recording)
        overlay.hide()
        overlay.show(.recording)

        try? await Task.sleep(for: .milliseconds(250))
        XCTAssertTrue(overlay.isVisibleForTesting)

        overlay.hideImmediatelyForTesting()
    }
}
