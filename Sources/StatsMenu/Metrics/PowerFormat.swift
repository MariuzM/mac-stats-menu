import Foundation

enum PowerFormat {
    static func watts(_ value: Double) -> String {
        String(format: "%.1f W", value)
    }

    static func batteryStatus(_ watts: Double) -> String {
        guard abs(watts) >= 0.1 else { return "Battery idle" }
        return watts > 0
            ? "Charging \(PowerFormat.watts(abs(watts)))"
            : "Draining \(PowerFormat.watts(abs(watts)))"
    }

    static func barValue(_ value: Double) -> Double {
        min(100, max(0, value))
    }
}