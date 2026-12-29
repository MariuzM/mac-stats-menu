# Power Display Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show live system power (`SystemLoad`, `SystemPowerIn`, `BatteryPower`) in the StatsMenu panel and a menu-bar vertical bar driven by `SystemLoad` on a fixed 0–100 W scale.

**Architecture:** A new `PowerMonitor` reads `AppleSmartBattery`'s `PowerTelemetryData` through IOKit (no subprocess, no root). `StatsEngine` samples it on a slow cadence and keeps history. `StatusBarRenderer` adds a fourth bar; `PopoverViewController` adds one row. Values stay in real watts; only the bar and graph clamp to 100 W.

**Tech Stack:** Swift 5.9 / AppKit / IOKit, SwiftPM, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-23-power-display-design.md`

## Global Constraints

- No subprocesses (`ioreg`, `top`, `powermetrics` are forbidden at runtime).
- No root privileges; only public IOKit calls.
- Menu-bar bar and graph use fixed 0–100 W; text always shows the real value.
- Hidden automatically when `AppleSmartBattery` is unavailable.
- No new settings UI.
- Do not create git commits (the user did not ask for commits).

## Review Focus

- Battery discharging (`BatteryPower` negative) still displays correctly.
- A Mac without a battery must not show the row or bar.
- `SystemPowerIn` missing or 0 must not make the whole sample unavailable.
- Values above 100 W: bar/graph clamp, text stays real.
- IOKit lookup failure must degrade to `available = false`, never crash.

---

### Task 1: Power model, parsing, and formatting

**Files:**
- Create: `Sources/StatsMenu/Metrics/PowerMonitor.swift`
- Create: `Sources/StatsMenu/Metrics/PowerFormat.swift`
- Modify: `Package.swift`
- Create: `Tests/StatsMenuTests/PowerTests.swift`

**Interfaces:**
- Produces: `PowerSample` (`available: Bool`, `systemLoadW: Double`, `systemPowerInW: Double`, `batteryPowerW: Double`, `externalConnected: Bool`, `static let unavailable`), `PowerMonitor.sample() -> PowerSample`, `PowerMonitor.parse(telemetry: [String: Any], externalConnected: Bool) -> PowerSample`, `PowerFormat.watts(_:) -> String`, `PowerFormat.battery(_:) -> String`, `PowerFormat.barValue(_:) -> Double`.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
@testable import StatsMenu

final class PowerTests: XCTestCase {
    func testParsesChargingTelemetry() {
        let sample = PowerMonitor.parse(
            telemetry: ["SystemLoad": 8305, "SystemPowerIn": 16498, "BatteryPower": 8193],
            externalConnected: true)
        XCTAssertTrue(sample.available)
        XCTAssertEqual(sample.systemLoadW, 8.305, accuracy: 0.0001)
        XCTAssertEqual(sample.systemPowerInW, 16.498, accuracy: 0.0001)
        XCTAssertEqual(sample.batteryPowerW, 8.193, accuracy: 0.0001)
        XCTAssertTrue(sample.externalConnected)
    }

    func testParsesDischargeWithoutInputPower() {
        let sample = PowerMonitor.parse(
            telemetry: ["SystemLoad": 9000, "BatteryPower": -8200],
            externalConnected: false)
        XCTAssertTrue(sample.available)
        XCTAssertEqual(sample.systemPowerInW, 0)
        XCTAssertEqual(sample.batteryPowerW, -8.2, accuracy: 0.0001)
    }

    func testUnavailableWithoutSystemLoad() {
        let sample = PowerMonitor.parse(
            telemetry: ["BatteryPower": 100], externalConnected: false)
        XCTAssertFalse(sample.available)
        XCTAssertEqual(sample, .unavailable)
    }

    func testWattsFormattingKeepsRealValueAbove100W() {
        XCTAssertEqual(PowerFormat.watts(123.44), "123.4 W")
        XCTAssertEqual(PowerFormat.watts(8.81), "8.8 W")
    }

    func testBatteryFormattingShowsSign() {
        XCTAssertEqual(PowerFormat.battery(7.69), "+7.7 W")
        XCTAssertEqual(PowerFormat.battery(-8.2), "-8.2 W")
    }

    func testBarValueClampsTo0To100() {
        XCTAssertEqual(PowerFormat.barValue(123.4), 100)
        XCTAssertEqual(PowerFormat.barValue(-1), 0)
        XCTAssertEqual(PowerFormat.barValue(8.8), 8.8, accuracy: 0.0001)
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test`
Expected: build error because `PowerMonitor`, `PowerSample`, `PowerFormat` do not exist.

- [ ] **Step 3: Add the test target to `Package.swift`**

```swift
targets: [
    .executableTarget(
        name: "StatsMenu",
        path: "Sources/StatsMenu"
    ),
    .testTarget(
        name: "StatsMenuTests",
        dependencies: ["StatsMenu"],
        path: "Tests/StatsMenuTests"
    )
]
```

- [ ] **Step 4: Create `PowerFormat.swift`**

```swift
import Foundation

enum PowerFormat {
    static func watts(_ value: Double) -> String {
        String(format: "%.1f W", value)
    }

    static func battery(_ value: Double) -> String {
        String(format: value >= 0 ? "+%.1f W" : "%.1f W", value)
    }

    static func barValue(_ value: Double) -> Double {
        min(100, max(0, value))
    }
}
```

- [ ] **Step 5: Create `PowerMonitor.swift`**

Implement:
- `PowerSample` struct exactly as in Interfaces, `Equatable`.
- `PowerMonitor` caches an `io_service_t` for `AppleSmartBattery` via `IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))`.
- `sample()` reads `PowerTelemetryData` (CFDictionary) and `ExternalConnected` (Bool) with `IORegistryEntryCreateCFProperty`, then calls `parse`.
- `parse` converts `SystemLoad`/`SystemPowerIn`/`BatteryPower` from mW to W (`/1000`); returns `.unavailable` when `SystemLoad` is missing or the dictionary cannot be read.
- `deinit` releases the cached service.
- Use `import IOKit`.

- [ ] **Step 6: Run tests to verify they pass**

Run: `swift test`
Expected: all `PowerTests` pass.

---

### Task 2: Sample power in `StatsEngine`

**Files:**
- Modify: `Sources/StatsMenu/Metrics/StatsEngine.swift`

**Interfaces:**
- Consumes: `PowerMonitor.sample()`, `PowerSample`.
- Produces: `engine.power: PowerSample`, `engine.powerHistory: [Double]`.

- [ ] **Step 1: Add state**

Add near the other monitors:
```swift
private(set) var power: PowerSample = .unavailable
private(set) var powerHistory: [Double] = []
private let powerMonitor = PowerMonitor()
private var lastPowerSampleTime: TimeInterval = -.infinity
```

- [ ] **Step 2: Sample on the slow cadence**

Inside `sampleOnce()`, after the disk block:
```swift
var sampledPower = false
if isDetailed || now - lastPowerSampleTime >= max(5, SamplingSettings.backgroundGPUInterval) {
    power = powerMonitor.sample()
    lastPowerSampleTime = now
    sampledPower = true
}
```
After the existing `append` calls:
```swift
if sampledPower, power.available {
    append(&powerHistory, power.systemLoadW)
}
```

- [ ] **Step 3: Refresh immediately when the panel opens**

In `setDetailed(_:)`, next to the GPU/disk resets:
```swift
lastPowerSampleTime = -.infinity
```

- [ ] **Step 4: Verify build**

Run: `make app`
Expected: build succeeds.

---

### Task 3: Menu-bar power bar

**Files:**
- Modify: `Sources/StatsMenu/Views/StatusBarRenderer.swift`

**Interfaces:**
- Consumes: `engine.power`, `engine.powerHistory`, `PowerFormat.barValue`.

- [ ] **Step 1: Include the bar in the change signature**

Add a power segment so the status item redraws when power changes:
```swift
let powerBar = engine.power.available
    ? "\(fillPixels(PowerFormat.barValue(engine.power.systemLoadW)))"
    : "x"
return "\(bars)|\(powerBar)|\(rate(engine.network.downBytesPerSec))|..."
```

- [ ] **Step 2: Append the fourth bar**

In `image(for:)`, change the metrics array to a `var` and append:
```swift
if engine.power.available {
    metrics.append(
        Metric(value: PowerFormat.barValue(engine.power.systemLoadW), color: .systemYellow))
}
```

- [ ] **Step 3: Verify build**

Run: `make app`
Expected: build succeeds and the existing width math handles four bars automatically.

---

### Task 4: Panel Power row

**Files:**
- Modify: `Sources/StatsMenu/Views/PopoverViewController.swift`

**Interfaces:**
- Consumes: `engine.power`, `engine.powerHistory`, `PowerFormat.watts`, `PowerFormat.battery`.

- [ ] **Step 1: Add the row**

```swift
private let powerRow = MetricRow(title: "Power", color: .systemYellow)
```
Insert it into the vertical stack after `gpuRow`.

- [ ] **Step 2: Refresh it**

In `refresh()`:
```swift
powerRow.isHidden = !engine.power.available
if engine.power.available {
    let subtitle = engine.power.externalConnected
        ? "In \(PowerFormat.watts(engine.power.systemPowerInW)) · Battery \(PowerFormat.battery(engine.power.batteryPowerW))"
        : "On battery · Battery \(PowerFormat.battery(engine.power.batteryPowerW))"
    powerRow.update(
        value: PowerFormat.watts(engine.power.systemLoadW),
        subtitle: subtitle,
        history: engine.powerHistory)
}
```

- [ ] **Step 3: Verify build**

Run: `make app`
Expected: build succeeds.

---

### Task 5: Install and verify on the running system

**Files:** none.

- [ ] **Step 1: Run the test suite**

Run: `swift test`
Expected: all tests pass.

- [ ] **Step 2: Rebuild and reinstall**

Run:
```bash
pkill -x StatsMenu || true
make app
ditto build/StatsMenu.app /Applications/StatsMenu.app
open /Applications/StatsMenu.app
```

- [ ] **Step 3: Compare against IOKit**

Run:
```bash
ioreg -rn AppleSmartBattery | perl -ne 'if (/"PowerTelemetryData" = \{(.*)\}/) { for my $kv (split /,/, $1) { if ($kv =~ /"(SystemLoad|SystemPowerIn|BatteryPower)"=(-?\d+)/) { printf "%-14s %.2f W\n", $1, $2/1000 } } }'
```
Expected: panel Power row matches these values within one refresh interval.

- [ ] **Step 4: Confirm no subprocesses**

Run:
```bash
ps -axo pid,ppid,command | grep -E '[i]oreg|[p]owermetrics|[t]op -o' || echo none
```
Expected: `none`.

- [ ] **Step 5: Confirm footprint**

Run:
```bash
ps -axo pid,%cpu,rss,command | grep '[S]tatsMenu.app/Contents/MacOS/StatsMenu'
```
Expected: CPU and RSS comparable to before the change (around 0.5–1% CPU, ~70–95 MB RSS).

- [ ] **Step 6: Update project docs**

Add a short note to `/Users/admins/source/repos/mac-stats-menu/STATSMENU_INSTALL.md` describing the new Power row and 0–100 W bar, and mention the design/plan paths.