import CryptoKit
import Foundation
import Security

struct BailianSeatUsage {
    let seatType: String
    let refreshAt: Date?
    let totalSeats: Int
    let assignedSeats: Int
    let seatCredits: Double
    let remainingCredits: Double
}

struct BailianSubscriptionUsage {
    let startAt: Date?
    let endAt: Date?
    let items: [BailianSeatUsage]
}

struct BailianCredentials {
    static let service = "com.mariuzm.statsmenu.bailian"
    private static let keyIdAccount = "accessKeyId"
    private static let secretAccount = "accessKeySecret"

    let accessKeyId: String
    let accessKeySecret: String

    static func load() -> BailianCredentials? {
        guard let id = read(account: keyIdAccount), let secret = read(account: secretAccount),
            !id.isEmpty, !secret.isEmpty
        else { return nil }
        return BailianCredentials(accessKeyId: id, accessKeySecret: secret)
    }

    @discardableResult
    static func save(accessKeyId: String, accessKeySecret: String) -> Bool {
        let id = accessKeyId.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = accessKeySecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !secret.isEmpty else { return false }
        return write(account: keyIdAccount, value: id) && write(account: secretAccount, value: secret)
    }

    static func clear() {
        delete(account: keyIdAccount)
        delete(account: secretAccount)
    }

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func read(account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
            let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func write(account: String, value: String) -> Bool {
        let data = Data(value.utf8)
        let query = baseQuery(account: account)
        let update: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if updateStatus == errSecSuccess { return true }
        guard updateStatus == errSecItemNotFound else { return false }
        var add = query
        add[kSecValueData as String] = data
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private static func delete(account: String) {
        SecItemDelete(baseQuery(account: account) as CFDictionary)
    }
}

final class BailianUsageMonitor {
    static let shared = BailianUsageMonitor()

    static let minimumRefreshInterval: TimeInterval = 300
    static let endpoint = "https://modelstudio.cn-beijing.aliyuncs.com"
    private static let statsPath = "/tokenplan/subscription/stats"
    private static let apiAction = "GetSubscriptionStats"
    private static let apiVersion = "2026-02-10"

    private(set) var cached: BailianSubscriptionUsage?
    private var lastFetchTime: TimeInterval = -.infinity
    private var fetchInFlight = false
    private var waiting: [(BailianSubscriptionUsage?) -> Void] = []
    private let queue = DispatchQueue(label: "StatsMenu.bailian-usage", qos: .userInitiated)
    private let state = DispatchQueue(label: "StatsMenu.bailian-usage.state")

    var isCacheFresh: Bool {
        state.sync {
            cached != nil
                && ProcessInfo.processInfo.systemUptime - lastFetchTime < Self.minimumRefreshInterval
        }
    }

    func invalidate() {
        state.sync {
            cached = nil
            lastFetchTime = -.infinity
        }
    }

    private enum Action {
        case serveCache(BailianSubscriptionUsage?)
        case joinInFlight
        case run
    }

    func fetch(completion: @escaping (BailianSubscriptionUsage?) -> Void) {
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
        case .serveCache(let usage):
            completion(usage)
        case .joinInFlight:
            break
        case .run:
            queue.async { [weak self] in
                guard let self else { return }
                let usage = self.runRequest()
                let (handlers, result) = self.state.sync {
                    () -> ([(BailianSubscriptionUsage?) -> Void], BailianSubscriptionUsage?) in
                    if let usage {
                        self.cached = usage
                        self.lastFetchTime = ProcessInfo.processInfo.systemUptime
                    }
                    self.fetchInFlight = false
                    let pending = self.waiting
                    self.waiting.removeAll()
                    return (pending, usage ?? self.cached)
                }
                handlers.forEach { $0(result) }
            }
        }
    }

    private final class RequestResult: @unchecked Sendable {
        var data: Data?
        var statusCode: Int?
        var error: Error?
    }

    private func runRequest() -> BailianSubscriptionUsage? {
        guard let credentials = BailianCredentials.load(),
            let request = Self.makeRequest(credentials: credentials)
        else { return nil }

        let semaphore = DispatchSemaphore(value: 0)
        let result = RequestResult()
        URLSession.shared.dataTask(with: request) { data, response, error in
            result.data = data
            result.statusCode = (response as? HTTPURLResponse)?.statusCode
            result.error = error
            semaphore.signal()
        }.resume()

        guard semaphore.wait(timeout: .now() + 20) == .success else {
            NSLog("Bailian usage request timed out")
            return nil
        }
        if let error = result.error {
            NSLog("Bailian usage request failed: \(error.localizedDescription)")
            return nil
        }
        guard result.statusCode == 200, let data = result.data else {
            let body = result.data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            NSLog("Bailian usage returned HTTP \(result.statusCode ?? 0): \(body.prefix(300))")
            return nil
        }
        guard let usage = Self.parse(data) else {
            NSLog("Bailian usage response could not be parsed")
            return nil
        }
        return usage
    }

    static func makeRequest(
        credentials: BailianCredentials,
        date: Date = Date(),
        nonce: String = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    ) -> URLRequest? {
        guard let url = URL(string: endpoint + statsPath) else { return nil }
        let bodyHash = sha256Hex(Data())
        let signedValues: [String: String] = [
            "host": "modelstudio.cn-beijing.aliyuncs.com",
            "x-acs-action": apiAction,
            "x-acs-version": apiVersion,
            "x-acs-date": ISO8601DateFormatter().string(from: date),
            "x-acs-content-sha256": bodyHash,
            "x-acs-signature-nonce": nonce,
        ]
        let signedNames = signedValues.keys.sorted()
        let signedHeaders = signedNames.joined(separator: ";")
        let canonicalHeaders = signedNames.map { "\($0):\(signedValues[$0]!)\n" }.joined()
        let canonicalRequest = [
            "GET", statsPath, "", canonicalHeaders, signedHeaders, bodyHash,
        ].joined(separator: "\n")
        let stringToSign = "ACS3-HMAC-SHA256\n" + sha256Hex(Data(canonicalRequest.utf8))
        let key = SymmetricKey(data: Data(credentials.accessKeySecret.utf8))
        let signature = hexString(
            HMAC<SHA256>.authenticationCode(for: Data(stringToSign.utf8), using: key))
        let authorization =
            "ACS3-HMAC-SHA256 Credential=\(credentials.accessKeyId),SignedHeaders=\(signedHeaders),Signature=\(signature)"

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        for (name, value) in signedValues where name != "host" {
            request.setValue(value, forHTTPHeaderField: name)
        }
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        return request
    }

    static func parse(_ data: Data) -> BailianSubscriptionUsage? {
        let decoder = JSONDecoder()
        guard let response = try? decoder.decode(APIResponse.self, from: data),
            response.success != false,
            let payload = response.data
        else { return nil }

        let items = (payload.items ?? []).map { item in
            BailianSeatUsage(
                seatType: item.seatType,
                refreshAt: date(milliseconds: item.seatRefreshTime),
                totalSeats: item.totalSeats ?? 0,
                assignedSeats: item.assignedSeats ?? 0,
                seatCredits: item.seatCredits ?? 0,
                remainingCredits: item.seatRemainingCredits ?? 0)
        }
        return BailianSubscriptionUsage(
            startAt: date(milliseconds: payload.subscriptionStartTime),
            endAt: date(milliseconds: payload.subscriptionEndTime),
            items: items)
    }

    private static func date(milliseconds: Int64?) -> Date? {
        milliseconds.map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }

    private static func hexString(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func sha256Hex(_ data: Data) -> String {
        hexString(SHA256.hash(data: data))
    }

    private struct APIResponse: Decodable {
        struct Payload: Decodable {
            struct Item: Decodable {
                let seatType: String
                let seatRefreshTime: Int64?
                let totalSeats: Int?
                let assignedSeats: Int?
                let seatCredits: Double?
                let seatRemainingCredits: Double?

                enum CodingKeys: String, CodingKey {
                    case seatType = "SeatType"
                    case seatRefreshTime = "SeatRefreshTime"
                    case totalSeats = "TotalSeats"
                    case assignedSeats = "AssignedSeats"
                    case seatCredits = "SeatCredits"
                    case seatRemainingCredits = "SeatRemainingCredits"
                }
            }

            let subscriptionStartTime: Int64?
            let subscriptionEndTime: Int64?
            let items: [Item]?

            enum CodingKeys: String, CodingKey {
                case subscriptionStartTime = "SubscriptionStartTime"
                case subscriptionEndTime = "SubscriptionEndTime"
                case items = "Items"
            }
        }

        let success: Bool?
        let code: String?
        let message: String?
        let data: Payload?

        enum CodingKeys: String, CodingKey {
            case success = "Success"
            case code = "Code"
            case message = "Message"
            case data = "Data"
        }
    }
}
