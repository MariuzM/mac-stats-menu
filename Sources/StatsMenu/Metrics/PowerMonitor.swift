import Foundation
import IOKit

struct PowerSample: Equatable {
    var available: Bool
    var systemLoadW: Double
    var systemPowerInW: Double
    var batteryPowerW: Double
    var externalConnected: Bool

    static let unavailable = PowerSample(
        available: false,
        systemLoadW: 0,
        systemPowerInW: 0,
        batteryPowerW: 0,
        externalConnected: false)
}

final class PowerMonitor {
    private var service: io_service_t = 0

    deinit {
        if service != 0 {
            IOObjectRelease(service)
        }
    }

    func sample() -> PowerSample {
        guard let service = batteryService() else { return .unavailable }

        guard
            let telemetry = IORegistryEntryCreateCFProperty(
                service, "PowerTelemetryData" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? [String: Any]
        else { return .unavailable }

        let external = (
            IORegistryEntryCreateCFProperty(
                service, "ExternalConnected" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? NSNumber
        )?.boolValue ?? false

        return Self.parse(telemetry: telemetry, externalConnected: external)
    }

    private func batteryService() -> io_service_t? {
        if service != 0 {
            return service
        }
        let found = IOServiceGetMatchingService(
            kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard found != 0 else { return nil }
        service = found
        return found
    }

    static func parse(telemetry: [String: Any], externalConnected: Bool) -> PowerSample {
        func watts(_ key: String) -> Double? {
            (telemetry[key] as? NSNumber).map { $0.doubleValue / 1000 }
        }

        guard let load = watts("SystemLoad") else { return .unavailable }

        return PowerSample(
            available: true,
            systemLoadW: load,
            systemPowerInW: watts("SystemPowerIn") ?? 0,
            batteryPowerW: watts("BatteryPower") ?? 0,
            externalConnected: externalConnected)
    }
}