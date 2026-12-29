param(
    [switch]$RestartClash,
    [switch]$InstallGuard,
    [switch]$UninstallGuard
)

$ErrorActionPreference = 'SilentlyContinue'
$taskName = 'WeComClashBypassGuard'
$scriptDir = "$env:USERPROFILE\.local\bin"
$installedScriptPath = "$scriptDir\fix-wecom-clash.ps1"
$vbsPath = "$scriptDir\fix-wecom-clash.vbs"
$logPath = "$scriptDir\fix-wecom-clash.log"

if ($UninstallGuard) {
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $vbsPath) { Remove-Item -LiteralPath $vbsPath -Force -ErrorAction SilentlyContinue }
    Write-Output "已卸载计划任务: $taskName"
    return
}

if ($InstallGuard) {
    New-Item -ItemType Directory -Path $scriptDir -Force | Out-Null
    $selfPath = $PSCommandPath
    if ($selfPath -and ($selfPath -ne $installedScriptPath)) {
        Copy-Item -LiteralPath $selfPath -Destination $installedScriptPath -Force
    }
    $vbsContent = @"
Dim shell
Set shell = CreateObject("WScript.Shell")
shell.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""$installedScriptPath""", 0, True
"@
    Set-Content -LiteralPath $vbsPath -Value $vbsContent -Encoding ASCII
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
    $action = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument "//B //NoLogo `"$vbsPath`""
    $triggerLogon = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $triggerRepeat = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Hours 1)
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -Hidden -ExecutionTimeLimit (New-TimeSpan -Minutes 2)
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger @($triggerLogon, $triggerRepeat) -Settings $settings -Description '自动守护 Clash Verge 与 Windows 系统代理的企业微信绕过配置（无窗口静默版）' | Out-Null
    Write-Output "已安装脚本到: $installedScriptPath"
    Write-Output "已生成无窗口启动器: $vbsPath"
    Write-Output "已注册计划任务: $taskName (登录时 + 每 1 小时零弹窗静默巡检)"
}

$base = "$env:APPDATA\io.github.clash-verge-rev.clash-verge-rev"
$vergePath = "$base\verge.yaml"
$mergePath = "$base\profiles\Merge.yaml"
$regPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$clashExeCandidates = @(
    'C:\Program Files\Clash Verge\clash-verge.exe',
    "$env:LOCALAPPDATA\Programs\Clash Verge\clash-verge.exe"
)
$clashExe = $clashExeCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

$wecomBypassList = @(
    'localhost.work.weixin.qq.com',
    'login.work.weixin.qq.com',
    'open.work.weixin.qq.com',
    'wwcdn.weixin.qq.com',
    'wework.qpic.cn',
    '*.work.weixin.qq.com',
    '*.weixin.qq.com',
    '*.qq.com'
)
$wecomBypassStr = $wecomBypassList -join ';'

$defaultBypassList = @(
    'localhost','127.*','192.168.*','10.*','172.16.*','172.17.*','172.18.*','172.19.*',
    '172.20.*','172.21.*','172.22.*','172.23.*','172.24.*','172.25.*','172.26.*','172.27.*',
    '172.28.*','172.29.*','172.30.*','172.31.*'
)

function Write-Log($msg) {
    New-Item -ItemType Directory -Path $scriptDir -Force | Out-Null
    $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "[$ts] $msg"
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    if (Test-Path -LiteralPath $logPath) {
        $lines = Get-Content -LiteralPath $logPath -Encoding UTF8
        if ($lines.Count -gt 500) {
            $lines | Select-Object -Last 200 | Set-Content -LiteralPath $logPath -Encoding UTF8
        }
    }
}

$changed = New-Object System.Collections.Generic.List[string]

# 1. 确保 Merge.yaml 存在且包含 fake-ip-filter: localhost.work.weixin.qq.com
if (Test-Path -LiteralPath (Split-Path $mergePath -Parent)) {
    $needMergeFix = $false
    if (-not (Test-Path -LiteralPath $mergePath)) {
        $needMergeFix = $true
    } else {
        $mergeText = Get-Content -LiteralPath $mergePath -Raw -Encoding UTF8
        if ($mergeText -notmatch 'localhost\.work\.weixin\.qq\.com') {
            $needMergeFix = $true
        }
    }
    if ($needMergeFix) {
        $newMerge = @"
# Profile Enhancement Merge Template for Clash Verge

profile:
  store-selected: true
dns:
  enhanced-mode: fake-ip
  fake-ip-filter:
    - "*.lan"
    - "*.localhost"
    - "localhost.work.weixin.qq.com"
"@
        Set-Content -LiteralPath $mergePath -Value $newMerge -Encoding UTF8 -NoNewline
        $changed.Add('Merge.yaml(fake-ip-filter)')
    }
}

# 2. 检查并修复 Windows 注册表 ProxyOverride
$curOverride = (Get-ItemProperty -LiteralPath $regPath -Name ProxyOverride -ErrorAction SilentlyContinue).ProxyOverride
$existingParts = @()
if ($curOverride) {
    $existingParts = ($curOverride -split ';') | Where-Object { $_ -and $_ -ne '<local>' }
}
$missingInReg = $wecomBypassList | Where-Object { $existingParts -notcontains $_ }
if ($missingInReg.Count -gt 0) {
    $merged = New-Object System.Collections.Generic.List[string]
    foreach ($item in ($defaultBypassList + $existingParts + $wecomBypassList)) {
        if (-not $merged.Contains($item)) { $merged.Add($item) }
    }
    $merged.Add('<local>')
    $newOverride = $merged -join ';'
    Set-ItemProperty -LiteralPath $regPath -Name ProxyOverride -Value $newOverride
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class WinInetGuard {
    [DllImport("wininet.dll", SetLastError = true)]
    public static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength);
    public static void Refresh() {
        InternetSetOption(IntPtr.Zero, 39, IntPtr.Zero, 0);
        InternetSetOption(IntPtr.Zero, 37, IntPtr.Zero, 0);
    }
}
"@
    [WinInetGuard]::Refresh()
    $changed.Add("Windows ProxyOverride(补齐 $($missingInReg.Count) 项)")
}

# 3. 检查并修复 verge.yaml 的 system_proxy_bypass
if (Test-Path -LiteralPath $vergePath) {
    $vergeText = Get-Content -LiteralPath $vergePath -Raw -Encoding UTF8
    $bypassOk = ($vergeText -match '(?m)^system_proxy_bypass:.*localhost\.work\.weixin\.qq\.com') -and ($vergeText -match '(?m)^system_proxy_bypass:.*\*\.work\.weixin\.qq\.com')
    if (-not $bypassOk) {
        $clashProc = Get-Process -Name 'clash-verge' -ErrorAction SilentlyContinue
        if ($clashProc -and $RestartClash) {
            if (-not $clashExe -and $clashProc.Path) {
                $clashExe = $clashProc | Select-Object -First 1 -ExpandProperty Path
            }
            $clashProc | Stop-Process -Force
            Start-Sleep -Seconds 2
            $clashProc = $null
        }
        if (-not $clashProc) {
            if ($vergeText -match '(?m)^system_proxy_bypass:.*$') {
                $vergeText = $vergeText -replace '(?m)^system_proxy_bypass:.*$', "system_proxy_bypass: $wecomBypassStr"
            } else {
                $vergeText = $vergeText.TrimEnd() + "`nsystem_proxy_bypass: $wecomBypassStr`n"
            }
            if ($vergeText -match '(?m)^use_default_bypass:.*$') {
                $vergeText = $vergeText -replace '(?m)^use_default_bypass:.*$', 'use_default_bypass: true'
            }
            Set-Content -LiteralPath $vergePath -Value $vergeText -Encoding UTF8 -NoNewline
            $changed.Add('verge.yaml(system_proxy_bypass)')
            if ($RestartClash -and $clashExe -and (Test-Path -LiteralPath $clashExe)) {
                Start-Process -FilePath $clashExe
                $changed.Add('已重启 Clash Verge')
            }
        } else {
            Write-Log '检测到 verge.yaml 缺失 bypass，但 Clash Verge 正在运行，已跳过热写以避免反写；已先补齐注册表 ProxyOverride。请运行带 -RestartClash 参数的脚本完成持久化。'
        }
    }
}

if ($changed.Count -gt 0) {
    Write-Log ("已自动修复: " + ($changed -join ', '))
} else {
    Write-Log '巡检正常：Merge.yaml、verge.yaml、ProxyOverride 均已包含企业微信绕过配置。'
}
