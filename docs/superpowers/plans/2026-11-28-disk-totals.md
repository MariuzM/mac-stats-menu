# Disk Totals Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show cumulative disk read/write bytes since boot as a second subtitle line on the panel's Disk row, captured once each time the panel opens.

**Architecture:** `DiskMonitor` already reads the cumulative `Bytes (Read)` / `Bytes (Write)` counters to compute rates; it gains a pure summing helper plus a read-only `totals()` that does not touch rate state. `StatsEngine` exposes a one-shot `diskTotals()`. `PopoverViewController` caches that snapshot for its lifetime (one panel opening) and passes a formatted string to `DualRateRow`, which gains an optional detail line.

**Tech Stack:** Swift 5.9 / AppKit / IOKit, SwiftPM, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-28-disk-totals-design.md`

## Global Constraints

- Do not create git commits — the user has not asked for commits.
- No subprocesses (`ioreg`, `top`, etc.) at runtime; public IOKit calls only.
- No root privileges and no new dependencies.
- Cumulative values are since boot and come from the existing `IOBlockStorageDriver` counters.
- Totals are read once per panel opening and must not change while the panel stays open.
- Panel width stays 260 pt; content width is 232 pt.
- Existing rate, graph, used-space subtitle, and Top Read/Top Write behavior must not change.

## Review Focus

- A counter total of 1023 bytes stays `1023 B`; 1024 bytes becomes `1.0 KB` — test in Task 1.
- Missing or empty `Statistics` dictionaries must sum as zero, never crash or hide the row — tests in Task 2.
- The network row must not gain an empty third line when `detail` is `nil` — manual check in Task 3.
- Totals must stay fixed while the panel is open and update only after closing and reopening — manual check in Task 3.
- Very large totals (TB/PB) must format sanely and fit the 232 pt row — test in Task 1 and manual check in Task 3.

---

### Task 1: Cumulative byte formatting

**Files:**

- Modify: `Sources/StatsMenu/ByteFormat.swift`
- Test: `Tests/StatsMenuTests/DiskTotalsTests.swift` (create)

**Interfaces:**

- Produces: `ByteFormat.total(_ bytes: UInt64) -> String`

- [ ] **Step 1: Write the failing tests**

```swift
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
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter ByteFormatTotalTests`
Expected: compile error — `ByteFormat` has no member `total`.

- [ ] **Step 3: Implement `ByteFormat.total`**

In `Sources/StatsMenu/ByteFormat.swift`, add:

```swift
static func total(_ bytes: UInt64) -> String {
    let units = ["B", "KB", "MB", "GB", "TB", "PB"]
    var value = Double(bytes)
    var unit = 0
    while value >= 1024 && unit < units.count - 1 {
        value /= 1024
        unit += 1
    }
    let decimals = unit == 0 ? 0 : 1
    return String(format: "%.\(decimals)f %@", value, units[unit])
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter ByteFormatTotalTests`
Expected: all three tests pass.

---

### Task 2: One-shot disk totals API

**Files:**

- Modify: `Sources/StatsMenu/Metrics/DiskMonitor.swift:69-82`
- Modify: `Sources/StatsMenu/Metrics/StatsEngine.swift`
- Test: `Tests/StatsMenuTests/DiskTotalsTests.swift` (append)

**Interfaces:**

- Consumes: existing `DiskMonitor.services` and `IORegistryEntryCreateCFProperty` reads.
- Produces: `DiskMonitor.totals() -> (read: UInt64, write: UInt64)`, `static DiskMonitor.totals(from statistics: [[String: Any]]) -> (read: UInt64, write: UInt64)`, `StatsEngine.diskTotals() -> (read: UInt64, write: UInt64)`.

- [ ] **Step 1: Write the failing tests**

Append to `Tests/StatsMenuTests/DiskTotalsTests.swift`:

```swift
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
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter DiskTotalsTests`
Expected: compile error — `DiskMonitor` has no member `totals`.

- [ ] **Step 3: Refactor `DiskMonitor`**

Replace the existing private `counters()` implementation with the following three methods; behavior of `sample()` is unchanged:

```swift
func totals() -> (read: UInt64, write: UInt64) {
    Self.totals(from: statistics())
}

static func totals(from statistics: [[String: Any]]) -> (read: UInt64, write: UInt64) {
    var read: UInt64 = 0
    var write: UInt64 = 0
    for props in statistics {
        read &+= (props["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
        write &+= (props["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
    }
    return (read, write)
}

private func statistics() -> [[String: Any]] {
    services.compactMap { entry in
        IORegistryEntryCreateCFProperty(
            entry, "Statistics" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? [String: Any]
    }
}

private func counters() -> (UInt64, UInt64) {
    Self.totals(from: statistics())
}
```

Keep `sample()` calling `counters()` as before; `totals()` must not touch `prevRead`, `prevWrite`, or `prevTime`.

- [ ] **Step 4: Add the engine accessor**

In `Sources/StatsMenu/Metrics/StatsEngine.swift`, add:

```swift
func diskTotals() -> (read: UInt64, write: UInt64) {
    diskMonitor.totals()
}
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `swift test --filter DiskTotalsTests`
Expected: all four tests pass (the live test may skip if no counters are available).

- [ ] **Step 6: Verify the build**

Run: `swift build`
Expected: build succeeds.

---

### Task 3: Panel detail line and documentation

**Files:**

- Modify: `Sources/StatsMenu/Views/MetricRows.swift:68-125`
- Modify: `Sources/StatsMenu/Views/PopoverViewController.swift`
- Modify: `STATSMENU_INSTALL.md`

**Interfaces:**

- Consumes: `ByteFormat.total`, `StatsEngine.diskTotals()`.
- Produces: `DualRateRow.update(left:right:subtitle:detail:leftHistory:rightHistory:)` with `detail: String? = nil`.

- [ ] **Step 1: Add the detail label to `DualRateRow`**

In `Sources/StatsMenu/Views/MetricRows.swift`, add a label beside `subtitleLabel`:

```swift
private let detailLabel = NSTextField(labelWithString: "")
```

In `init`, configure it next to `subtitleLabel` and insert it into the stack between the subtitle and the graph:

```swift
detailLabel.font = .systemFont(ofSize: 10)
detailLabel.textColor = .tertiaryLabelColor
detailLabel.isHidden = true
```

```swift
addArrangedSubview(head)
addArrangedSubview(subtitleLabel)
addArrangedSubview(detailLabel)
addArrangedSubview(graph)
```

- [ ] **Step 2: Extend `update` with an optional detail**

Replace the `DualRateRow.update` signature and body with:

```swift
func update(
    left: String, right: String, subtitle: String?,
    detail: String? = nil,
    leftHistory: [Double], rightHistory: [Double]
) {
    leftLabel.stringValue = leftPrefix + left
    rightLabel.stringValue = rightPrefix + right
    subtitleLabel.stringValue = subtitle ?? ""
    subtitleLabel.isHidden = subtitle == nil
    detailLabel.stringValue = detail ?? ""
    detailLabel.isHidden = detail == nil
    graph.down = leftHistory
    graph.up = rightHistory
}
```

The existing `networkRow.update(...)` call compiles unchanged because `detail` defaults to `nil`.

- [ ] **Step 3: Cache and display the snapshot**

In `Sources/StatsMenu/Views/PopoverViewController.swift`, add next to the other state:

```swift
private var diskTotals: (read: UInt64, write: UInt64)?
```

In `refresh()`, replace the existing `diskRow.update(...)` call with:

```swift
let totals: (read: UInt64, write: UInt64)
if let cached = diskTotals {
    totals = cached
} else {
    totals = engine.diskTotals()
    diskTotals = totals
}
diskRow.update(
    left: ByteFormat.rate(engine.disk.readBytesPerSec),
    right: ByteFormat.rate(engine.disk.writeBytesPerSec),
    subtitle:
        "\(ByteFormat.gigabytes(engine.disk.usedBytes)) of \(ByteFormat.gigabytes(engine.disk.totalBytes)) used",
    detail: "Total  R \(ByteFormat.total(totals.read)) · W \(ByteFormat.total(totals.write))",
    leftHistory: engine.diskReadHistory, rightHistory: engine.diskWriteHistory)
```

`PopoverViewController` is created anew on every panel opening (`StatusItemController.togglePanel`), so this is one read per view.

- [ ] **Step 4: Verify build and tests**

Run: `make app`
Expected: build succeeds.

Run: `swift test`
Expected: all tests pass.

- [ ] **Step 5: Verify the live UI**

Run: `make run`, then compare against:

```bash
ioreg -r -c IOBlockStorageDriver -d 1 | grep -o '"Bytes (Read)"=[0-9]*' | cut -d= -f2 | paste -sd+ - | bc
ioreg -r -c IOBlockStorageDriver -d 1 | grep -o '"Bytes (Write)"=[0-9]*' | cut -d= -f2 | paste -sd+ - | bc
```

Expected:

- Disk row shows a second line `Total  R … · W …` matching the sums.
- Keeping the panel open leaves that line unchanged.
- Closing and reopening refreshes it.
- Hovering Network shows no empty third line; hovering Disk still shows Top Read/Top Write.

- [ ] **Step 6: Add the install note**

Append to `STATSMENU_INSTALL.md`:

```markdown
## 磁盘总读写（2026-11-28 增加）

- 面板 Disk 行新增第二行副标题：`Total  R <累计读> · W <累计写>`（自开机起算）
- 累计值在每次打开面板时读取一次，面板保持打开期间不变
- 数据源：`IOBlockStorageDriver.Statistics` 的 `Bytes (Read)` / `Bytes (Write)`（无子进程、无 root）
- 设计文档：[docs/superpowers/specs/2026-11-28-disk-totals-design.md](docs/superpowers/specs/2026-11-28-disk-totals-design.md)
- 实施计划：[docs/superpowers/plans/2026-11-28-disk-totals.md](docs/superpowers/plans/2026-11-28-disk-totals.md)
```

---

### Task 4: End-to-end verification

**Files:** none.

- [ ] **Step 1: Run the full test suite**

Run: `swift test`
Expected: all tests pass.

- [ ] **Step 2: Rebuild the app bundle**

Run: `make app`
Expected: `build/StatsMenu.app` is produced.

- [ ] **Step 3: Confirm no subprocesses**

Run: `ps -axo pid,ppid,command | grep -E '[i]oreg|[t]op -o' || echo none`
Expected: `none`.

- [ ] **Step 4: Confirm footprint is unchanged**

Run: `ps -axo pid,%cpu,rss,command | grep '[S]tatsMenu.app/Contents/MacOS/StatsMenu'`
Expected: CPU and RSS comparable to before (around 0.5–1% CPU, ~70–95 MB RSS).
