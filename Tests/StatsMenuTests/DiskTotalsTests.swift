import Foundation
import XCTest
@testable import StatsMenu

final class ByteFormatTotalTests: XCTestCase {
    func testTotalKeepsBytesUnderOneKilobyte() {
        XCTAssertEqual(ByteFormat.total(0), "0 B")
        XCTAssertEqual(ByteFormat.total(1023), "1023 B")
    }

    func testTotalSwitchesToKilobytesAt1024() {
        XCTAssertEqual(ByteFormat.total(1024), "1.0 KB")
        XCTAssertEqual(ByteFormat.total(1536), "1.5 KB")
    }

    func testTotalFormatsGigabytesAndTerabytes() {
        XCTAssertEqual(ByteFormat.total(1_073_741_824), "1.0 GB")
        XCTAssertEqual(ByteFormat.total(536_870_912_000), "500.0 GB")
        XCTAssertEqual(ByteFormat.total(1_099_511_627_776), "1.0 TB")
        XCTAssertEqual(ByteFormat.total(1_649_267_441_664), "1.5 TB")
    }
}

final class DiskTotalsTests: XCTestCase {
    func testTotalsSumsAllServices() {
        let totals = DiskMonitor.totals(from: [
            ["Bytes (Read)": NSNumber(value: 100), "Bytes (Write)": NSNumber(value: 200)],
            ["Bytes (Read)": NSNumber(value: 300), "Bytes (Write)": NSNumber(value: 400)],
        ])
        XCTAssertEqual(totals.read, 400)
        XCTAssertEqual(totals.write, 600)
    }

    func testTotalsTreatMissingKeysAsZero() {
        let totals = DiskMonitor.totals(from: [["Bytes (Read)": NSNumber(value: 512)], [:]])
        XCTAssertEqual(totals.read, 512)
        XCTAssertEqual(totals.write, 0)
    }

    func testTotalsReturnsZeroWithoutStatistics() {
        let totals = DiskMonitor.totals(from: [])
        XCTAssertEqual(totals.read, 0)
        XCTAssertEqual(totals.write, 0)
    }

    func testLiveTotalsAreReachable() throws {
        let totals = DiskMonitor().totals()
        try XCTSkipUnless(
            totals.read > 0 || totals.write > 0,
            "No IOBlockStorageDriver statistics available")
    }
}