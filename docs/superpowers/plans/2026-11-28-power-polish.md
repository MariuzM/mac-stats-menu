# Power Polish Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace signed battery watts with direction words (`Charging` / `Draining` / `Battery idle`) and give background power sampling its own configurable interval.

**Architecture:** `PowerFormat` gains a verb-based `batteryStatus` used by the panel subtitle. `SamplingSettings` gains a `backgroundPowerInterval` key (default 10 s) that `StatsEngine` uses directly instead of borrowing the GPU interval. `SettingsWindowController` exposes it in the existing refresh-timings grid.

**Tech Stack:** Swift 5.9 / AppKit / IOKit, SwiftPM, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-28-power-polish-design.md`

## Global Constraints

- Do not create git commits — the user has not asked for commits.
- No subprocesses, no root privileges, no new dependencies.
- Use only `AppleSmartBattery.PowerTelemetryData`.
- Panel content width is 232 pt; the subtitle stays one line.
- Existing installs with no `sampling.backgroundPowerInterval` key fall back to 10 s.
- Panel-open sampling still follows the Open panel interval; only the background interval is new.

## Review Focus

- `batteryPowerW` exactly `0`, `+0.1`, and `-0.1` must land on the documented side of the idle threshold — tests in Task 1.
- The Settings window must show the new grid row without clipping the bottom controls — manual check in Task 2.
- Deleting the new defaults key must make Settings and sampling fall back to 10 s — manual check in Task 2.
- Changing the GPU interval must no longer change power cadence — manual check in Task 3.
- Panel-open power refresh must remain at the Open panel interval — manual check in Task 3.

---

### Task 1: Verb-based battery wording

**Files:**

- Modify: `Sources/StatsMenu/Metrics/PowerFormat.swift`
- Modify: `Sources/StatsMenu/Views/PopoverViewController.swift:157-165`
- Test: `Tests/StatsMenuTests/PowerTests.swift`

**Interfaces:**

- Produces: `PowerFormat.batteryStatus(_ watts: Double) -> String`
- Removes: `PowerFormat.battery(_ value: Double) -> String`

- [ ] **Step 1: Replace the sign-based test with verb-based tests**

In `Tests/StatsMenuTests/PowerTests.swift`, replace `testBatteryFormattingShowsSign` with:

```swift
func testBatteryStatusUsesDirectionVerbs() {
    XCTAssertEqual(PowerFormat.batteryStatus(7.69), "Charging 7.7 W")
    XCTAssertEqual(PowerFormat.batteryStatus(-8.2), "Draining 8.2 W")
}

func testBatteryStatusTreatsNearZeroAsIdle() {
    XCTAssertEqual(PowerFormat.batteryStatus(0), "Battery idle")
    XCTAssertEqual(PowerFormat.batteryStatus(0.05), "Battery idle")
    XCTAssertEqual(PowerFormat.batteryStatus(-0.05), "Battery idle")
    XCTAssertEqual(PowerFormat.batteryStatus(0.1), "Charging 0.1 W")
    XCTAssertEqual(PowerFormat.batteryStatus(-0.1), "Draining 0.1 W")
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter PowerTests`
Expected: compile error — `PowerFormat` has no member `batteryStatus`.

- [ ] **Step 3: Implement `batteryStatus` and remove `battery`**

In `Sources/StatsMenu/Metrics/PowerFormat.swift`, delete `battery(_:)` and add:

```swift
static func batteryStatus(_ watts: Double) -> String {
    guard abs(watts) >= 0.1 else { return "Battery idle" }
    return watts > 0
        ? "Charging \(self.watts(abs(watts)))"
        : "Draining \(self.watts(abs(watts)))"
}
```

Name collision note: inside the type, `watts(_:)` resolves directly; if the compiler complains, use `PowerFormat.watts(...)`.

- [ ] **Step 4: Update the panel subtitle**

In `Sources/StatsMenu/Views/PopoverViewController.swift`, replace the two subtitle branches with:

```swift
let subtitle = engine.power.externalConnected
    ? "In \(PowerFormat.watts(engine.power.systemPowerInW)) · \(PowerFormat.batteryStatus(engine.power.batteryPowerW))"
    : "On battery · \(PowerFormat.batteryStatus(engine.power.batteryPowerW))"
```

- [ ] **Step 5: Run the tests and build**

Run: `swift test --filter PowerTests`
Expected: all tests pass.

Run: `make app`
Expected: build succeeds.

---

### Task 2: Background power interval setting

**Files:**

- Modify: `Sources/StatsMenu/SamplingSettings.swift`
- Modify: `Sources/StatsMenu/Metrics/StatsEngine.swift:119`
- Modify: `Sources/StatsMenu/Views/SettingsWindowController.swift`
- Modify: `STATSMENU_INSTALL.md`

**Interfaces:**

- Consumes: `SamplingSettings` notification `.samplingSettingsDidChange` already wired in `StatsEngine`.
- Produces: `SamplingSettings.backgroundPowerInterval: TimeInterval`, `SamplingSettings.update(menuBar:panel:gpu:disk:power:)`, `SamplingSettings.defaults.power`.

- [ ] **Step 1: Add the settings key, default, accessor, and update parameter**

In `Sources/StatsMenu/SamplingSettings.swift`:

```swift
static let power = "sampling.backgroundPowerInterval"
```

Extend the defaults tuple:

```swift
static let defaults:
    (
        menuBar: TimeInterval, panel: TimeInterval,
        gpu: TimeInterval, disk: TimeInterval, power: TimeInterval
    ) = (5, 2, 10, 30, 10)
```

Add the accessor:

```swift
static var backgroundPowerInterval: TimeInterval { value(for: Key.power, fallback: defaults.power) }
```

Extend `update` to take and persist `power`:

```swift
static func update(
    menuBar: TimeInterval, panel: TimeInterval,
    gpu: TimeInterval, disk: TimeInterval, power: TimeInterval
) {
    let store = UserDefaults.standard
    store.set(menuBar, forKey: Key.menuBar)
    store.set(panel, forKey: Key.panel)
    store.set(gpu, forKey: Key.gpu)
    store.set(disk, forKey: Key.disk)
    store.set(power, forKey: Key.power)
    NotificationCenter.default.post(name: .samplingSettingsDidChange, object: nil)
}
```

Update `restoreDefaults` to pass `power: defaults.power`.

- [ ] **Step 2: Use the new interval in `StatsEngine`**

In `Sources/StatsMenu/Metrics/StatsEngine.swift`, change the power condition to:

```swift
if isDetailed || now - lastPowerSampleTime >= SamplingSettings.backgroundPowerInterval {
```

- [ ] **Step 3: Add the Settings row**

In `Sources/StatsMenu/Views/SettingsWindowController.swift`:

```swift
private let powerInterval = NSPopUpButton()
```

Configure it beside the other popups:

```swift
configure(powerInterval, values: [5, 10, 15, 30, 60])
```

Add a grid row after `Background disk`:

```swift
[label("Background power"), powerInterval],
```

Select the current value in `refreshSamplingControls()`:

```swift
select(SamplingSettings.backgroundPowerInterval, in: powerInterval)
```

Pass it in `samplingChanged()`:

```swift
power: selectedValue(powerInterval)
```

- [ ] **Step 4: Build and check the window layout**

Run: `make app`
Expected: build succeeds.

Open Settings and confirm all rows are visible. If the bottom controls are clipped, raise the window height in `SettingsWindowController.init` from `570` to `600` and re-check.

- [ ] **Step 5: Verify persistence and fallback**

Run: `make run`, open Settings, set **Background power** to 30 seconds, then:

```bash
defaults read com.mariuzm.statsmenu sampling.backgroundPowerInterval
```

Expected: `30`.

Click **Restore Defaults**, then:

```bash
defaults read com.mariuzm.statsmenu sampling.backgroundPowerInterval
```

Expected: `10`.

Optionally verify the fallback for old installs:

```bash
defaults delete com.mariuzm.statsmenu sampling.backgroundPowerInterval
```

Reopen Settings. Expected: the popup shows **10 seconds**.

- [ ] **Step 6: Update the install record**

In `STATSMENU_INSTALL.md`:

Add to the configuration table, after `Background disk`:

```markdown
| Background power 刷新间隔 | 5/10/15/30/60 秒（默认 10） |
```

Add to the command-line block:

```bash
defaults write com.mariuzm.statsmenu sampling.backgroundPowerInterval -float 10
```

In the power section, replace the signed-battery bullet and add the new interval note:

```markdown
- 面板 Battery 功率使用 `Charging / Draining / Battery idle` 描述方向，不再显示 `+ / -`
- 后台 Power 采样有独立配置项 `Background power`（默认 10 秒）；面板打开时仍跟随 Open panel
```

---

### Task 3: End-to-end verification

**Files:** none.

- [ ] **Step 1: Run the full test suite**

Run: `swift test`
Expected: all tests pass.

- [ ] **Step 2: Rebuild the app bundle**

Run: `make app`
Expected: `build/StatsMenu.app` is produced.

- [ ] **Step 3: Verify live battery wording**

Run: `make run`, then unplug and replug the power adapter.

Expected:

- Connected and charging: `In … W · Charging … W`
- Connected but idle/full: `In … W · Battery idle`
- On battery: `On battery · Draining … W`

- [ ] **Step 4: Verify power cadence**

With the panel open, confirm the Power row updates roughly every 2 seconds (or the configured Open panel interval). Change **Background GPU** to 60 seconds and confirm the background power cadence is unchanged (still governed by Background power).

- [ ] **Step 5: Confirm no subprocesses**

Run: `ps -axo pid,ppid,command | grep -E '[i]oreg|[p]owermetrics|[t]op -o' || echo none`
Expected: `none`.