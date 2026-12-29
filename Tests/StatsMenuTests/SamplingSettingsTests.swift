import XCTest
@testable import StatsMenu

final class SamplingSettingsTests: XCTestCase {
    override func tearDown() {
        SamplingSettings.restoreDefaults()
        super.tearDown()
    }

    func testUpdatePersistsPowerInterval() {
        SamplingSettings.update(menuBar: 5, panel: 2, gpu: 10, disk: 30, power: 30)
        XCTAssertEqual(SamplingSettings.backgroundPowerInterval, 30)
    }

    func testRestoreDefaultsResetsPowerInterval() {
        SamplingSettings.update(menuBar: 30, panel: 10, gpu: 60, disk: 120, power: 60)
        SamplingSettings.restoreDefaults()
        XCTAssertEqual(SamplingSettings.backgroundPowerInterval, 10)
    }

    func testMissingPowerKeyFallsBackToTen() {
        UserDefaults.standard.removeObject(forKey: "sampling.backgroundPowerInterval")
        XCTAssertEqual(SamplingSettings.backgroundPowerInterval, 10)
    }
}