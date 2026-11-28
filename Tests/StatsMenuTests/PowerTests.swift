import XCTest
@testable import StatsMenu

final class PowerTests: XCTestCase {
    func testParsesChargingTelemetry() {
        let sample = PowerMonitor.parse(
            telemetry: ["SystemLoad": 8305, "SystemPowerIn": 16498, "BatteryPower": 8193],
            externalConnected: true)
        XCTAssertTrue(sample.available)
        XCTAssertEqual(sample.systemLoadW, 8.305, accuracy: 0.0001)
        XCTAssertEqual(sample.systemPowerInW, 16.498, accuracy: 0.0001)
        XCTAssertEqual(sample.batteryPowerW, 8.193, accuracy: 0.0001)
        XCTAssertTrue(sample.externalConnected)
    }

    func testParsesDischargeWithoutInputPower() {
        let sample = PowerMonitor.parse(
            telemetry: ["SystemLoad": 9000, "BatteryPower": -8200],
            externalConnected: false)
        XCTAssertTrue(sample.available)
        XCTAssertEqual(sample.systemPowerInW, 0)
        XCTAssertEqual(sample.batteryPowerW, -8.2, accuracy: 0.0001)
    }

    func testUnavailableWithoutSystemLoad() {
        let sample = PowerMonitor.parse(
            telemetry: ["BatteryPower": 100], externalConnected: false)
        XCTAssertFalse(sample.available)
        XCTAssertEqual(sample, .unavailable)
    }

    func testWattsFormattingKeepsRealValueAbove100W() {
        XCTAssertEqual(PowerFormat.watts(123.44), "123.4 W")
        XCTAssertEqual(PowerFormat.watts(8.81), "8.8 W")
    }

    func testBatteryStatusUsesDirectionVerbs() {
        XCTAssertEqual(PowerFormat.batteryStatus(7.69), "Charging 7.7 W")
        XCTAssertEqual(PowerFormat.batteryStatus(-8.2), "Draining 8.2 W")
    }

    func testBatteryStatusTreatsNearZeroAsIdle() {
        XCTAssertEqual(PowerFormat.batteryStatus(0), "Battery idle")
        XCTAssertEqual(PowerFormat.batteryStatus(0.05), "Battery idle")
        XCTAssertEqual(PowerFormat.batteryStatus(-0.05), "Battery idle")
        XCTAssertEqual(PowerFormat.batteryStatus(0.1), "Charging 0.1 W")
        XCTAssertEqual(PowerFormat.batteryStatus(-0.1), "Draining 0.1 W")
    }

    func testBarValueClampsTo0To100() {
        XCTAssertEqual(PowerFormat.barValue(123.4), 100)
        XCTAssertEqual(PowerFormat.barValue(-1), 0)
        XCTAssertEqual(PowerFormat.barValue(8.8), 8.8, accuracy: 0.0001)
    }

    func testLiveSampleFromAppleSmartBattery() throws {
        let sample = PowerMonitor().sample()
        try XCTSkipUnless(sample.available, "AppleSmartBattery telemetry unavailable")
        print(
            "live power: load \(sample.systemLoadW) W, in \(sample.systemPowerInW) W, "
                + "battery \(sample.batteryPowerW) W, external \(sample.externalConnected)")
        XCTAssertGreaterThan(sample.systemLoadW, 0)
    }
}