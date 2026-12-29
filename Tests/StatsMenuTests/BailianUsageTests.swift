import XCTest
@testable import StatsMenu

final class BailianUsageTests: XCTestCase {
    private let sample = """
        {
          "Success": true,
          "Data": {
            "SubscriptionStartTime": 1788328800000,
            "SubscriptionEndTime": 1790920800000,
            "Items": [
              {
                "SeatType": "standard",
                "SeatRefreshTime": 1790920800000,
                "TotalSeats": 2,
                "AssignedSeats": 1,
                "SeatCredits": 100,
                "SeatRemainingCredits": 40
              }
            ]
          }
        }
        """

    func testParsesSubscriptionUsage() throws {
        let usage = try XCTUnwrap(BailianUsageMonitor.parse(Data(sample.utf8)))
        XCTAssertEqual(usage.startAt?.timeIntervalSince1970 ?? 0, 1_788_328_800, accuracy: 1)
        XCTAssertEqual(usage.endAt?.timeIntervalSince1970 ?? 0, 1_790_920_800, accuracy: 1)
        XCTAssertEqual(usage.items.count, 1)
        let item = try XCTUnwrap(usage.items.first)
        XCTAssertEqual(item.seatType, "standard")
        XCTAssertEqual(item.totalSeats, 2)
        XCTAssertEqual(item.assignedSeats, 1)
        XCTAssertEqual(item.seatCredits, 100, accuracy: 0.0001)
        XCTAssertEqual(item.remainingCredits, 40, accuracy: 0.0001)
        XCTAssertEqual(item.refreshAt?.timeIntervalSince1970 ?? 0, 1_790_920_800, accuracy: 1)
    }

    func testRejectsUnsuccessfulOrInvalidResponse() {
        XCTAssertNil(BailianUsageMonitor.parse(Data("{\"Success\": false}".utf8)))
        XCTAssertNil(BailianUsageMonitor.parse(Data("{}".utf8)))
        XCTAssertNil(BailianUsageMonitor.parse(Data("not json".utf8)))
    }

    func testSignsRequestForSubscriptionStats() throws {
        let credentials = BailianCredentials(
            accessKeyId: "LTAI5tTestAccessKeyId", accessKeySecret: "TestSecretForUnitTests")
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-01-01T00:00:00Z"))
        let request = try XCTUnwrap(
            BailianUsageMonitor.makeRequest(
                credentials: credentials,
                date: date,
                nonce: "0123456789abcdef0123456789abcdef"))
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://modelstudio.cn-beijing.aliyuncs.com/tokenplan/subscription/stats")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-acs-action"), "GetSubscriptionStats")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-acs-version"), "2026-02-10")
        let expected =
            "ACS3-HMAC-SHA256 Credential=LTAI5tTestAccessKeyId,SignedHeaders=host;x-acs-action;x-acs-content-sha256;x-acs-date;x-acs-signature-nonce;x-acs-version,Signature=c0edaa2e9f37cc1e3da5fbc00078fc80af18be3393b9fb1c63d67cb779fea3cd"
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), expected)
    }
}
