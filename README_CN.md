<p align="center">
  <img src="assets/cover.png" alt="ROG + G-Helper Game Laptop Patch" width="100%" />
</p>

<h1 align="center">ROG + G-Helper 游戏笔记本调校工具包</h1>

<p align="center">
  <strong>日常多任务安静顺手 · 3A 游戏凉快稳帧 · 全程 SHA-256 可逆</strong>
</p>

<p align="center">
  <a href="README.md">English</a> &nbsp;·&nbsp;
  <a href="README_CN.md"><strong>简体中文</strong></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/平台-Windows%2011%20%7C%20PS%205.1-0ea5e9?style=flat-square" alt="Windows PowerShell 5.1" />
  <img src="https://img.shields.io/badge/适配-G--Helper-f97316?style=flat-square" alt="G-Helper" />
  <img src="https://img.shields.io/badge/安全-SHA--256%20一键还原-10b981?style=flat-square" alt="Reversible" />
  <img src="https://img.shields.io/badge/协议-MIT-64748b?style=flat-square" alt="MIT License" />
</p>

---

一套轻量、零隐私采集、基于 **Windows PowerShell 5.1** 的开源工具包，专为安装 **G-Helper** 的 **华硕 ROG 笔记本** 设计。它会先自动识别你的硬件并生成推荐方案，再把 **安静模式（日常多 Agent / 多 Chrome 标签）** 和 **平衡模式（通用 3A 游戏）** 分开调到甜点功耗，清掉容易啸叫的自定义风扇曲线并交回华硕原厂固件策略，同时开启 Windows 游戏模式。**改前自动做 SHA-256 备份，随时一键无损还原。**

| 模式 | 日常场景 | 调校策略 |
| :--- | :--- | :--- |
| **安静模式（`2`）** | 挂多个云端 Agent、开几十个 Chrome 标签、隔 3–5 天关机 | 独立低功耗甜点 + `Efficient Enabled` 高效睿频 + 原厂静音曲线 |
| **平衡模式（`0`）** | 所有 3A 游戏通用（换游戏不用重调 G-Helper） | 通用甜点持续/短时功耗 + `Efficient Enabled` 高效睿频 + 原厂静音曲线 |
| **增强模式（`1`）** | 原样保留 | 本工具包绝不修改 |

> **安全边界（绝不触碰）：** BIOS、超频/降压、增强模式（`1`）、GPU 显示模式、充电上限、键盘灯效、屏幕设置、Xbox GameDVR 录屏、华硕系统服务以及任何游戏存档。

---

## 三步快速上手

1. **只读探测硬件并生成方案**：检查生成的 `plan.json`（排查蓝屏/爆内存时可加 `-IncludeEvents` 查看近 14 天系统事件摘要）。
2. **从系统托盘退出 G-Helper**（右键托盘图标 → **退出**），然后运行 `apply-patch.ps1`。
3. **右键 `GHelper.exe` →「以管理员身份运行」**：先切到**平衡模式**跑一次健康验收，再切到**安静模式**跑一次验收，确认日志中每次都有 `PowerLimit … OK`。

```powershell
# 第一步：扫描硬件并预览将要修改的参数（纯只读）
.\scripts\detect-and-plan.ps1

# 第二步：自动备份并应用（先从托盘退出 G-Helper）
.\scripts\apply-patch.ps1

# 第三步：验收配置、日志权限、温度与后台异常进程（以管理员重启 G-Helper 后）
.\scripts\verify-health.ps1
```

> 默认配置路径：`%APPDATA%\GHelper\config.json`。`plan.json`、`backup/` 和 `logs/` 可能包含本机信息，已被 `.gitignore` 排除，请留在本地勿上传。若自定义 `-ConfigPath`、`-BackupDir` 或 `-PlanPath`，各步骤保持一致即可。

---

## 复制给 AI Agent 一键执行（Codex / Antigravity / Cursor）

```text
在已检出的 rog-ghelper-game-patch 仓库用 Windows PowerShell 5.1 执行。先运行 .\tests\Run-Tests.ps1，要求退出码为 0。运行 .\scripts\detect-and-plan.ps1，告诉我选中的档位和改动值，请我确认方案并从托盘退出 GHelper。等我确认后运行 .\scripts\apply-patch.ps1。提醒我以管理员身份启动 GHelper 并切到平衡，再运行 .\scripts\verify-health.ps1，汇报配置检查和日志证据。请我切到安静并重复验收。保留 BIOS、增强模式、频率、电压、录屏、GPU 模式、充电、灯光、显示设置和游戏文件。不要强杀 GHelper 或上传计划、备份和日志。
```

---

## 硬件档位参考（推荐起点）

功耗顺序为 **SPL / sPPT / fPPT / CPU**（单位：W），两档 CPU Boost 均为 **`Efficient Enabled`（`3`）**，并清空残留自定义风扇曲线（`auto_apply_0 = 0`、`auto_apply_2 = 0`），沿用华硕原厂 `60°C` 以下停转策略。实际温度、噪音与帧时间请以本机实测为准；也可在探测时加 `-ProfileId` 手动指定档位。

| 档位 ID | 典型硬件 | 平衡模式（`0`） | 安静模式（`2`） |
| :--- | :--- | :---: | :---: |
| `hx_high_tdp` | 55 W+ Ryzen 9 HX、Core i9 / Ultra 9 HX | `60 / 60 / 65 / 60 W` | `35 / 35 / 45 / 35 W` |
| `hs_u_balanced` | 35–45 W Ryzen HS、Intel H（含部分 Zephyrus） | `45 / 45 / 55 / 45 W` | `25 / 25 / 35 / 25 W` |
| `conservative_default` | 未识别 CPU（保守安全默认） | `45 / 45 / 50 / 45 W` | `28 / 28 / 35 / 28 W` |

参考源码：[G-Helper 功耗设置 (`app/Fans.cs`)](https://github.com/seerge/g-helper/blob/main/app/Fans.cs)

---

## 脚本一览

| 脚本 | 属性 | 用途 |
| :--- | :---: | :--- |
| `scripts\detect-and-plan.ps1` | 只读 | 识别 CPU/GPU/显存/内存通道/屏幕/华硕残留服务，生成 `plan.json` |
| `scripts\apply-patch.ps1` | 写入（先备份） | SHA-256 备份、清空残留风扇曲线、应用双模式功耗与游戏模式 |
| `scripts\restore-patch.ps1` | 写入（可演练） | `-DryRun` 预检，或原子还原原始配置与游戏模式注册表值 |
| `scripts\verify-health.ps1` | 只读 | 校验配置（豁免 4 个运行态自写键）、排查日志拒绝访问/残留曲线、查偷烧 CPU 进程 |
| `scripts\daily-ram-check.ps1` | 只读 | 安静模式日常防卡顿巡检：开机时长、物理/提交内存、Top 10 内存大户与高 CPU 提示 |
| `scripts\pre-game-check.ps1` | 只读 | 开游戏前检查：当前模式、可用内存/显存、显卡温度、后台大户提醒 |
| `scripts\log-metrics.ps1` | 只读 | 按秒记录 GPU 温度/功耗/显存、CPU 与可用内存到 CSV 并输出汇总 |

---

## 固化进补丁的 6 条实战避坑铁律

1. **清空目标两档残留的自定义风扇曲线**：部分 G-Helper 版本仅取消勾选仍可能下发旧曲线，低负载提前起转容易吵人；交给原厂固件在 `60°C` 以下彻底停转最稳。
2. **G-Helper 必须以管理员身份运行**：普通权限会在日志报 `0x80070005 (E_ACCESSDENIED)`，导致功耗限制根本写不进主板。
3. **豁免 4 个 G-Helper 运行态自写键**（`start_count`、`performance_mode`、`performance_0`、`performance_1`）：防止每次重启后误报还原失败。
4. **开启 Windows 游戏模式（`<10 MB` 内存 / `0` 显存）**，同时区分真正吃显存的 **Xbox GameDVR 后台录屏**。
5. **日常卡顿先查单通道内存压力与卡死的后台僵尸脚本**，别误怪安静模式。
6. **游戏专属问题单独隔离处理**：如锁帧、帧生成切换或特定菜单视频解码 Bug，不混入 G-Helper 通用预设。

完整排查与判断依据见 [docs/LESSONS-LEARNED.md](docs/LESSONS-LEARNED.md)。

---

## 一键还原原始设置

从系统托盘退出 G-Helper，先演练再还原：

```powershell
.\scripts\restore-patch.ps1 -DryRun
.\scripts\restore-patch.ps1

# 以管理员身份重新打开 G-Helper 后
.\scripts\verify-health.ps1 -Restored
```

首次生成的 `backup/` **永远不会被二次覆盖**，后续每次应用会另存时间戳快照到 `backup/snapshots/`。请保留 `backup/` 以便随时回滚。

---

## 常见问题

<details>
<summary><strong>以后玩其他 3A 游戏需要重新调 G-Helper 吗？</strong></summary>

不用。直接留在 **平衡模式（`0`）** 即可，画质、DLSS/FSR 和帧率上限按具体游戏在各自菜单/驱动里设置。
</details>

<details>
<summary><strong>这会影响我的安静模式吗？</strong></summary>

不会。安静模式（`2`）和平衡模式（`0`）的功耗上限与睿频完全独立存放，安静模式继续保持低功耗与原厂静音曲线，适合长期挂着多个 Agent 和浏览器窗口。
</details>

<details>
<summary><strong>外接显示器或没有 <code>nvidia-smi</code> 怎么办？</strong></summary>

到 Windows「高级显示设置」确认实际分辨率和刷新率；没有 NVIDIA 命令行遥测时，可用任务管理器看专用显存、用 G-Helper 看温度，CSV 中缺失的 GPU 项会留空。
</details>

<details>
<summary><strong>怎么录一段 2 分钟游戏对比数据？</strong></summary>

```powershell
.\scripts\log-metrics.ps1 -IntervalSec 2 -DurationSec 120 -OutputCsv .\logs\run-01.csv
```
每次前后对比请换一个 CSV 文件名。
</details>

---

## 开源协议

[MIT](LICENSE) © 2026 EdwardGlobal
