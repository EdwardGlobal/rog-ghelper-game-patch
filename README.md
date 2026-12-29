<p align="center">
  <img src="assets/cover.png" alt="ROG + G-Helper Game Laptop Patch" width="100%" />
</p>

<h1 align="center">ROG + G-Helper Game Laptop Patch</h1>

<p align="center">
  <strong>Quiet daily multitasking. Smooth 3A gaming. Fully reversible.</strong>
</p>

<p align="center">
  <a href="README.md"><strong>English</strong></a> &nbsp;·&nbsp;
  <a href="README_CN.md">简体中文</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-Windows%2011%20%7C%20PS%205.1-0ea5e9?style=flat-square" alt="Windows PowerShell 5.1" />
  <img src="https://img.shields.io/badge/Tool-G--Helper-f97316?style=flat-square" alt="G-Helper" />
  <img src="https://img.shields.io/badge/Reversible-SHA--256%20Backup-10b981?style=flat-square" alt="Reversible" />
  <img src="https://img.shields.io/badge/License-MIT-64748b?style=flat-square" alt="MIT License" />
</p>

---

A lightweight, zero-telemetry Windows PowerShell 5.1 toolkit for **ASUS ROG laptops running G-Helper**. It scans your hardware, applies hardware-matched power limits for **Silent (daily)** and **Balanced (3A gaming)** modes, clears noisy residual fan curves so stock firmware stays silent at idle, enables Windows Game Mode, and backs up everything with SHA-256 verification so you can roll back in seconds.

| Mode | Daily Use Case | Strategy |
| :--- | :--- | :--- |
| **Silent (2)** | Multi-agent workflows, heavy browser tabs, multi-day uptime | Independent lower power cap + `Efficient Enabled` boost + stock firmware curve |
| **Balanced (0)** | All 3A games without per-title G-Helper retuning | Sweet-spot sustained/short boost caps + `Efficient Enabled` boost + stock firmware curve |
| **Turbo (1)** | Untouched | Never modified by this toolkit |

> **What it never touches:** BIOS, overclocking/undervolting, Turbo mode (`1`), GPU mode, charge limit, RGB lighting, display settings, Xbox GameDVR recording, ASUS services, or game saves.

---

## Quick Start (3 Steps)

1. **Scan & plan** (read-only) — review the generated `plan.json` (add `-IncludeEvents` for a 14-day memory-exhaustion / crash / unexpected-reboot summary).
2. **Exit G-Helper** from the system tray (right-click → **Exit**), then run `apply-patch.ps1`.
3. **Reopen `GHelper.exe` as administrator**, switch to **Balanced**, and run `verify-health.ps1`. Repeat once in **Silent**. Confirm recent `PowerLimit … OK` entries in G-Helper's log after each switch.

```powershell
# Step 1: Detect hardware and preview exact changes (read-only)
.\scripts\detect-and-plan.ps1

# Step 2: Back up and apply (after exiting G-Helper from the tray)
.\scripts\apply-patch.ps1

# Step 3: Verify config, G-Helper log, GPU/CPU/RAM health (after reopening as admin)
.\scripts\verify-health.ps1
```

> Default config path: `%APPDATA%\GHelper\config.json`. Keep `plan.json`, `backup/`, and `logs/` local (already excluded by `.gitignore`). If you override `-ConfigPath`, `-BackupDir`, or `-PlanPath`, pass the same values to each command.

---

## Copy for AI Agents (Codex / Antigravity / Cursor)

```text
In the rog-ghelper-game-patch checkout, run .\tests\Run-Tests.ps1 under Windows PowerShell 5.1 and require exit code 0. Run .\scripts\detect-and-plan.ps1 and summarize the preset and exact changes. Ask me to approve the plan and exit GHelper from the tray. After I confirm both, run .\scripts\apply-patch.ps1. Ask me to reopen GHelper as administrator and switch to Balanced. Run .\scripts\verify-health.ps1 and summarize the checks and log evidence. Repeat verification after I switch to Silent. Preserve Turbo, BIOS, clocks, voltage, recording settings, GPU mode, charge limits, lighting, display settings and game files. Never force-close GHelper or upload plans, backups or logs.
```

---

## Profile Starting Points

Watts are shown as **SPL / sPPT / fPPT / CPU**. Both modes use **Efficient Enabled (`3`)** boost and keep the stock firmware fan curve (`auto_apply_0 = 0`, `auto_apply_2 = 0`). Treat these as starting points and validate temperatures, noise, and frame pacing on your own machine. Override auto-detection with `-ProfileId`.

| Profile | Typical Hardware | Balanced (`0`) | Silent (`2`) |
| :--- | :--- | :---: | :---: |
| `hx_high_tdp` | 55 W+ Ryzen 9 HX, Core i9 / Ultra 9 HX | `60 / 60 / 65 / 60 W` | `35 / 35 / 45 / 35 W` |
| `hs_u_balanced` | 35–45 W Ryzen HS, Intel H (e.g., Zephyrus series) | `45 / 45 / 55 / 45 W` | `25 / 25 / 35 / 25 W` |
| `conservative_default` | Unrecognized CPUs (safe fallback) | `45 / 45 / 50 / 45 W` | `28 / 28 / 35 / 28 W` |

Reference: [G-Helper power-setting source (`app/Fans.cs`)](https://github.com/seerge/g-helper/blob/main/app/Fans.cs)

---

## Included Scripts

| Script | Mode | Purpose |
| :--- | :---: | :--- |
| `scripts\detect-and-plan.ps1` | Read-only | Inventories CPU/GPU/RAM/channels/display/ASUS services and writes `plan.json` |
| `scripts\apply-patch.ps1` | Write (backed up) | Saves SHA-256 backup, clears residual curves, applies dual-mode caps + Game Mode |
| `scripts\restore-patch.ps1` | Write (verified) | Dry-runs (`-DryRun`) or atomically restores original config and Game Mode DWORD |
| `scripts\verify-health.ps1` | Read-only | Checks config drift (exempts 4 runtime keys), G-Helper log errors, live thermals & zombie CPU |
| `scripts\daily-ram-check.ps1` | Read-only | Silent-mode checkup: uptime, physical/commit RAM, top 10 memory apps, stuck CPU hints |
| `scripts\pre-game-check.ps1` | Read-only | Pre-launch check: active mode, free RAM/VRAM, GPU temp, top 8 background apps |
| `scripts\log-metrics.ps1` | Read-only | Records GPU temp/power/VRAM, CPU usage, and free RAM to CSV with summary stats |

---

## Six Field-Tested Lessons Built Into This Patch

1. **Clear residual custom fan curves** in modes `0` and `2` — stock ASUS firmware keeps fans silent (`OFF`) below ~60 °C and avoids noisy early ramp-up conflicts.
2. **Always run G-Helper as administrator** — standard privileges trigger `0x80070005 (E_ACCESSDENIED)` and silently fail to write power limits.
3. **Exempt G-Helper's 4 runtime keys** (`start_count`, `performance_mode`, `performance_0`, `performance_1`) from strict diff checks so restores never false-fail.
4. **Enable Windows Game Mode (`<10 MB` RAM, `0` VRAM)** while reviewing **Xbox GameDVR background capture** separately (the actual VRAM/encoder consumer).
5. **Diagnose single-channel RAM pressure & stuck background scripts** before blaming Silent mode for multi-day desktop stutter.
6. **Keep game-specific fixes isolated** — frame caps, upscaler/frame-gen glitches, and UI video-decoding bugs belong per title, not inside G-Helper presets.

Read the full breakdown in [docs/LESSONS-LEARNED.md](docs/LESSONS-LEARNED.md).

---

## One-Command Restore

Exit G-Helper from the tray, then preview and restore:

```powershell
.\scripts\restore-patch.ps1 -DryRun
.\scripts\restore-patch.ps1

# After reopening G-Helper as administrator
.\scripts\verify-health.ps1 -Restored
```

The original `backup/` is **never overwritten**; subsequent runs store dated copies under `backup/snapshots/`. Keep `backup/` if you want one-command rollback later.

---

## FAQ

<details>
<summary><strong>Do different 3A games need different G-Helper settings?</strong></summary>

No. Stay in **Balanced (`0`)** as your universal gaming baseline and tune resolution, textures, upscaling, and FPS caps per game.
</details>

<details>
<summary><strong>Will Balanced affect my Silent mode?</strong></summary>

No. Balanced (`0`) and Silent (`2`) store completely separate power limits and boost settings. Silent keeps its own lower power cap and firmware fan curve for quiet multi-agent and heavy browser sessions.
</details>

<details>
<summary><strong>What if I use an external monitor or don't have <code>nvidia-smi</code>?</strong></summary>

Check Windows *Advanced display* for your active resolution and refresh rate. When NVIDIA telemetry is unavailable, inspect dedicated VRAM in Task Manager and temperature in G-Helper; missing CSV GPU columns stay blank.
</details>

<details>
<summary><strong>How do I benchmark a 2-minute gaming session?</strong></summary>

```powershell
.\scripts\log-metrics.ps1 -IntervalSec 2 -DurationSec 120 -OutputCsv .\logs\run-01.csv
```
Use a fresh CSV name for each before/after run.
</details>

---

## License

[MIT](LICENSE) © 2026 EdwardGlobal
