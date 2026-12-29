import Foundation
import IOKit

struct TemperatureSample: Equatable {
    var cpuCelsius: Double?
    var gpuCelsius: Double?

    static let unavailable = TemperatureSample(cpuCelsius: nil, gpuCelsius: nil)
}

final class TemperatureMonitor {
    private var connection: io_connect_t = 0
    private var cpuKeys: [UInt32] = []
    private var gpuKeys: [UInt32] = []
    private var keyInfoCache: [UInt32: SMCKeyInfoData] = [:]

    private static let readKeyCommand: UInt8 = 5
    private static let keyByIndexCommand: UInt8 = 8
    private static let keyInfoCommand: UInt8 = 9
    private static let smcSelector: UInt32 = 2
    private static let floatType = fourCC("flt ")

    init() {
        guard open() else { return }
        discoverSensors()
    }

    deinit {
        if connection != 0 {
            IOServiceClose(connection)
        }
    }

    func sample() -> TemperatureSample {
        guard connection != 0 else { return .unavailable }
        let cpu = Self.average(cpuKeys.compactMap { readFloat(key: $0) })
        let gpu = Self.average(gpuKeys.compactMap { readFloat(key: $0) })
        return TemperatureSample(cpuCelsius: cpu, gpuCelsius: gpu)
    }

    static func isCPUTemperatureKey(_ name: String) -> Bool {
        guard name.count == 4 else { return false }
        if name.hasPrefix("Tp") || name.hasPrefix("Te") { return true }
        return name.hasPrefix("Ts") && !name.hasSuffix("P")
    }

    static func isGPUTemperatureKey(_ name: String) -> Bool {
        name.count == 4 && name.hasPrefix("Tg")
    }

    static func average(_ values: [Double]) -> Double? {
        let valid = values.filter { $0 > 10 && $0 <= 150 }
        guard !valid.isEmpty else { return nil }
        return valid.reduce(0, +) / Double(valid.count)
    }

    private func open() -> Bool {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching("AppleSMC"), &iterator) == KERN_SUCCESS
        else { return false }
        defer { IOObjectRelease(iterator) }

        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            var nameBuffer = [CChar](repeating: 0, count: 128)
            if IORegistryEntryGetName(entry, &nameBuffer) == KERN_SUCCESS,
                String(cString: nameBuffer) == "AppleSMCKeysEndpoint"
            {
                var conn: io_connect_t = 0
                if IOServiceOpen(entry, mach_task_self_, 0, &conn) == KERN_SUCCESS {
                    connection = conn
                    IOObjectRelease(entry)
                    return true
                }
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return false
    }

    private func discoverSensors() {
        guard let count = keyCount(), count > 0 else { return }
        for index in 0..<count {
            guard let name = keyName(at: index) else { continue }
            let key = Self.fourCC(name)
            if Self.isCPUTemperatureKey(name) {
                if readFloat(key: key) != nil {
                    cpuKeys.append(key)
                }
            } else if Self.isGPUTemperatureKey(name) {
                if readFloat(key: key) != nil {
                    gpuKeys.append(key)
                }
            }
        }
    }

    private func keyCount() -> Int? {
        let key = Self.fourCC("#KEY")
        guard let info = keyInfo(for: key) else { return nil }
        var input = SMCKeyData()
        input.data8 = Self.readKeyCommand
        input.key = key
        input.keyInfo = info
        guard let output = call(input) else { return nil }
        return Int(UInt32(bigEndian: output.bytes.word0))
    }

    private func keyName(at index: Int) -> String? {
        var input = SMCKeyData()
        input.data8 = Self.keyByIndexCommand
        input.data32 = UInt32(index)
        guard let output = call(input) else { return nil }
        return Self.string(fromFourCC: output.key)
    }

    private func keyInfo(for key: UInt32) -> SMCKeyInfoData? {
        if let cached = keyInfoCache[key] { return cached }
        var input = SMCKeyData()
        input.data8 = Self.keyInfoCommand
        input.key = key
        guard let output = call(input) else { return nil }
        keyInfoCache[key] = output.keyInfo
        return output.keyInfo
    }

    private func readFloat(key: UInt32) -> Double? {
        guard let info = keyInfo(for: key), info.dataSize == 4, info.dataType == Self.floatType
        else { return nil }
        var input = SMCKeyData()
        input.data8 = Self.readKeyCommand
        input.key = key
        input.keyInfo = info
        guard let output = call(input) else { return nil }
        return Double(Float(bitPattern: output.bytes.word0))
    }

    private func call(_ input: SMCKeyData) -> SMCKeyData? {
        var input = input
        var output = SMCKeyData()
        var outputSize = MemoryLayout<SMCKeyData>.size
        let result = withUnsafePointer(to: &input) { inputPointer in
            withUnsafeMutablePointer(to: &output) { outputPointer in
                IOConnectCallStructMethod(
                    connection,
                    Self.smcSelector,
                    UnsafeRawPointer(inputPointer),
                    MemoryLayout<SMCKeyData>.size,
                    UnsafeMutableRawPointer(outputPointer),
                    &outputSize)
            }
        }
        guard result == KERN_SUCCESS, output.result == 0 else { return nil }
        return output
    }

    private static func fourCC(_ string: String) -> UInt32 {
        string.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private static func string(fromFourCC value: UInt32) -> String? {
        let bytes = [
            UInt8((value >> 24) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8(value & 0xff),
        ]
        return String(bytes: bytes, encoding: .ascii)
    }
}

private struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

private struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

private struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
    var padding0: UInt8 = 0
    var padding1: UInt8 = 0
    var padding2: UInt8 = 0
}

private struct SMCBytes {
    var word0: UInt32 = 0
    var word1: UInt32 = 0
    var word2: UInt32 = 0
    var word3: UInt32 = 0
    var word4: UInt32 = 0
    var word5: UInt32 = 0
    var word6: UInt32 = 0
    var word7: UInt32 = 0
}

private struct SMCKeyData {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes = SMCBytes()
}
