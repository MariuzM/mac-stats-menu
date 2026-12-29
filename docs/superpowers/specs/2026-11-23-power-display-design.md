# StatsMenu 功率显示设计

- 日期：2026-11-23
- 范围：小改动（单个功能）

## 意图

在现有 StatsMenu 中增加整机功率显示，让用户不离开菜单栏就能看到当前瓦数。

## 目标

- 面板增加一行 **Power**，主值显示 `SystemLoad`，副标题显示适配器输入 `SystemPowerIn` 与电池充/放电 `BatteryPower`
- 菜单栏在 CPU / 内存 / GPU 三根竖条后增加第四根竖条，高度由 `SystemLoad` 决定
- 竖条与图表使用 **固定 0–100 W** 量程（用户已选定）
- 超过 100 W 时：竖条和图表封顶在 100 W，**文字显示真实瓦数**（不截断）
- 无电池的 Mac 上自动隐藏功率行和竖条

## 非目标

- CPU / GPU / ANE 分项功率（需要 root 与 powermetrics，不在本次范围）
- 墙插真实功耗
- 每进程能耗排行
- 新增配置项（复用现有刷新间隔）
- 修改 Stats 旧版或其他应用

## 约束

- 不使用子进程（禁止定时 `ioreg` / `powermetrics`）
- 不需要 root 权限
- 保持现有菜单栏宽度逻辑与深色/高对比度模式兼容
- 仅使用公开 IOKit 接口读取 `AppleSmartBattery` 属性

## 方案选择

### 数据获取

| 方案 | 结论 |
|---|---|
| 进程内 IOKit 读取 `AppleSmartBattery.PowerTelemetryData` | **采用**：无子进程、无 root、µs 级开销 |
| 定时执行 `/usr/sbin/ioreg` | 否决：重复 Stats 反复拉起 `top` 的问题 |
| `powermetrics` | 否决：需要 root / 特权 helper，复杂度高 |

### 菜单栏量程

- 0–30 W：日常更醒目，重负载顶满
- 0–60 W：折中
- **0–100 W：采用**（用户选择）；与现有 `MetricGraphView` 的 0–100 归一化直接兼容
- 动态量程：否决，刻度不稳定、跨时间不可比

## 设计细节

### 新文件 `Sources/StatsMenu/Metrics/PowerMonitor.swift`

```swift
struct PowerSample {
    var available: Bool = false
    var systemLoadW: Double = 0
    var systemPowerInW: Double = 0
    var batteryPowerW: Double = 0
    var externalConnected: Bool = false
}
```

- 缓存 `AppleSmartBattery` 的 `io_service_t`，启动时查找一次，失败时下次采样重试
- 每次 `sample()` 读取：
  - `PowerTelemetryData`（CFDictionary，mW）
  - `ExternalConnected`（Bool）
- 字段换算：`SystemLoad`、`SystemPowerIn`、`BatteryPower` 除以 1000 得到 W
- 找不到服务或字段缺失时返回 `available = false`

### `StatsEngine`

- 增加 `private(set) var power: PowerSample`
- 增加 `powerHistory: [Double]`，记录 `systemLoadW`
- 采样节奏：面板打开时跟随 `panelInterval`；后台每 `max(5, backgroundGPUInterval)` 秒，避免 IOKit 字典读取过频
- 面板打开时把 `lastPowerSampleTime` 置为 `-.infinity`，立即刷新

### 菜单栏 `StatusBarRenderer`

- `metrics` 追加 `Metric(value: min(100, engine.power.systemLoadW), color: .systemYellow)`——只影响竖条高度，不改动原始值
- `available == false` 时不追加
- `signature(for:)` 纳入功率填充像素，避免无变化时重复重绘
- 宽度由现有 `barWidth * count + gap * (count - 1)` 自动扩展

### 面板 `PopoverViewController`

- 新增 `powerRow = MetricRow(title: "Power", color: .systemYellow)`
- 主值：`"8.8 W"`（1 位小数），**显示真实值，超过 100 W 时照常显示，例如 `"123.4 W"`**
- 副标题：
  - 接电：`"In 16.5 W · Battery +7.7 W"`
  - 电池：`"On battery · Battery -8.2 W"`（负号表示放电）
- 图表历史直接传 `powerHistory`（真实 W），`MetricGraphView` 自身会把每个点截到 0–100，因此超过 100 W 时线贴顶，无需改动该类
- `available == false` 时隐藏 `powerRow`

## 性能预期

- 每次采样一次 IOKit 属性读取，µs 级；无子进程
- 后台每 10 秒左右一次，面板打开 2 秒一次
- 内存增加几 KB；菜单栏绘制多一根 6×18 pt 竖条

## 验证

1. `make app` 构建通过
2. 与 `ioreg -rn AppleSmartBattery` 的 `PowerTelemetryData` 数值对照
3. 菜单栏出现第四根黄色竖条，8.8 W 时约 9% 高度
4. 面板 Power 行三个数值与 `ioreg` 一致；图表随负载变化
5. 拔电后 `SystemPowerIn` 显示 0、`BatteryPower` 为负
6. 用合成值验证：`SystemLoad > 100 W` 时竖条和图表贴顶，面板文字仍显示真实瓦数（如 `123.4 W`）
7. 进程列表中不出现 `ioreg` / `top` / `powermetrics` 子进程
8. CPU/RSS 与改动前相比无明显上升