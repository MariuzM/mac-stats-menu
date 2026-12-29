import Foundation

struct CopilotUsageLimits {
    let plan: String?
    let usedCredits: Double
    let totalCredits: Double
    let remainingCredits: Double
    let resetsAt: Date?
}

final class CopilotUsageMonitor {
    static let shared = CopilotUsageMonitor()

    static let minimumRefreshInterval: TimeInterval = 300

    private(set) var cached: CopilotUsageLimits?
    private var lastFetchTime: TimeInterval = -.infinity
    private var fetchInFlight = false
    private var waiting: [(CopilotUsageLimits?) -> Void] = []
    private let queue = DispatchQueue(label: "StatsMenu.copilot-usage", qos: .userInitiated)
    private let state = DispatchQueue(label: "StatsMenu.copilot-usage.state")

    var isCacheFresh: Bool {
        state.sync {
            cached != nil
                && ProcessInfo.processInfo.systemUptime - lastFetchTime < Self.minimumRefreshInterval
        }
    }

    private var ghPath: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/gh",
            "/opt/homebrew/bin/gh",
            "/usr/local/bin/gh",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private enum Action {
        case serveCache(CopilotUsageLimits?)
        case joinInFlight
        case run
    }

    func fetch(completion: @escaping (CopilotUsageLimits?) -> Void) {
        let action: Action = state.sync {
            let now = ProcessInfo.processInfo.systemUptime
            if let cached, now - lastFetchTime < Self.minimumRefreshInterval {
                return .serveCache(cached)
            }
            waiting.append(completion)
            guard !fetchInFlight else { return .joinInFlight }
            fetchInFlight = true
            return .run
        }

        switch action {
        case .serveCache(let limits):
            completion(limits)
        case .joinInFlight:
            break
        case .run:
            queue.async { [weak self] in
                guard let self else { return }
                let limits = self.runUsageCommand()
                let (handlers, result) = self.state.sync {
                    () -> ([(CopilotUsageLimits?) -> Void], CopilotUsageLimits?) in
                    if let limits {
                        self.cached = limits
                        self.lastFetchTime = ProcessInfo.processInfo.systemUptime
                    }
                    self.fetchInFlight = false
                    let pending = self.waiting
                    self.waiting.removeAll()
                    return (pending, limits ?? self.cached)
                }
                handlers.forEach { $0(result) }
            }
        }
    }

    private func runUsageCommand() -> CopilotUsageLimits? {
        guard let path = ghPath else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["api", "/copilot_internal/user"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let kill = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: kill)
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        kill.cancel()

        guard process.terminationStatus == 0 else { return nil }
        return Self.parse(data)
    }

    static func parse(_ data: Data) -> CopilotUsageLimits? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let snapshots = object["quota_snapshots"] as? [String: Any],
            let premium = snapshots["premium_interactions"] as? [String: Any],
            (premium["unlimited"] as? Bool) != true,
            let total = (premium["entitlement"] as? NSNumber)?.doubleValue,
            total > 0,
            let used = (premium["credits_used"] as? NSNumber)?.doubleValue
        else { return nil }

        let remaining =
            (premium["remaining"] as? NSNumber)?.doubleValue ?? max(0, total - used)
        let resetsAt = (object["quota_reset_date"] as? String).flatMap(resetDate)
        return CopilotUsageLimits(
            plan: object["copilot_plan"] as? String,
            usedCredits: used,
            totalCredits: total,
            remainingCredits: remaining,
            resetsAt: resetsAt)
    }

    private static func resetDate(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: string)
    }
}
