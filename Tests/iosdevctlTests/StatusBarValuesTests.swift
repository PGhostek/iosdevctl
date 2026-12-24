import XCTest
@testable import iosdevctl

/// `status-bar override` must only hand simctl values it accepts. simctl's own
/// list (`xcrun simctl status_bar`) is case-sensitive: 'hide', 'wifi', '3g',
/// '4g', 'lte', 'lte-a', 'lte+', '5g', '5g+', '5g-uwb', '5g-uc' for
/// --dataNetwork and lowercase states for --batteryState. Anything else exits
/// 117 "Invalid dataNetwork: …" — which used to surface as STATUS_BAR_FAILED
/// for values our own help advertised (`--network none`, `edge`, `2g`, `gprs`)
/// and for mixed case (`WiFi`, `Charging`) that our validation let through.
final class StatusBarValuesTests: XCTestCase {

    func test_network_everySimctlValuePassesThrough() {
        for v in ["hide", "wifi", "3g", "4g", "lte", "lte-a", "lte+", "5g", "5g+", "5g-uwb", "5g-uc"] {
            XCTAssertEqual(StatusBarValues.dataNetwork(v), v, v)
        }
    }

    func test_network_none_mapsToHide() {
        // `--network none` is the documented "simulate no network" example.
        XCTAssertEqual(StatusBarValues.dataNetwork("none"), "hide")
    }

    func test_network_isLowercasedBeforeReachingSimctl() {
        XCTAssertEqual(StatusBarValues.dataNetwork("WiFi"), "wifi")
        XCTAssertEqual(StatusBarValues.dataNetwork("LTE"), "lte")
        XCTAssertEqual(StatusBarValues.dataNetwork("None"), "hide")
    }

    func test_network_valuesSimctlRejects_areRejected() {
        for v in ["2g", "edge", "gprs", "5G-mmwave", ""] {
            XCTAssertNil(StatusBarValues.dataNetwork(v), v)
        }
    }

    func test_batteryState_isLowercased() {
        XCTAssertEqual(StatusBarValues.batteryState("Charging"), "charging")
        XCTAssertEqual(StatusBarValues.batteryState("charged"), "charged")
        XCTAssertEqual(StatusBarValues.batteryState("DISCHARGING"), "discharging")
        XCTAssertNil(StatusBarValues.batteryState("full"))
    }
}
