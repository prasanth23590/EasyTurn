import XCTest
@testable import BccuKit

final class RemoteTests: XCTestCase {
    func testButtonsNeedTheActiveFlag() {
        XCTAssertEqual(RemoteControl.pressed([0xFF, 0b1001]), [.set, .up])
        XCTAssertEqual(RemoteControl.pressed([0x00, 0b1111]), [])
        XCTAssertEqual(RemoteControl.pressed([0xFF]), [])
    }

    /// What a 2026 390 Adventure X sent, with its times in seconds: mode on, every button, mode off.
    func testRealPresses() {
        let sent: [(Double, UInt8, UInt8, HandlebarButton?)] = [
            (0, 0x00, 0, nil),
            (1.95, 0xFF, 2, nil), (2.49, 0xFF, 0, nil),          // BACK held: mode on, not a press
            (10.62, 0xFF, 8, .up), (10.83, 0xFF, 0, nil), (11.49, 0xFF, 8, .up), (11.85, 0xFF, 0, nil),
            (13.80, 0xFF, 4, .down), (14.04, 0xFF, 0, nil),
            (16.35, 0xFF, 1, .set), (16.63, 0xFF, 0, nil),
            (18.84, 0xFF, 2, nil), (19.14, 0xFF, 0, .back),
            (21.39, 0xFF, 8, .up), (21.99, 0xFF, 0, nil),
            (33.21, 0xFF, 2, nil), (35.20, 0x00, 0, nil),        // BACK held: mode off
        ]
        var r = RemoteControl()
        for (time, active, mask, want) in sent { XCTAssertEqual(r.update([active, mask], at: time), want, "at \(time)") }
        XCTAssertFalse(r.isOn)
    }

    func testRepeatsAndLongBackAreNotPresses() {
        var r = RemoteControl()
        _ = r.update([0xFF, 0], at: 0)
        XCTAssertTrue(r.isOn)
        XCTAssertEqual(r.update([0xFF, 8], at: 1), .up)
        XCTAssertNil(r.update([0xFF, 8], at: 1.1), "a repeated value is the same press")
        _ = r.update([0xFF, 0], at: 2)
        XCTAssertNil(r.update([0xFF, 2], at: 3)); XCTAssertNil(r.update([0xFF, 0], at: 4))
    }
}
