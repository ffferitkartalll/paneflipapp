import notify
import XCTest

final class DockPayloadArrivalsTests: XCTestCase {
    /// The window's number travels in the notification's state: without the sender's registration the Dock hears 0.
    func testAWindowTakenReachesTheDockWithItsNumber() {
        var token: Int32 = 0, state: UInt64 = 0
        notify_register_check("dev.paneflip.dockPayload.hold", &token)
        defer { notify_cancel(token) }
        let arrivals = DockPayloadArrivals(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))

        arrivals.take(1)   // no such window: a Dock that hears it does nothing

        XCTAssertEqual(notify_get_state(token, &state), UInt32(NOTIFY_STATUS_OK))
        XCTAssertEqual(state, 1)
    }
}
