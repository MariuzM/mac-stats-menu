# StatsMenu 安装与配置记录

- 日期：2026-11-23
- 来源：<https://github.com/MariuzM/mac-stats-menu>（v0.8.0，最后提交 2026-10-10）
- 源码目录：`/Users/admins/source/repos/mac-stats-menu`
- 安装位置：`/Applications/StatsMenu.app`
- 构建：`make app`（Swift release，ad-hoc 签名，arm64）

## 审核结论

- 核心指标（CPU/内存/GPU/进程）使用 Mach、IOReport、libproc 等系统 API，无网络上报代码
- 可选：Claude Code 行会执行本地 `claude -p /usage`；Codex 行会启动本地 `codex app-server`（均 300 秒缓存）
- 查看网络进程明细时会调用 `/usr/bin/nettop`
- 仓库无 License、无正式 Release，属个人小项目

## 配置项（菜单栏图标 → 齿轮 Settings）

| 配置 | 可选值 / 默认 |
|---|---|
| Launch at login | 开 / 关（默认关，走 `SMAppService`） |
| High-contrast menu bar colors | 开 / 关 |
| Menu bar 刷新间隔 | 2/5/10/15/30 秒（默认 5） |
| Open panel 刷新间隔 | 1/2/3/5/10 秒（默认 2） |
| Background GPU 刷新间隔 | 5/10/15/30/60 秒（默认 10） |
| Background disk 刷新间隔 | 10/30/60/120 秒（默认 30） |
| Background power 刷新间隔 | 5/10/15/30/60 秒（默认 10） |
| Show Claude Code stats | 开 / 关（默认开） |
| Show Codex stats | 开 / 关（默认开） |
| Show Bailian stats | 开 / 关（默认关；填入 AccessKey 并保存后自动开启） |
| Restore Defaults | 恢复刷新间隔默认值 |

## Bailian（Token Plan）

- 面板新增 Bailian 行：按席位类型显示剩余 Credits / 总额度（300 秒缓存）
- Settings → Bailian 填入阿里云 AccessKey ID / AccessKey Secret，点击 Save 后保存到 macOS Keychain
  （service `com.mariuzm.statsmenu.bailian`）；接口不支持百炼 API Key（`sk-...`）
- 使用的 RAM 用户需具备 `modelstudio:GetSubscriptionStats` 权限
- 重新构建 ad-hoc 签名的应用后，首次读取 Keychain 可能弹出授权提示

## 命令行等价操作

```bash
# Claude / Codex 用量行
defaults write com.mariuzm.statsmenu claude.showUsage -bool true
defaults write com.mariuzm.statsmenu codex.showUsage -bool true

# 刷新间隔（数值为秒）
defaults write com.mariuzm.statsmenu sampling.menuBarInterval -float 10
defaults write com.mariuzm.statsmenu sampling.panelInterval -float 2
defaults write com.mariuzm.statsmenu sampling.backgroundGPUInterval -float 10
defaults write com.mariuzm.statsmenu sampling.backgroundDiskInterval -float 30
defaults write com.mariuzm.statsmenu sampling.backgroundPowerInterval -float 10
```

## 实测占用

- 启动约 10 秒：CPU 0.5%，RSS 约 70 MB
- 无 `top` / `nettop` / `claude` / `codex` 常驻子进程（只在对应面板打开时短暂调用）

## 功率显示（2026-11-23 增加）

- 面板新增 **Power** 行：主值 `SystemLoad`，副标题显示 `SystemPowerIn` 与电池方向
- 面板 Battery 功率使用 `Charging / Draining / Battery idle` 描述方向，不再显示 `+ / -`
- 后台 Power 采样有独立配置项 `Background power`（默认 10 秒）；面板打开时仍跟随 Open panel
- 菜单栏新增第 4 根黄色竖条：`SystemLoad / 100 W`，超过 100 W 封顶；文字仍显示真实瓦数
- 数据源：`AppleSmartBattery.PowerTelemetryData`（IOKit 读取，无子进程、无需 root）
- 无电池的 Mac 自动隐藏功率行和竖条
- 设计文档：[docs/superpowers/specs/2026-11-23-power-display-design.md](docs/superpowers/specs/2026-11-23-power-display-design.md)
- 实施计划：[docs/superpowers/plans/2026-11-23-power-display.md](docs/superpowers/plans/2026-11-23-power-display.md)
- 实施过程记录：`.superpowers/sdd/2026-11-23-power-display/progress.md`

## 磁盘总读写（2026-11-28 增加）

- 面板 Disk 行新增第二行副标题：`Total  R <累计读> · W <累计写>`（自开机起算）
- 累计值在每次打开面板时读取一次，面板保持打开期间不变
- 数据源：`IOBlockStorageDriver.Statistics` 的 `Bytes (Read)` / `Bytes (Write)`（无子进程、无 root）
- 设计文档：[docs/superpowers/specs/2026-11-28-disk-totals-design.md](docs/superpowers/specs/2026-11-28-disk-totals-design.md)
- 实施计划：[docs/superpowers/plans/2026-11-28-disk-totals.md](docs/superpowers/plans/2026-11-28-disk-totals.md)
