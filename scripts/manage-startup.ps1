<#
.SYNOPSIS
    CapsFlow 开机自启管理脚本
.DESCRIPTION
    管理 capsflow.ahk 的 Windows 用户开机自启动快捷方式 (shell:startup)。
    支持查看当前自启状态 (Status)、启用自启动 (Enable) 与禁用自启动 (Disable)。
.PARAMETER Action
    执行动作：Status (默认)、Enable、Disable
.PARAMETER DestinationDirectory
    AutoHotkey 运行目录，留空时优先读取 CAPSFLOW_DEST，其次回退 %LOCALAPPDATA%\CapsFlow\Runtime
.PARAMETER AutoHotkeyPath
    AutoHotkey v2 解释器路径，留空时使用运行目录下的 AutoHotkey.exe
.PARAMETER StartProcess
    启用自启时，若当前实例未常驻，是否立即拉起运行实例
#>
[CmdletBinding()]
param(
    [ValidateSet('Status', 'Enable', 'Disable')]
    [string]$Action = 'Status',
    [string]$DestinationDirectory = '',
    [string]$AutoHotkeyPath = '',
    [switch]$StartProcess
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)

. (Join-Path $PSScriptRoot 'validate.ps1') -AutoHotkeyPath $AutoHotkeyPath

function Get-AhkStartupShortcutPath {
    $startupDir = [Environment]::GetFolderPath([Environment+SpecialFolder]::Startup)
    if ([string]::IsNullOrWhiteSpace($startupDir) -or -not (Test-Path -LiteralPath $startupDir)) {
        throw "无法定位 Windows 用户启动目录：$startupDir"
    }
    Join-Path $startupDir 'CapsFlow.lnk'
}

function Get-AhkShortcutDetails {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $wscript = New-Object -ComObject WScript.Shell
    try {
        $shortcut = $wscript.CreateShortcut($Path)
        [pscustomobject]@{
            Exists           = $true
            ShortcutPath     = $Path
            TargetPath       = $shortcut.TargetPath
            Arguments        = $shortcut.Arguments
            WorkingDirectory = $shortcut.WorkingDirectory
            Description      = $shortcut.Description
        }
    } finally {
        [System.Runtime.InteropServices.Marshal]::ReleaseComObject($wscript) | Out-Null
    }
}

function Test-AhkRunning {
    param([string]$Interpreter, [string]$EntryPath)
    $pids = @(Get-AhkScriptProcessIds -Interpreter $Interpreter -ScriptPath $EntryPath)
    return $pids
}

$targetDir = if ($DestinationDirectory) {
    [IO.Path]::GetFullPath($DestinationDirectory)
} else {
    Get-AhkDefaultDestination
}

$interpreter = Resolve-AhkInterpreter -Path $AutoHotkeyPath -DestinationDirectory $targetDir
$runtimeSpec = Resolve-AhkRuntimeInterpreter -DestinationDirectory $targetDir -FallbackInterpreter $interpreter -Quiet
$launchInterpreter = $runtimeSpec.Path
$uiaDefaultPath = Get-AhkDefaultUiaPath
$entryScript = Join-Path $targetDir 'capsflow.ahk'
$shortcutPath = Get-AhkStartupShortcutPath

$existing = Get-AhkShortcutDetails -Path $shortcutPath
$allowedTargets = @($interpreter, $uiaDefaultPath)
if ($Action -ne 'Status' -and $existing -and (($allowedTargets -inotcontains $existing.TargetPath) -or $existing.WorkingDirectory -ine $targetDir -or $existing.Arguments -ine '"capsflow.ahk"')) {
    throw '同名启动快捷方式指向另一安装，已取消操作。'
}

switch ($Action) {
    'Status' {
        $details = Get-AhkShortcutDetails -Path $shortcutPath
        $runningPids = Test-AhkRunning -Interpreter $interpreter -EntryPath $entryScript

        Write-Host '=====================================================' -ForegroundColor Cyan
        Write-Host '  CapsFlow 开机自启与运行状态' -ForegroundColor Cyan
        Write-Host '=====================================================' -ForegroundColor Cyan
        Write-Host "目标运行目录: $targetDir"
        Write-Host "目标入口脚本: $entryScript (存在: $(Test-Path -LiteralPath $entryScript))"
        Write-Host "AHK 解释器:   $launchInterpreter (存在: $(Test-Path -LiteralPath $launchInterpreter))"
        Write-Host ("UIAccess模式: {0}" -f ($(if ($runtimeSpec.UseUiAccess) { '已启用' } else { '未启用 (默认普通模式)' })))
        Write-Host "自启动快捷方式: $shortcutPath"

        if ($details) {
            Write-Host '自启配置状态: 已启用 (Enabled)' -ForegroundColor Green
            Write-Host "  - Target:           $($details.TargetPath)"
            Write-Host "  - Arguments:        $($details.Arguments)"
            Write-Host "  - WorkingDirectory: $($details.WorkingDirectory)"
            Write-Host "  - Description:      $($details.Description)"
        } else {
            Write-Host '自启配置状态: 未启用 (Disabled)' -ForegroundColor Yellow
        }

        if ($runningPids.Count -gt 0) {
            Write-Host ("当前运行状态: 常驻中 (PID: {0})" -f ($runningPids -join ', ')) -ForegroundColor Green
        } else {
            Write-Host '当前运行状态: 未运行 (Not Running)' -ForegroundColor DarkGray
        }
        Write-Host '=====================================================' -ForegroundColor Cyan
        return [pscustomobject]@{
            Enabled      = ($null -ne $details)
            ShortcutPath = $shortcutPath
            Running      = ($runningPids.Count -gt 0)
            RunningPids  = $runningPids
            TargetScript = $entryScript
            Interpreter  = $launchInterpreter
            UiAccess     = $runtimeSpec.UseUiAccess
        }
    }

    'Enable' {
        if (-not (Test-Path -LiteralPath $entryScript)) {
            throw "未找到入口脚本，请先执行 deploy:autohotkey：$entryScript"
        }
        if (-not (Test-Path -LiteralPath $launchInterpreter)) {
            throw "未找到 AHK 解释器：$launchInterpreter"
        }

        $wscript = New-Object -ComObject WScript.Shell
        try {
            $shortcut = $wscript.CreateShortcut($shortcutPath)
            $shortcut.TargetPath = $launchInterpreter
            $shortcut.Arguments = '"capsflow.ahk"'
            $shortcut.WorkingDirectory = $targetDir
            $shortcut.IconLocation = (Join-Path $targetDir 'assets\capsflow-ahk.ico') + ',0'
            $shortcut.Description = 'CapsFlow AutoHotkey'
            $shortcut.Save()
        } finally {
            [System.Runtime.InteropServices.Marshal]::ReleaseComObject($wscript) | Out-Null
        }

        if (-not (Test-Path -LiteralPath $shortcutPath)) {
            throw "快捷方式创建失败：$shortcutPath"
        }

        Write-Host '成功启用 CapsFlow 开机自启动：' -ForegroundColor Green
        Write-Host "  快捷方式: $shortcutPath" -ForegroundColor Gray
        Write-Host "  目标程序: $launchInterpreter `"capsflow.ahk`"" -ForegroundColor Gray
        Write-Host "  起始位置: $targetDir" -ForegroundColor Gray

        $runningPids = Test-AhkRunning -Interpreter $interpreter -EntryPath $entryScript
        if ($runningPids.Count -eq 0 -and $StartProcess) {
            Write-Host '正在启动当前实例...' -ForegroundColor Cyan
            Start-AhkViaDesktopShell -FilePath $launchInterpreter -Arguments '"capsflow.ahk"' -WorkingDirectory $targetDir
            Start-Sleep -Milliseconds 800
            $runningPids = Test-AhkRunning -Interpreter $interpreter -EntryPath $entryScript
            if ($runningPids.Count -gt 0) {
                Write-Host ("实例启动成功 (PID: {0})。" -f ($runningPids -join ', ')) -ForegroundColor Green
            }
        }
    }

    'Disable' {
        if (Test-Path -LiteralPath $shortcutPath) {
            Remove-Item -LiteralPath $shortcutPath -Force
            Write-Host "已成功移除开机自启动快捷方式：$shortcutPath" -ForegroundColor Green
        } else {
            Write-Host "自启动快捷方式不存在，无需移除：$shortcutPath" -ForegroundColor Yellow
        }
    }
}
