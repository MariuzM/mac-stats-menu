import XCTest
@testable import StatsMenu

final class CopilotUsageTests: XCTestCase {
    private let sample = """
        {
          "copilot_plan": "individual_pro",
          "quota_reset_date": "2027-01-01",
          "quota_snapshots": {
            "chat": {"unlimited": true},
            "premium_interactions": {
              "entitlement": 7000,
              "credits_used": 2104.64881,
              "remaining": 4895.35119,
              "percent_remaining": 69.9,
              "unlimited": false
            }
          }
        }
        """

    func testParsesCreditQuota() throws {
        let limits = try XCTUnwrap(CopilotUsageMonitor.parse(Data(sample.utf8)))
        XCTAssertEqual(limits.plan, "individual_pro")
        XCTAssertEqual(limits.usedCredits, 2104.64881, accuracy: 0.0001)
        XCTAssertEqual(limits.totalCredits, 7000, accuracy: 0.0001)
        XCTAssertEqual(limits.remainingCredits, 4895.35119, accuracy: 0.0001)
        let resetsAt = try XCTUnwrap(limits.resetsAt)
        XCTAssertEqual(resetsAt.timeIntervalSince1970, 1_798_761_600, accuracy: 1)
    }

    func testFallsBackToDerivedRemaining() throws {
        let json = """
            {
              "copilot_plan": "individual_pro",
              "quota_snapshots": {
                "premium_interactions": {"entitlement": 1000, "credits_used": 250, "unlimited": false}
              }
            }
            """
        let limits = try XCTUnwrap(CopilotUsageMonitor.parse(Data(json.utf8)))
        XCTAssertEqual(limits.remainingCredits, 750, accuracy: 0.0001)
        XCTAssertNil(limits.resetsAt)
    }

    func testRejectsUnlimitedOrMissingQuota() {
        let unlimited = """
            {"quota_snapshots": {"premium_interactions": {"unlimited": true, "entitlement": 0}}}
            """
        XCTAssertNil(CopilotUsageMonitor.parse(Data(unlimited.utf8)))
        XCTAssertNil(CopilotUsageMonitor.parse(Data("{}".utf8)))
        XCTAssertNil(CopilotUsageMonitor.parse(Data("not json".utf8)))
    }
}
