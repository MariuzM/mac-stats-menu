import XCTest
@testable import StatsMenu

final class TemperatureTests: XCTestCase {
    func testClassifiesSMCTemperatureKeys() {
        XCTAssertTrue(TemperatureMonitor.isCPUTemperatureKey("Tp01"))
        XCTAssertTrue(TemperatureMonitor.isCPUTemperatureKey("Te05"))
        XCTAssertTrue(TemperatureMonitor.isCPUTemperatureKey("Ts0a"))
        XCTAssertFalse(TemperatureMonitor.isCPUTemperatureKey("Ts0P"))
        XCTAssertFalse(TemperatureMonitor.isCPUTemperatureKey("Tg0f"))
        XCTAssertFalse(TemperatureMonitor.isCPUTemperatureKey("TC0P"))

        XCTAssertTrue(TemperatureMonitor.isGPUTemperatureKey("Tg0f"))
        XCTAssertFalse(TemperatureMonitor.isGPUTemperatureKey("Tp01"))
        XCTAssertFalse(TemperatureMonitor.isGPUTemperatureKey("F0Ac"))
    }

    func testAverageFiltersInvalidReadings() {
        XCTAssertEqual(TemperatureMonitor.average([0, 2, 10, 41, -1, 151, 38]) ?? 0, 39.5, accuracy: 0.001)
        XCTAssertNil(TemperatureMonitor.average([]))
        XCTAssertNil(TemperatureMonitor.average([0, 5, 151, -20]))
    }

    func testLiveSample() {
        let monitor = TemperatureMonitor()
        let sample = monitor.sample()
        if let cpu = sample.cpuCelsius {
            XCTAssertGreaterThan(cpu, 10)
            XCTAssertLessThanOrEqual(cpu, 150)
        }
        if let gpu = sample.gpuCelsius {
            XCTAssertGreaterThan(gpu, 10)
            XCTAssertLessThanOrEqual(gpu, 150)
        }
        print("live temperature: cpu=\(String(describing: sample.cpuCelsius)) gpu=\(String(describing: sample.gpuCelsius))")
    }
}
