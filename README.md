# clash-wecom-login-fix

Codex skill and self-healing Windows script for diagnosing and fixing the case where 企业微信 / WeCom merchant login works without Clash but falls back to QR-code login when Clash Verge is enabled.

## Files

- `SKILL.md`: skill instructions and trigger description
- `scripts/fix-wecom-clash.ps1`: idempotent repair & long-term guard script for Windows + Clash Verge Rev
- `evals/evals.json`: a small prompt set for sanity checking the skill

## Quick Usage (Windows)

### 1. One-time fix (stop Clash Verge → persist bypass → refresh WinINET → restart)

> Important: Editing `verge.yaml` while Clash Verge is running can be overwritten back to `null` when Clash Verge exits.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\fix-wecom-clash.ps1 -RestartClash
```

### 2. Install long-term auto-heal guard (logon + hourly silent check)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\fix-wecom-clash.ps1 -InstallGuard -RestartClash
```

- Installs the script to `%USERPROFILE%\.local\bin\fix-wecom-clash.ps1` and a windowless launcher to `%USERPROFILE%\.local\bin\fix-wecom-clash.vbs`
- Registers scheduled task `WeComClashBypassGuard` via `wscript.exe //B //NoLogo` (runs at logon and every 1 hour, zero console flash)
- Writes rolling logs (max 500 lines) to `%USERPROFILE%\.local\bin\fix-wecom-clash.log`

### 3. Uninstall guard

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\fix-wecom-clash.ps1 -UninstallGuard
```
