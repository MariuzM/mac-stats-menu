# StatsMenu 功率显示优化设计

- 日期：2026-11-28
- 范围：小改动（两个相关调整）

## 意图

1. 让面板中 Battery 功率的方向一眼可读，不再需要理解 `+ / -` 的含义。
2. 让 Power 的后台采样频率像 GPU / 磁盘一样可以配置。

## 目标

- Battery 功率去掉正负号，改为动词描述，数值取绝对值：
  - 充电：`Charging 7.7 W`
  - 放电：`Draining 8.2 W`
  - 接近 0 W：`Battery idle`
- Settings 新增 **Background power** 下拉：5 / 10 / 15 / 30 / 60 秒，默认 **10 秒**
- 面板打开时 Power 仍跟随 **Open panel** 间隔（默认 2 秒）
- `Restore Defaults` 一并恢复 power 为 10 秒
- 修改立即生效，无需重启

## 非目标

- 电池百分比、健康度、循环次数
- 为功率副标题增加颜色或图标
- 改变 `SystemLoad` / `SystemPowerIn` 的显示与 0–100 W 的菜单栏竖条
- 改变其他指标的采样节奏

## 约束

- 仅使用 `AppleSmartBattery.PowerTelemetryData`，无子进程、无 root、无新依赖
- 面板内容宽度 232 pt，副标题必须单行显示
- 未写入过新配置键的旧安装自动回退到默认 10 秒

## 方案选择

### Battery 写法

| 方案 | 结论 |
|---|---|
| 动词：`Charging 7.7 W` / `Draining 8.2 W` / `Battery idle` | **采用**（用户选择）：最短且方向明确 |
| 箭头：`Battery ↑ 7.7 W` / `Battery ↓ 8.2 W` | 否决：仍需要一个符号约定 |
| 完整短句：`Battery charging at 7.7 W` | 否决：最直白但接近行宽上限 |

### 采样频率

| 方案 | 结论 |
|---|---|
| 新增独立的 Background power 间隔 | **采用**（用户要求）：Power 不再受 GPU 间隔牵制 |
| 继续共用 Background GPU 间隔 | 否决：改 GPU 会意外改变 Power 节奏 |

## 设计细节

### `PowerFormat`

- 新增 `static func batteryStatus(_ watts: Double) -> String`
  - `abs(watts) < 0.1` → `"Battery idle"`
  - `watts > 0` → `"Charging \(watts(abs(watts)))"`
  - 否则 → `"Draining \(watts(abs(watts)))"`
- 删除不再使用的 `battery(_:)`
- 现有 `watts(_:)` 保持 1 位小数

### `PopoverViewController`

功率副标题改为：

```swift
let subtitle = engine.power.externalConnected
    ? "In \(PowerFormat.watts(engine.power.systemPowerInW)) · \(PowerFormat.batteryStatus(engine.power.batteryPowerW))"
    : "On battery · \(PowerFormat.batteryStatus(engine.power.batteryPowerW))"
```

显示示例：

| 场景 | 副标题 |
|---|---|
| 接电充电 | `In 16.5 W · Charging 7.7 W` |
| 接电待机 | `In 16.5 W · Battery idle` |
| 接电高负载放电 | `In 16.5 W · Draining 2.1 W` |
| 纯电池 | `On battery · Draining 8.2 W` |

### `SamplingSettings`

- 新增键 `sampling.backgroundPowerInterval`
- `defaults` 元组增加 `power: 10`
- 新增 `static var backgroundPowerInterval`
- `update(...)` 增加 `power:` 参数并写入
- `restoreDefaults()` 恢复 `power`

### `StatsEngine`

后台功率采样条件由：

```swift
now - lastPowerSampleTime >= max(5, SamplingSettings.backgroundGPUInterval)
```

改为：

```swift
now - lastPowerSampleTime >= SamplingSettings.backgroundPowerInterval
```

`isDetailed`（面板打开）分支不变。

### `SettingsWindowController`

- 新增 `powerInterval = NSPopUpButton()`
- 选项：5 / 10 / 15 / 30 / 60 秒
- 刷新计时网格新增一行 `Background power`
- `refreshSamplingControls()` 与 `samplingChanged()` 接入新值
- 窗口高度 570 pt 足以容纳新增一行；如实际运行出现裁切再调整

## 验证

1. `swift test` 通过（电池写法边界：正、负、0、±0.1）
2. `make app` 构建通过
3. 面板接电时显示 `In … W · Charging … W`，拔电后显示 `On battery · Draining … W`
4. 电池充满或待机时显示 `Battery idle`
5. Settings 中把 Background power 改为 30 秒后：
   `defaults read com.mariuzm.statsmenu sampling.backgroundPowerInterval` 返回 30
6. Restore Defaults 后该键返回 10
7. 面板打开时 Power 行仍约每 2 秒刷新；关闭面板后约每 10 秒采样一次（默认值）
8. 修改 GPU 间隔不再影响 Power 的后台节奏