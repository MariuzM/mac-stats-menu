# StatsMenu 磁盘总读写显示设计

- 日期：2026-11-28
- 范围：小改动（单个功能）

## 意图

在面板的 Disk 行显示开机以来的累计读/写字节数，对应用户在 Stats 里看到的
Total read / Total write。

## 目标

- Disk 行增加第二行副标题：`Total  R 1.2 TB · W 456 GB`
- 保留现有第一行副标题（`412 GB of 1.0 TB used`）
- 累计值在**面板打开时读取一次**，面板打开期间不再变化；关闭面板后不读取
- 不增加后台采样开销，不新增配置项

## 非目标

- 不把总读写放进菜单栏
- 不改变现有 R/W 速率、曲线、Top Read/Top Write 进程榜
- 不增加“本次开机以来 / 今日 / 本月”等可选周期
- 不做持久化统计

## 约束

- 复用现有 `IOBlockStorageDriver` 的 `Bytes (Read)` / `Bytes (Write)` 计数器
- 无子进程、无 root、无新依赖
- 面板宽度保持 260 pt，文字需在 232 pt 内容宽度内

## 方案选择

数据来源只有一种：现有 IOKit 计数器（与速率同源，累计自开机）。

读取时机有两种：

| 方案 | 结论 |
|---|---|
| 把累计值并入 `DiskSample`，随每次采样更新 | 否决：面板打开后每 2 秒变化，且首次绘制可能显示最多 30 秒前的后台值，不符合“查看时更新一次” |
| 面板打开时一次性读取 | **采用**：打开瞬间取快照，之后保持不变；只读一次，开销为 µs 级 |

## 设计细节

### `DiskMonitor`

新增只读方法，不改动速率计算的 `prevRead` / `prevWrite` / `prevTime` 状态：

```swift
func totals() -> (read: UInt64, write: UInt64) {
    counters()
}
```

### `StatsEngine`

透传一次快照：

```swift
func diskTotals() -> (read: UInt64, write: UInt64) {
    diskMonitor.totals()
}
```

### `ByteFormat`

新增累计字节格式化（二进制单位，B/KB/MB/GB/TB/PB）：

```swift
static func total(_ bytes: UInt64) -> String
```

- B 不带小数；KB 及以上保留 1 位小数
- 例：`0 B`、`1023 B`、`1.5 KB`、`456.7 GB`、`1.2 TB`

### `DualRateRow`

- 新增 `detailLabel`（10 pt、`tertiaryLabelColor`），放在现有副标题下方
- `update(...)` 增加可选参数 `detail: String? = nil`；为 `nil` 时隐藏该标签
- `networkRow` 调用不变

### `PopoverViewController`

- 新增 `private var diskTotals: (read: UInt64, write: UInt64)?`
- `refresh()` 中若为 `nil` 则调用 `engine.diskTotals()`，之后复用该快照
- 面板每次打开都会新建 `PopoverViewController`，因此快照天然“每次查看刷新一次”
- Disk 行 detail 文案：`"Total  R \(ByteFormat.total(read)) · W \(ByteFormat.total(write))"`

## 验证

1. `swift test` 通过（含 `ByteFormat.total` 边界值测试）
2. `make app` 构建通过
3. 面板 Disk 行出现第二行 `Total R … · W …`，与
   `ioreg -r -c IOBlockStorageDriver -d 1` 中 `Bytes (Read)` / `Bytes (Write)` 之和一致
4. 面板保持打开时该行数字不变；关闭再打开后数值更新
5. 现有 R/W 速率、曲线、磁盘占用副标题、悬停进程榜行为不变
6. 无 `ioreg` / `top` 等子进程